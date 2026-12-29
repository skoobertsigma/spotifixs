#import "PlaylistVisit.h"
#import "PlaylistSnapshot.h"
#import "Playlist.h"
#import "Core/SGLocalize.h"
#import "Core/SGPrefs.h"
#import "Redesigned/BulkTranslation/BulkSession.h"
#import "Shared/LyricsSources/SGBoundedRequest.h"
#import "Shared/SpotifyMetadata/SGScopedHeaders.h"

static dispatch_queue_t historyQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("com.spotifix.playlist-history", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

typedef void (^SGRHistoryReply)(SGPlaylistHistory *, NSString *);

@implementation SGRPlaylistVisit {
    SGRPlaylistSnapshot *_pending;
    NSDate *_started;
    NSMutableArray<SGRHistoryReply> *_replies;
    NSURLSessionDataTask *_task;
    BOOL _waiting;
}

- (instancetype)initWithURI:(NSString *)uri {
    if (!(self = [super init])) return nil;
    _uri = uri.copy;
    _account = SGAccountScope.current;
    _replies = [NSMutableArray array];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(headersReady:) name:SGScopedHeadersDidChange object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(accountChanged:) name:SGAccountDidChange object:nil];
    return self;
}

- (void)dealloc { [_task cancel]; }

- (void)accountChanged:(NSNotification *)note {
    if (!_account && _waiting && SGAccountScope.current) {
        [self capture];
        return;
    }
    if (_account == SGAccountScope.current) return;
    [_task cancel];
    _pending = nil;
    _waiting = NO;
    [_replies removeAllObjects];
}

- (void)headersReady:(NSNotification *)note {
    if (_waiting && note.object == _account) [self capture];
}

- (void)capture {
    if (!_account) _account = SGAccountScope.current;
    if (_account != SGAccountScope.current || !SGHidden(SGRKeyPlaylistHistory)) return;
    _waiting = !_account || SGSpclientHeaderAccount() != _account;
    if (!_waiting) [self refresh:nil];
}

- (void)finish:(SGRPlaylistSnapshot *)snapshot failure:(NSString *)failure {
    SGAccountScope *account = _account;
    NSString *uri = _uri;
    NSDate *date = _started;
    _task = nil;
    dispatch_async(historyQueue(), ^{
        if (SGAccountScope.current != account) return;
        SGPlaylistHistory *history = [SGPlaylistHistory historyForAccount:account.key playlist:uri
            songs:failure ? nil : snapshot.songs labels:snapshot.labels at:date];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_pending != snapshot || SGAccountScope.current != account) return;
            self->_pending = nil;
            NSArray *replies = self->_replies.copy;
            [self->_replies removeAllObjects];
            NSString *message = history ? failure : SGL(@"timemachine.storage", @"Couldn’t read or save playlist history on this device.");
            for (SGRHistoryReply reply in replies) reply(history, message);
        });
    });
}

- (void)requestPage:(SGRPlaylistSnapshot *)snapshot {
    if (self.account != SGAccountScope.current || _pending != snapshot) return;
    NSURLRequest *request = SGSpclientHeaderAccount() == self.account ? SGRBulkSpotifyRequest(snapshot.nextURL) : nil;
    if (!request) {
        [self finish:snapshot failure:SGL(@"bulk.spotify", @"Spotify access is unavailable. Play a song online, then try again.")];
        return;
    }
    __weak typeof(self) weakSelf = self;
    _task = SGBoundedRequestTask(request, 15, ^(NSData *data, NSURLResponse *response, NSError *error) {
        NSHTTPURLResponse *http = [response isKindOfClass:NSHTTPURLResponse.class] ? (id)response : nil;
        id json = !error && http.statusCode == 200 && data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        BOOL valid = [snapshot consume:json];
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRPlaylistVisit *visit = weakSelf;
            if (!visit || visit->_pending != snapshot || visit.account != SGAccountScope.current) return;
            if (!valid) [visit finish:snapshot failure:SGL(@"bulk.load_error", @"Spotify could not load the complete track list. Try again.")];
            else if (snapshot.nextURL) [visit requestPage:snapshot];
            else [visit finish:snapshot failure:nil];
        });
    });
    [_task resume];
}

// Opening the sheet during automatic capture joins the request. A subsequent
// recovery always asks again, even if the sheet has stayed open for a while.
- (void)refresh:(SGRHistoryReply)done {
    if (!_account) _account = SGAccountScope.current;
    if (!_account || _account != SGAccountScope.current || !SGHidden(SGRKeyPlaylistHistory)) {
        if (done) done(nil, SGL(@"timemachine.account", @"Sign in and reopen the playlist to see its history."));
        return;
    }
    if (done) [_replies addObject:done];
    if (_pending) return;
    _started = NSDate.date;
    _pending = [[SGRPlaylistSnapshot alloc] initWithURI:_uri];
    [self requestPage:_pending];
}
@end
