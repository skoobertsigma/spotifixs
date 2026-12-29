#import "LocalMusicTransport.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/WireGuard/SGWGABI.h"
#import <objc/message.h>
#import <os/lock.h>
#import <stdatomic.h>

static NSString *const localService = @"spotify.local_files_esperanto.proto.LocalFiles";
static SEL localCall(void) { return NSSelectorFromString(@"callSingle:method:payload:onResponse:"); }
static BOOL validCall(Class cls, SEL selector) {
    return SGWGMethodMatches(class_getInstanceMethod(cls, selector), "@", @[@"@", @"@", @"@", @"@?"]);
}

// Observe the app's own endpoints without wrapping its callbacks or holding
// its request handles. Prefer an actual LocalFiles route over general traffic.
typedef NS_ENUM(NSUInteger, SGLocalRoute) {
    SGLocalCosmos, SGLocalBridge, SGLocalProvider, SGLocalPlayer, SGLocalFiles
};
static os_unfair_lock routeLock = OS_UNFAIR_LOCK_INIT;
static __weak id localEndpoint;
static SGAccountScope *localAccount;
static _Atomic SGLocalRoute localRank;
static NSUInteger localGeneration;
static _Thread_local BOOL sendingLocalRead;

static void rememberLocalEndpoint(id endpoint, SGLocalRoute rank) {
    // The common path is repeated traffic from one already-known endpoint.
    // A weak read also notices if that endpoint has gone away.
    if (endpoint) {
        id known = localEndpoint;
        SGLocalRoute previous = atomic_load_explicit(&localRank, memory_order_relaxed);
        if (known && (rank < previous || (known == endpoint && rank == previous))) return;
    }
    SGAccountScope *account = SGAccountScope.current;
    os_unfair_lock_lock(&routeLock);
    id current = localEndpoint;
    if (!current || localAccount != account || !endpoint || rank >= localRank) {
        if (!endpoint || current != endpoint || localAccount != account) {
            localGeneration++;
            localEndpoint = endpoint;
            localAccount = account;
        }
        localRank = rank;
    }
    os_unfair_lock_unlock(&routeLock);
}

static id currentLocalEndpoint(NSUInteger *generation) {
    SGAccountScope *account = SGAccountScope.current;
    os_unfair_lock_lock(&routeLock);
    id current = account == localAccount ? localEndpoint : nil;
    if (generation) *generation = localGeneration;
    os_unfair_lock_unlock(&routeLock);
    return current;
}

BOOL SGLocalMusicTransportAvailable(void) {
    return currentLocalEndpoint(NULL) != nil;
}

static void observeLocalCalls(Class cls, SGLocalRoute rank) {
    if (!validCall(cls, localCall())) return;
    for (NSString *name in @[@"callSingle:method:payload:onResponse:", @"callStream:method:payload:onResponse:"]) {
        SEL selector = NSSelectorFromString(name);
        if (!validCall(cls, selector)) continue;
        Method method = class_getInstanceMethod(cls, selector);
        id (*original)(id, SEL, id, id, id, id) = (void *)method_getImplementation(method);
        IMP observer = imp_implementationWithBlock(^id(id target, id service, id command, id payload, id callback) {
            if (!sendingLocalRead) {
                SGLocalRoute priority = [service isEqual:localService] ? SGLocalFiles :
                    [service isEqual:@"spotify.player.esperanto.proto.ContextPlayer"] ? SGLocalPlayer : rank;
                rememberLocalEndpoint(target, priority);
            }
            return original(target, selector, service, command, payload, callback);
        });
        class_replaceMethod(cls, selector, observer, method_getTypeEncoding(method));
    }
}

