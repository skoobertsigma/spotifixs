#import "LibrarySupport.h"
#import "PreferredVersions.h"
#import "VersionRules.h"

static NSString *versionsTitle(void) { return SGL(@"library.versions", @"Preferred Song Versions"); }
static NSString *originalTitle(void) { return SGL(@"library.versions.original", @"Song to replace"); }
static NSString *targetTitle(void) { return SGL(@"library.versions.target", @"Preferred recording"); }

static NSDictionary *pairs(SGAccountScope *account) {
    NSString *key = SGLibKey(@"versions", account);
    return key ? [NSUserDefaults.standardUserDefaults dictionaryForKey:key] ?: @{} : @{};
}

static BOOL valid(id pair, NSString *uri) {
    return [pair isKindOfClass:NSDictionary.class] && SGLibValidRecord(pair[@"from"], NO) &&
        SGLibValidRecord(pair[@"to"], NO) && [uri isEqual:pair[@"from"][@"uri"]];
}

static BOOL canPair(NSDictionary *all, NSString *from, NSString *to) {
    BOOL incoming = NO;
    for (NSString *other in all) {
        if (valid(all[other], other) && [all[other][@"to"][@"uri"] isEqual:from]) { incoming = YES; break; }
    }
    return SGVersionCanPair([from isEqual:to], all[to] != nil, incoming);
}

NSString *SGVersionTarget(SGAccountScope *account, NSString *uri) {
    if (!SGSpotifyValidURI(uri, @"track")) return nil;
    NSDictionary *all = pairs(account);
    if (!valid(all[uri], uri)) return nil;
    NSString *target = all[uri][@"to"][@"uri"];
    return canPair(all, uri, target) ? target : nil;
}

static void savePair(SGAccountScope *scope, NSString *from, NSDictionary *pair) {
    NSString *key = SGLibKey(@"versions", scope);
    if (!key) return;
    NSMutableDictionary *all = pairs(scope).mutableCopy;
    if (pair && !canPair(all, from, pair[@"to"][@"uri"])) {
        SGLibNotice(versionsTitle(), SGL(@"library.versions.conflict", @"Choose different songs. A preferred recording can’t also be replaced."), NO);
        return;
    }
    all[from] = pair;
    [NSUserDefaults.standardUserDefaults setObject:all forKey:key];
    SGLibDidChange(scope);
}

static NSString *label(NSDictionary *entry) {
    NSString *artist = entry[@"artist"], *title = entry[@"title"];
    NSString *identifier = [entry[@"uri"] componentsSeparatedByString:@":"].lastObject;
    if ([title isEqual:identifier]) return title;
    NSString *song = artist.length ? [NSString stringWithFormat:@"%@ · %@", title, artist] : title;
    return [NSString stringWithFormat:@"%@ · …%@", song, [identifier substringFromIndex:identifier.length - 5]];
}

@interface SGVersionsController : SGLibraryPage
- (void)choose:(NSString *)uri target:(BOOL)target;
@end

@implementation SGVersionsController {
    NSDictionary *_original, *_preferred;
}

- (void)accountChanged { _original = _preferred = nil; }

- (void)choose:(NSString *)uri target:(BOOL)target {
    if (!uri) { SGLibNotice(versionsTitle(), SGLibUnavailable(), NO); return; }
    NSDictionary *draft = SGLibRecord(uri, nil, nil);
    if (target) _preferred = draft;
    else { _original = draft; _preferred = nil; }
    [self refresh];
    __weak typeof(self) weakSelf = self;
    SGLibLookup(uri, self.account, ^(NSDictionary *item) {
        SGVersionsController *page = weakSelf;
        if (!page) return;
        if (target && page->_preferred == draft) page->_preferred = item;
        else if (!target && page->_original == draft) page->_original = item;
        else return;
        [page refresh];
    });
}

- (void)save {
    if (!_original || !_preferred) return;
    NSString *uri = _original[@"uri"];
    savePair(self.account, uri, @{@"from":_original, @"to":_preferred});
    if ([SGVersionTarget(self.account, uri) isEqual:_preferred[@"uri"]]) {
        _original = _preferred = nil;
        [self refresh];
    }
}

- (void)populate {
    __weak typeof(self) weakSelf = self;
    SGAccountScope *account = self.account;
    BOOL target = _original != nil;
    if (target) {
        [self section:originalTitle()];
        [self row:label(_original) detail:SGL(@"library.versions.reset", @"Choose another song") icon:@"arrow.counterclockwise"
            action:^{ [weakSelf accountChanged]; [weakSelf refresh]; }];
    }
    NSString *title = target ? targetTitle() : originalTitle();
    [self section:title];
    if (_preferred) {
        NSDictionary *preferred = _preferred;
        [self item:label(preferred) detail:nil icon:@"play.fill" action:^{ SGLibPlay(@[preferred[@"uri"]], account); } remove:nil];
        [self row:SGL(@"common.save", @"Save") detail:nil icon:@"checkmark" action:^{ [weakSelf save]; }];
    }
    [self row:SGLibSong() detail:nil icon:@"waveform" action:^{ [weakSelf choose:SGLibCurrent(NO) target:target]; }];
    [self row:SGLibLink() detail:nil icon:@"link" action:^{
        [weakSelf askURI:@"track" title:title apply:^(NSString *uri) { [weakSelf choose:uri target:target]; }];
    }];
    NSDictionary *all = pairs(account);
    if (all.count) [self section:versionsTitle()];
    for (NSString *uri in [all.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSDictionary *pair = all[uri];
        if (!valid(pair, uri)) continue;
        [self item:label(pair[@"to"]) detail:[NSString stringWithFormat:@"%@ · %@", originalTitle(), label(pair[@"from"])]
              icon:@"play.fill" action:^{ SGLibPlay(@[pair[@"to"][@"uri"]], account); }
            remove:^{ savePair(account, uri, nil); }];
    }
}
@end

UIViewController *SGPreferredVersionsPage(void) {
    return [[SGVersionsController alloc] initWithTitle:versionsTitle()
        intro:SGL(@"library.versions.intro", @"Pick a song, then the recording you want to hear when it starts on this iPhone. Tap a saved version to play it. Swipe left to forget it.")];
}

void SGPreferVersion(NSString *input) {
    SGVersionsController *page = (id)SGPreferredVersionsPage();
    if (page.account) [page choose:SGLibURI(input, @"track") target:NO];
    SGShowPage(SGTopController(), page);
}
