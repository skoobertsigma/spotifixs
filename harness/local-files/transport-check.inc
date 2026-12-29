#import "Shared/LocalFiles/LocalMusicTransport.m"

// The fixture keeps its own endpoint alive. The app only remembers weakly.
static void useLocalTransportFixture(id endpoint) {
    HARNESS_CHECK(!endpoint || validCall(object_getClass(endpoint), localCall()));
    rememberLocalEndpoint(nil, SGLocalCosmos);
    if (endpoint) rememberLocalEndpoint(endpoint, SGLocalFiles);
}

@interface LocalTransportFixture : NSObject
@property (nonatomic) NSUInteger calls, acquired, cancelled;
@property (nonatomic, copy) void (^pending)(NSData *);
@property (nonatomic) BOOL immediate;
@end
@implementation LocalTransportFixture
- (id)callSingle:(NSString *)service method:(NSString *)method payload:(NSData *)payload onResponse:(void (^)(NSData *))reply {
    _calls++;
    if ([service isEqual:@"another.service"]) {
        HARNESS_CHECK([method isEqual:@"Other"] && payload.length == 1);
        reply(payload);
    } else {
        HARNESS_CHECK(!NSThread.isMainThread && [service isEqual:@"spotify.local_files_esperanto.proto.LocalFiles"]);
        HARNESS_CHECK([method isEqual:@"GetLocalFileUri"] && payload.length == 1);
        _pending = [reply copy];
        if (_immediate) { reply(payload); reply(nil); }
    }
    return self;
}
- (void)acquire { _acquired++; }
- (void)cancel { _cancelled++; }
@end

static void checkLocalTransport(void) {
    useLocalTransportFixture(nil);
    NSData *body = [NSData dataWithBytes:"a" length:1];
    __block NSUInteger replies = 0;
    void (^failure)(NSData *) = ^(NSData *data) {
        HARNESS_CHECK(!data && NSThread.isMainThread);
        ++replies;
    };
    SGLocalMusicQuery(@"GetLocalFileUri", body, failure);
    HARNESS_CHECK(!replies && !SGLocalMusicTransportAvailable());
    HARNESS_AWAIT(replies == 1);

    // A call unrelated to Local Files can supply the bridge. Its arguments,
    // handle and original callback must survive the hook unchanged.
    observeLocalCalls(LocalTransportFixture.class, SGLocalBridge);
    LocalTransportFixture *endpoint = [LocalTransportFixture new];
    __block NSData *forwarded;
    id handle = [endpoint callSingle:@"another.service" method:@"Other" payload:body onResponse:^(NSData *data) { forwarded = data; }];
    HARNESS_CHECK(handle == endpoint && forwarded == body && endpoint.calls == 1 && SGLocalMusicTransportAvailable());
    SGLocalMusicQuery(@"AddFolder", body, failure);
    HARNESS_AWAIT(replies == 2);
    HARNESS_CHECK(endpoint.calls == 1 && !endpoint.acquired && !endpoint.cancelled);

    endpoint.immediate = YES;
    SGLocalMusicQuery(@"GetLocalFileUri", body, ^(NSData *data) {
        HARNESS_CHECK([data isEqual:body] && NSThread.isMainThread);
        ++replies;
    });
    HARNESS_CHECK(replies == 2);
    HARNESS_AWAIT(replies == 3);
    dispatch_sync(localCallQueue(), ^{});
    HARNESS_CHECK(endpoint.calls == 2 && endpoint.acquired == 1 && endpoint.cancelled == 1);

    endpoint.immediate = NO;
    dispatch_block_t cancel = SGLocalMusicQuery(@"GetLocalFileUri", body, ^(NSData *data) { HARNESS_FAIL(@"Cancelled reply"); });
    dispatch_sync(localCallQueue(), ^{});
    endpoint.pending(body);
    cancel();
    cancel();
    dispatch_sync(localCallQueue(), ^{});
    HARNESS_CHECK(endpoint.acquired == 2 && endpoint.cancelled == 2);

    SGLocalMusicQuery(@"GetLocalFileUri", body, failure);
    dispatch_sync(localCallQueue(), ^{});
    // Even restoring the same endpoint must not make its earlier result valid.
    useLocalTransportFixture(nil);
    useLocalTransportFixture(endpoint);
    endpoint.pending(body);
    HARNESS_AWAIT(replies == 4);

    SGLocalMusicQuery(@"GetLocalFileUri", body, failure);
    dispatch_sync(localCallQueue(), ^{});
    SGAccountScope *previous = activeAccount;
    activeAccount = [SGAccountScope new];
    HARNESS_CHECK(!SGLocalMusicTransportAvailable());
    endpoint.pending(body);
    HARNESS_AWAIT(replies == 5);
    activeAccount = previous;
    useLocalTransportFixture(endpoint);

    // No response. The real deadline must finish and release the handle.
    SGLocalMusicQuery(@"GetLocalFileUri", body, failure);
    HARNESS_AWAIT(replies == 6);
    dispatch_sync(localCallQueue(), ^{});
    HARNESS_CHECK(endpoint.acquired == 5 && endpoint.cancelled == 5);
    useLocalTransportFixture(nil);
    @autoreleasepool {
        LocalTransportFixture *temporary = [LocalTransportFixture new];
        useLocalTransportFixture(temporary);
        HARNESS_CHECK(SGLocalMusicTransportAvailable());
    }
    HARNESS_CHECK(!SGLocalMusicTransportAvailable());
    NSLog(@"[harness] PASS local transport forwarding, allowlist, lifetime, cancellation, deadline and session changes");
}
