#import "LibrarySupport.h"
#import "CollectionRules.h"

static NSString *tagsTitle(void) { return SGL(@"library.tags", @"Personal Tags"); }
static NSString *browseTitle(void) { return SGL(@"library.tags.browse", @"Browse tags"); }
static NSString *newTitle(void) { return SGL(@"library.tags.new", @"New tag"); }

static BOOL usableTag(NSString *name) {
    return SGLibValidTagLength(name.length,
        [name rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound);
}

static NSMutableDictionary<NSString *, NSMutableArray *> *readTags(SGAccountScope *account) {
    NSString *key = SGLibKey(@"tags", account);
    NSDictionary *stored = key ? [NSUserDefaults.standardUserDefaults dictionaryForKey:key] : nil;
    NSMutableDictionary *tags = [NSMutableDictionary dictionary];
    for (NSString *name in stored) {
        if (!usableTag(name) || ![stored[name] isKindOfClass:NSArray.class]) continue;
        NSMutableArray *items = [NSMutableArray array];
        NSMutableSet *seen = [NSMutableSet set];
        for (id entry in stored[name]) {
            if (!SGLibValidRecord(entry, NO) || [seen containsObject:entry[@"uri"]]) continue;
            [seen addObject:entry[@"uri"]];
            [items addObject:entry];
        }
        if (items.count) tags[name] = items;
    }
    return tags;
}

static NSUInteger indexOf(NSArray *items, NSString *uri) {
    if (!items) return NSNotFound;
    return [items indexOfObjectPassingTest:^BOOL(NSDictionary *item, NSUInteger index, BOOL *stop) {
        return [uri isEqual:item[@"uri"]];
    }];
}

static void assignTag(SGAccountScope *scope, NSString *name, NSDictionary *entry, BOOL add) {
    NSString *key = SGLibKey(@"tags", scope);
    if (!key || !entry) return;
    if (!usableTag(name)) {
        SGLibNotice(tagsTitle(), SGL(@"library.tags.invalid", @"Enter a tag with 1 to 64 characters."), NO);
        return;
    }
    NSMutableDictionary *tags = readTags(scope);
    for (NSString *existing in tags)
        if ([existing caseInsensitiveCompare:name] == NSOrderedSame) { name = existing; break; }
    NSMutableArray *items = [tags[name] mutableCopy] ?: [NSMutableArray array];
    NSUInteger index = indexOf(items, entry[@"uri"]);
    if (add && index == NSNotFound) [items addObject:entry];
    else if (!add && index != NSNotFound) [items removeObjectAtIndex:index];
    tags[name] = items.count ? items : nil;
    [NSUserDefaults.standardUserDefaults setObject:tags forKey:key];
    SGLibDidChange(scope);
}

@interface SGTagsController : SGLibraryPage
- (void)editSong:(NSString *)uri;
@end

@implementation SGTagsController {
    NSDictionary *_song;
    NSString *_tag;
}
- (void)accountChanged { _song = nil; _tag = nil; }

- (void)browse:(NSString *)tag {
    _song = nil;
    _tag = tag;
    [self refresh];
}

- (void)editSong:(NSString *)uri {
    if (!uri) { SGLibNotice(tagsTitle(), SGLibUnavailable(), NO); return; }
    _tag = nil;
    _song = SGLibRecord(uri, nil, nil);
    [self refresh];
    NSDictionary *draft = _song;
    SGAccountScope *scope = self.account;
    __weak typeof(self) weakSelf = self;
    SGLibLookup(uri, scope, ^(NSDictionary *entry) {
        SGTagsController *page = weakSelf;
        if (page && page->_song == draft) {
            page->_song = entry;
            [page refresh];
        }
        // A tag may have been assigned while Spotify resolved the song.
        // Only enrich active memberships, never recreate a removed one.
        NSString *key = SGLibKey(@"tags", scope);
        if (!key || [entry isEqual:draft]) return;
        NSMutableDictionary *tags = readTags(scope);
        BOOL changed = NO;
        for (NSMutableArray *items in tags.allValues) {
            NSUInteger index = indexOf(items, uri);
            NSDictionary *existing = index == NSNotFound ? nil : items[index];
            if (!SGLibMayEnrich(scope == SGAccountScope.current, existing != nil, [existing isEqual:draft],
                                ![entry isEqual:draft])) continue;
            items[index] = entry;
            changed = YES;
        }
        if (changed) {
            [NSUserDefaults.standardUserDefaults setObject:tags forKey:key];
            SGLibDidChange(scope);
        }
    });
}

- (void)populate {
    __weak typeof(self) weakSelf = self;
    SGAccountScope *scope = self.account;
    NSDictionary *tags = readTags(scope);
    NSArray *names = [tags.allKeys sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    if (_tag && !tags[_tag]) _tag = nil;
    if (_tag || _song)
        [self row:browseTitle() detail:nil icon:@"tag" action:^{ [weakSelf browse:nil]; }];
    if (_tag) {
        NSString *name = _tag;
        NSArray *songs = tags[name];
        [self section:name];
        [self row:SGL(@"library.tags.play", @"Play all") detail:nil icon:@"play.circle.fill"
            action:^{ SGLibPlay([songs valueForKey:@"uri"], scope); }];
        for (NSDictionary *entry in songs) {
            [self item:entry[@"title"] detail:entry[@"artist"] icon:@"play.fill"
                action:^{ SGLibPlay(@[entry[@"uri"]], scope); } remove:^{ assignTag(scope, name, entry, NO); }];
        }
        return;
    }
    if (_song) {
        NSDictionary *song = _song;
        [self item:song[@"title"] detail:song[@"artist"] icon:@"play.fill"
            action:^{ SGLibPlay(@[song[@"uri"]], scope); } remove:nil];
        [self row:newTitle() detail:nil icon:@"plus" action:^{
            [weakSelf prompt:newTitle() hint:tagsTitle() initial:nil apply:^(NSString *name) {
                assignTag(scope, name, song, YES);
            }];
        }];
        if (names.count) [self section:SGL(@"library.tags.toggle", @"Tap to add or remove a tag")];
        for (NSString *name in names) {
            BOOL has = indexOf(tags[name], song[@"uri"]) != NSNotFound;
            [self item:name detail:nil icon:has ? @"checkmark.circle.fill" : @"circle"
                action:^{ assignTag(scope, name, song, !has); } remove:nil];
        }
        return;
    }
    [self row:SGLibSong() detail:nil icon:@"tag" action:^{ [weakSelf editSong:SGLibCurrent(NO)]; }];
    [self row:SGLibLink() detail:nil icon:@"link" action:^{
        [weakSelf askURI:@"track" title:tagsTitle() apply:^(NSString *uri) { [weakSelf editSong:uri]; }];
    }];
    [self section:browseTitle()];
    if (!names.count) [self row:SGL(@"library.tags.empty", @"Select a song to create your first tag.") detail:nil icon:nil action:nil];
    for (NSString *name in names) {
        [self item:name detail:[NSString stringWithFormat:@"♫ %lu", (unsigned long)[tags[name] count]]
              icon:@"tag.fill" action:^{ [weakSelf browse:name]; } remove:nil];
    }
}
@end

UIViewController *SGPersonalTagsPage(void) {
    return [[SGTagsController alloc] initWithTitle:tagsTitle()
        intro:SGL(@"library.tags.intro", @"Give a song one or more private tags. Open a tag to play its songs or swipe left on a song to remove the tag.")];
}

void SGTagSong(NSString *input) {
    SGTagsController *page = (id)SGPersonalTagsPage();
    if (page.account) [page editSong:SGLibURI(input, @"track")];
    SGShowPage(SGTopController(), page);
}
