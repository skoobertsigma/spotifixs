#import "PlaybackPage.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumTracks.h"
#import "Shared/SpotifyMetadata/SGSpotifyTrack.h"

static NSString *occurrence(SPTPlayerTrack *track) {
    return [track respondsToSelector:@selector(UID)] ? track.UID : nil;
}

// Put the return song and its entire queue directly after the detour, in one
// context. The order survives background playback. A seek belongs only to
// the exact return occurrence Spotify confirmed, never a later play of it.
@interface SGDetourReturn : NSObject <SGPlayerStateObserver>
@property (nonatomic, weak) id<SPTPlayer> player;
@property (nonatomic, strong) SGAccountScope *owner;
@property (nonatomic, copy) NSString *uid, *uri, *context;
@property (nonatomic) uint64_t epoch;
@property (nonatomic) double seconds;
@end
static SGDetourReturn *pending;

@implementation SGDetourReturn
- (void)cancel:(NSNotification *)note { if (pending == self) pending = nil; }
- (void)playerStateDidChange:(SPTPlayerState *)state {}
- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (pending != self || state != SGPlayerState()) return;
    if (self.owner != SGAccountScope.current || self.epoch != SGPlayerPublishedSourceEpoch() ||
        !self.player || self.player != SGPublishedPlayer() || SGPlayerPlaybackIsRemote()) { pending = nil; return; }
    if (!state.track || state.isLoading) return;
    if (![self.context isEqual:SGURIString(state.contextURI)]) { pending = nil; return; }
    if (![self.uid isEqual:occurrence(state.track)]) {
        for (SPTPlayerTrack *track in SGPlayerFuture(state)) if ([self.uid isEqual:occurrence(track)]) return;
        pending = nil;
        return;
    }
    if (!(SGPlayerClockRate(state) > 0) || state.duration <= 0) return;
    pending = nil;
    if (![self.uri isEqual:SGPresetTrackURI(state.track)] || ![self.uid isEqual:occurrence(self.player.state.track)] ||
        !SGPresetPositionValid(self.seconds, state.duration) || SGPlayerClockPositionMs(state) > 3000) return;
    if (self.seconds > 0) [self.player seekTo:self.seconds];
}
@end

static BOOL armReturn(NSDictionary *original, NSUInteger detourCount) {
    SPTPlayerState *state = SGPlayerState();
    if (!SGPlaybackReady(state)) return NO;
    for (SPTPlayerTrack *track in SGPlayerFuture(state)) {
        NSString *uri = SGPresetTrackURI(track);
        if (!uri.length || [uri isEqual:@"spotify:delimiter"]) continue;
        if (--detourCount) continue;
        if (![uri isEqual:original[@"songs"][0][@"uri"]] || !occurrence(track).length) return NO;
        SGDetourReturn *next = [SGDetourReturn new];
        next.owner = SGAccountScope.current;
        next.player = SGPublishedPlayer();
        next.epoch = SGPlayerPublishedSourceEpoch();
        next.context = SGURIString(state.contextURI);
        next.uid = occurrence(track);
        next.uri = uri;
        next.seconds = [original[@"seconds"] doubleValue];
        if (!next.context.length) return NO;
        pending = next;
        SGAddPlayerStateObserver(next);
        for (NSString *name in @[SGAccountDidChange, SGPlayerPlaybackLocationDidChangeNotification])
            [NSNotificationCenter.defaultCenter addObserver:next selector:@selector(cancel:) name:name object:nil];
        return YES;
    }
    return NO;
}

