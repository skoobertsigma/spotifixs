#import "LibrarySupport.h"
#import "CollectionRules.h"

static NSString *laterTitle(void) { return SGL(@"library.later", @"Listen Later"); }
static NSArray *inbox(SGAccountScope *account) {
    NSString *key = SGLibKey(@"later", account);
    NSMutableArray *items = [NSMutableArray array];
    if (key) for (id entry in [NSUserDefaults.standardUserDefaults arrayForKey:key])
        if (SGLibValidRecord(entry, YES)) [items addObject:entry];
    return items;
}

static void update(SGAccountScope *account, NSString *uri, NSDictionary *entry, BOOL enrich) {
    NSString *key = SGLibKey(@"later", account);
    if (!key) return;
    NSMutableArray *items = inbox(account).mutableCopy;
    NSUInteger found = [items indexOfObjectPassingTest:^BOOL(NSDictionary *item, NSUInteger index, BOOL *stop) {
        return [item[@"uri"] isEqual:uri];
    }];
    NSDictionary *existing = found == NSNotFound ? nil : items[found];
    if (enrich) {
        NSDictionary *draft = SGLibRecord(uri, nil, nil);
        if (!SGLibMayEnrich(account == SGAccountScope.current, existing != nil, [existing isEqual:draft],
                            ![entry isEqual:draft])) return;
        items[found] = entry;
    } else {
        if (found != NSNotFound) [items removeObjectAtIndex:found];
        if (entry) [items insertObject:existing ?: entry atIndex:0];
    }
    [NSUserDefaults.standardUserDefaults setObject:items forKey:key];
    SGLibDidChange(account);
}

void SGListenLaterAdd(NSString *input) {
    SGAccountScope *scope = SGAccountScope.current;
    NSString *uri = SGLibURI(input, nil);
    if (!scope || !uri) {
        SGLibNotice(laterTitle(), scope ? SGLibUnavailable() : SGL(@"library.signin", @"Sign in to Spotify to continue."), NO);
        return;
    }
    update(scope, uri, SGLibRecord(uri, nil, nil), NO);
    SGLibNotice(laterTitle(), SGL(@"library.later.saved", @"Saved for later"), YES);
    SGLibLookup(uri, scope, ^(NSDictionary *item) { update(scope, uri, item, YES); });
}

@interface SGListenLaterController : SGLibraryPage
@end
@implementation SGListenLaterController
- (void)populate {
    SGAccountScope *scope = self.account;
    [self row:SGLibSong() detail:nil icon:@"plus.circle" action:^{ SGListenLaterAdd(SGLibCurrent(NO)); }];
    [self row:SGL(@"library.later.album", @"Current album") detail:nil icon:@"square.stack"
        action:^{ SGListenLaterAdd(SGLibCurrent(YES)); }];
    __weak typeof(self) weakSelf = self;
    [self row:SGLibLink() detail:nil icon:@"link" action:^{
        [weakSelf askURI:nil title:laterTitle() apply:^(NSString *uri) { SGListenLaterAdd(uri); }];
    }];
    NSArray *items = inbox(scope);
    [self section:[NSString stringWithFormat:@"%@ · %lu", laterTitle(), (unsigned long)items.count]];
    if (!items.count) [self row:SGL(@"library.later.empty", @"Your inbox is empty.") detail:nil icon:@"tray" action:nil];
    for (NSDictionary *entry in items) {
        NSString *uri = entry[@"uri"];
        BOOL album = SGSpotifyValidURI(uri, @"album");
        [self item:entry[@"title"] detail:entry[@"artist"] icon:album ? @"square.stack" : @"play.fill" action:^{
            if (!album) SGLibPlay(@[uri], scope);
            else if (!SGOpenSpotifyURI([NSURL URLWithString:uri])) SGLibNotice(laterTitle(), SGLibUnavailable(), NO);
        } remove:^{ update(scope, uri, nil, NO); }];
    }
}
@end

UIViewController *SGListenLaterPage(void) {
    return [[SGListenLaterController alloc] initWithTitle:laterTitle()
        intro:SGL(@"library.later.intro", @"Save songs and albums here without liking them. Tap to play a song or open an album. Swipe left to remove it.")];
}