__attribute__((constructor)) static void installLocalTransport(void) {
    @autoreleasepool {
        [NSNotificationCenter.defaultCenter addObserverForName:SGAccountDidChange object:nil queue:nil
            usingBlock:^(NSNotification *note) { rememberLocalEndpoint(nil, SGLocalCosmos); }];
        observeLocalCalls(NSClassFromString(@"SPTEsperantoTransportBridgeImpl"), SGLocalBridge);
        observeLocalCalls(NSClassFromString(@"SPTEsperantoCosmosTransport"), SGLocalCosmos);
        Class cls = NSClassFromString(@"Esperanto_EsperantoImpl.EsperantoServiceImpl");
        SEL selector = NSSelectorFromString(@"provideEsperantoTransport");
        Method method = class_getInstanceMethod(cls, selector);
        if (!SGWGMethodMatches(method, "@", @[])) return;
        id (*original)(id, SEL) = (void *)method_getImplementation(method);
        IMP observer = imp_implementationWithBlock(^id(id owner) {
            id transport = original(owner, selector);
            if (validCall(object_getClass(transport), localCall())) rememberLocalEndpoint(transport, SGLocalProvider);
            return transport;
        });
        class_replaceMethod(cls, selector, observer, method_getTypeEncoding(method));
    }
}

static dispatch_queue_t localCallQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("spotifyglass.localFiles.transport", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

static void localHandle(id handle, NSString *action) {
    SEL selector = NSSelectorFromString(action);
    if (SGWGMethodMatches(class_getInstanceMethod(object_getClass(handle), selector), "v", @[]))
        ((void (*)(id, SEL))objc_msgSend)(handle, selector);
}

@interface SGLocalRead : NSObject
@property (atomic) BOOL finished;
@property (nonatomic) NSUInteger generation;
@property (nonatomic, copy) void (^completion)(NSData *);
@property (nonatomic, strong) dispatch_source_t deadline;
- (void)start:(NSString *)method payload:(NSData *)payload;
- (void)finish:(NSData *)response notify:(BOOL)notify;
@end

@implementation SGLocalRead {
    id _handle; // Accessed only on localCallQueue.
}
- (id)endpoint {
    NSUInteger generation;
    id endpoint = currentLocalEndpoint(&generation);
    return generation == self.generation ? endpoint : nil;
}
- (void)finish:(NSData *)response notify:(BOOL)notify {
    if (self.finished) return;
    self.finished = YES;
    if (_deadline) { dispatch_source_cancel(_deadline); _deadline = nil; }
    dispatch_async(localCallQueue(), ^{
        @try { localHandle(self->_handle, @"cancel"); } @catch (__unused NSException *exception) {}
        self->_handle = nil;
    });
    void (^reply)(NSData *) = _completion;
    _completion = nil;
    if (notify && reply) reply(response && self.endpoint ? response : nil);
}
- (void)start:(NSString *)method payload:(NSData *)payload {
    if (self.finished) return;
    id endpoint = self.endpoint;
    if (endpoint) {
        __weak typeof(self) weakSelf = self;
        void (^receive)(NSData *) = ^(NSData *response) {
            NSData *data = [response isKindOfClass:NSData.class] && response.length <= 65536 ? [response copy] : nil;
            dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf finish:data notify:YES]; });
        };
        @try {
            sendingLocalRead = YES;
            _handle = ((id (*)(id, SEL, id, id, id, id))objc_msgSend)(endpoint, localCall(), localService, method, payload, receive);
            if (_handle) {
                localHandle(_handle, @"acquire");
                return;
            }
        } @catch (__unused NSException *exception) {}
        @finally { sendingLocalRead = NO; }
    }
    dispatch_async(dispatch_get_main_queue(), ^{ [self finish:nil notify:YES]; });
}
@end

dispatch_block_t SGLocalMusicQuery(NSString *method, NSData *payload, void (^reply)(NSData *)) {
    SGLocalRead *read = [SGLocalRead new];
    read.completion = reply;
    NSUInteger generation;
    id endpoint = currentLocalEndpoint(&generation);
    read.generation = generation;
    NSString *name = [method copy];
    if (!endpoint || ![@[@"GetLocalFileUri", @"GetLocalFilePath", @"GetSources", @"GetScannerStatus"] containsObject:name] ||
        ![payload isKindOfClass:NSData.class] || payload.length > 65536) {
        dispatch_async(dispatch_get_main_queue(), ^{ [read finish:nil notify:YES]; });
    } else {
        NSData *body = [payload copy];
        dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        read.deadline = timer;
        dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), DISPATCH_TIME_FOREVER, 0);
        dispatch_source_set_event_handler(timer, ^{ [read finish:nil notify:YES]; });
        dispatch_resume(timer);
        dispatch_async(localCallQueue(), ^{ [read start:name payload:body]; });
    }
    return ^{ [read finish:nil notify:NO]; };
}