static NSString *linkURI(NSString *link) {
    NSString *text = [link stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (SGSpotifyValidURI(text, @"track") || SGSpotifyValidURI(text, @"album")) return text;
    NSURLComponents *url = [NSURLComponents componentsWithString:text];
    if (![url.host.lowercaseString isEqual:@"open.spotify.com"] || ![url.scheme.lowercaseString isEqual:@"https"]) return nil;
    NSArray *parts = [url.path componentsSeparatedByString:@"/"];
    if (parts.count < 3) return nil;
    NSString *kind = parts[parts.count - 2];
    if (![kind isEqual:@"track"] && ![kind isEqual:@"album"]) return nil;
    NSString *uri = [NSString stringWithFormat:@"spotify:%@:%@", kind, parts.lastObject];
    return SGSpotifyValidURI(uri, kind) ? uri : nil;
}

static NSDictionary *song(NSString *uri, NSString *title) {
    return @{@"uri":uri, @"title":title.length && title.length <= 512 ? title : uri, @"artist":@""};
}

@interface SGDetourPageController : SGPlaybackTool
@property (nonatomic, copy) dispatch_block_t cancel;
@end

@implementation SGDetourPageController
- (void)dealloc { if (_cancel) _cancel(); }

- (void)refresh {
    if (_cancel) _cancel();
    self.cancel = nil;
    [super refresh];
}

- (void)start:(NSArray *)songs label:(NSString *)label {
    if (![self valid] || !songs.count) { [self failed]; return; }
    if ([SGPlaybackCapture()[@"songs"] count] + songs.count > 1 + SGPresetUpcomingLimit) {
        SGPresentInformation(self, self.title, SGL(@"playtools.limit", @"Choose a shorter detour. Both queues together can contain up to 101 songs."));
        return;
    }
    __weak typeof(self) page = self;
    NSString *message = [NSString stringWithFormat:SGL(@"playtools.return", @"%@\n\nThen resume %@ from your current position. Shuffle and repeat will turn off."), label, SGPlaybackLabel(self.snapshot.track)];
    [self confirm:SGL(@"playtools.start", @"Play now") message:message perform:^{
        NSDictionary *original = SGPlaybackCapture();
        if (!original) { [page failed]; return; }
        NSMutableDictionary *combined = original.mutableCopy;
        combined[@"seconds"] = @0;
        combined[@"songs"] = [songs arrayByAddingObjectsFromArray:original[@"songs"]];
        SGPresetRestore(combined, page.account, ^(SGPresetOutcome outcome) {
            if (outcome == SGPresetRestored) SGRememberQueueReplacement(original);
            if (outcome != SGPresetRestored || !armReturn(original, songs.count)) [page failed];
            else [page refresh];
        });
    }];
}

- (void)load:(NSString *)uri {
    if (!uri) {
        SGPresentInformation(self, self.title, SGL(@"playtools.link_hint", @"Paste a Spotify song or album link."));
        return;
    }
    BOOL album = SGSpotifyValidURI(uri, @"album");
    NSString *path = album ? SGSpotifyAlbumMetadataPath(uri) : SGSpotifyExtendedMetadataPath;
    NSData *body = album ? nil : SGSpotifyExtensionRequest(@[uri], @[@(SGSpotifyTrackV4)]);
    __weak typeof(self) page = self;
    SPTPlayerState *opening = self.snapshot;
    if (_cancel) _cancel();
    [self updateIntro:SGL(@"settings.stats.status.loading", @"Loading…") sections:@[]];
    self.cancel = SGSpotifyMetadataRequest(path, body, ^(NSData *data, NSInteger status, NSError *error) {
        NSMutableArray *songs = [NSMutableArray array];
        NSString *label = nil;
        if (!error && status == 200 && album) {
            NSDictionary *record = SGSpotifyVisitAlbum(data, ^BOOL(NSString *track, NSString *name, NSUInteger index) {
                [songs addObject:song(track, name)];
                return songs.count <= 1000;
            });
            NSString *albumURI = SGSpotifyURIFromGID(record[@"gid"], @"album") ?: record[@"uri"];
            if (!record || (albumURI && ![albumURI isEqual:uri])) [songs removeAllObjects];
            if ([record[@"name"] isKindOfClass:NSString.class]) label = record[@"name"];
        } else if (!error && status == 200) {
            NSArray *track = SGSpotifyTrackInReply(data, uri);
            label = SGPBText(SGPBFirst(track, 2));
            if (track.count) [songs addObject:song(uri, label)];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!page.cancel || page.snapshot != opening) return;
            page.cancel = nil;
            [page render:opening];
            if (page.viewIfLoaded.window) [page start:songs label:label ?: uri];
        });
    });
}

- (void)paste {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:self.title message:SGL(@"playtools.link_hint", @"Paste a Spotify song or album link.") preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) { field.keyboardType = UIKeyboardTypeURL; field.autocapitalizationType = UITextAutocapitalizationTypeNone; }];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    __weak UITextField *field = alert.textFields.firstObject;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"playtools.review", @"Review") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self load:linkURI(field.text)];
    }]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)render:(SPTPlayerState *)state {
    NSString *intro = SGL(@"playtools.detour_help", @"Play a song or album now, then return to this moment and the songs that follow. Keep Spotifix open for the return seek.");
    NSDictionary *record = SGPlaybackCapture();
    if (!record || pending) {
        NSString *note = pending ? SGL(@"playtools.active", @"Your detour is playing.") :
            SGL(@"playtools.complete", @"Use a queue of up to 100 upcoming Spotify songs on this iPhone. Local files and episodes can’t be carried over.");
        [self updateIntro:[NSString stringWithFormat:@"%@\n\n%@", intro, note] sections:@[]];
        return;
    }
    __weak typeof(self) page = self;
    SGModRow *paste = SGActionRow(SGL(@"playtools.link", @"Use a Spotify link"), nil, ^{ [page paste]; });
    NSMutableArray *sections = [NSMutableArray arrayWithObject:SGSection(nil, @[SGWithSymbol(paste, @"link")])];
    NSMutableArray *rows = [NSMutableArray array];
    NSArray *songs = record[@"songs"];
    for (NSUInteger i = 1; i < songs.count; ++i) {
        NSDictionary *item = songs[i];
        [rows addObject:SGActionRow(item[@"title"], item[@"artist"], ^{ [page start:@[item] label:item[@"title"]]; })];
    }
    if (rows.count) [sections addObject:SGSection(SGL(@"playtools.one_more", @"Play an extra copy from the queue"), rows)];
    [self updateIntro:intro sections:sections];
}
@end

UIViewController *SGDetourPage(void) {
    return [[SGDetourPageController alloc] initWithTitle:SGL(@"playtools.detour", @"Play Next, Then Resume") intro:nil sections:@[] footer:nil];
}
