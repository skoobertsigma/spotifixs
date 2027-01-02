#import "SGSettingsIndex.h"
#import <objc/runtime.h>
#import <stdlib.h>

static const NSUInteger kDepth = 3;
static const NSUInteger kMostHits = 60;
static const NSUInteger kMostRecents = 6;

typedef NS_ENUM(NSUInteger, SGMatchRank) {
    SGMatchTitle, SGMatchControl, SGMatchPrefix, SGMatchTitleWords, SGMatchGoal, SGMatchSomeTitleWords,
    SGMatchOtherText, SGMatchRankCount
};

#pragma mark - folding

NSString *SGSearchFold(NSString *text) {
    return [text ?: @"" stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch
                                            locale:NSLocale.currentLocale];
}

// The 19 Hangul compatibility jamo initial consonants (ㄱ..ㅎ).
static const unichar kInitialChars[19] = {
    0x3131, 0x3132, 0x3134, 0x3137, 0x3138, 0x3139, 0x3141, 0x3142, 0x3143, 0x3145,
    0x3146, 0x3147, 0x3148, 0x3149, 0x314A, 0x314B, 0x314C, 0x314D, 0x314E,
};

static NSInteger initialsIndex(unichar c) {
    if (c < 0x3131 || c > 0x314E) return NSNotFound;
    for (NSInteger i = 0; i < 19; i++) {
        if (kInitialChars[i] == c) return i;
    }
    return NSNotFound;
}

static BOOL hasSyllable(NSString *text) {
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar c = [text characterAtIndex:i];
        if (c >= 0xAC00 && c <= 0xD7A3) return YES;
    }
    return NO;
}

// Each precomposed syllable becomes its initial consonant; the rest is the folded text. Folding normally keeps
// syllables precomposed, but if it decomposed them, the raw text supplies the syllables and non-syllable runs
// are folded.
static NSString *initialsForFolded(NSString *text, NSString *folded) {
    NSUInteger len = folded.length;
    if (len > 0) {
        unichar stackBuf[256];
        unichar *buf = len <= 256 ? stackBuf : malloc(len * sizeof(unichar));
        if (buf) {
            [folded getCharacters:buf range:NSMakeRange(0, len)];
            BOOL foundSyllable = NO;
            for (NSUInteger i = 0; i < len; i++) {
                unichar c = buf[i];
                if (c >= 0xAC00 && c <= 0xD7A3) {
                    buf[i] = kInitialChars[(c - 0xAC00) / 588];
                    foundSyllable = YES;
                }
            }
            if (foundSyllable) {
                NSString *result = [NSString stringWithCharacters:buf length:len];
                if (buf != stackBuf) free(buf);
                return result;
            }
            if (buf != stackBuf) free(buf);
        }
    }
    if (!hasSyllable(text)) return folded;
    NSUInteger rawLen = text.length;
    NSMutableString *initials = [NSMutableString stringWithCapacity:rawLen];
    unichar buf[64];
    NSUInteger buffered = 0;
    NSUInteger runStart = NSNotFound;
    for (NSUInteger i = 0; i < rawLen; i++) {
        unichar c = [text characterAtIndex:i];
        if (c >= 0xAC00 && c <= 0xD7A3) {
            if (runStart != NSNotFound) {
                [initials appendString:SGSearchFold([text substringWithRange:NSMakeRange(runStart, i - runStart)])];
                runStart = NSNotFound;
            }
            buf[buffered++] = kInitialChars[(c - 0xAC00) / 588];
            if (buffered == 64) {
                [initials appendString:[NSString stringWithCharacters:buf length:buffered]];
                buffered = 0;
            }
        } else {
            if (buffered > 0) {
                [initials appendString:[NSString stringWithCharacters:buf length:buffered]];
                buffered = 0;
            }
            if (runStart == NSNotFound) runStart = i;
        }
    }
    if (runStart != NSNotFound) {
        [initials appendString:SGSearchFold([text substringWithRange:NSMakeRange(runStart, rawLen - runStart)])];
    } else if (buffered > 0) {
        [initials appendString:[NSString stringWithCharacters:buf length:buffered]];
    }
    return initials;
}

NSString *SGSearchInitials(NSString *text) {
    return initialsForFolded(text, SGSearchFold(text));
}

// A word of only the 19 compatibility consonants a syllable can start with, so it is compared to initials.
BOOL SGSearchIsInitialsWord(NSString *word) {
    if (!word.length) return NO;
    for (NSUInteger i = 0; i < word.length; i++) {
        if (initialsIndex([word characterAtIndex:i]) == NSNotFound) return NO;
    }
    return YES;
}

// A query of initials words, which may be separated by spaces, also compares its start to the title's initials.
static BOOL isInitialsQuery(NSString *query) {
    NSCharacterSet *whitespace = NSCharacterSet.whitespaceCharacterSet;
    BOOL any = NO;
    for (NSUInteger i = 0; i < query.length; i++) {
        unichar c = [query characterAtIndex:i];
        if ([whitespace characterIsMember:c]) continue;
        if (initialsIndex(c) == NSNotFound) return NO;
        any = YES;
    }
    return any;
}

BOOL SGSearchWordMatches(NSString *word, NSString *folded, NSString *initials) {
    return [(SGSearchIsInitialsWord(word) ? initials : folded) containsString:word];
}

BOOL SGSearchStartsTitle(NSString *query, NSString *foldedTitle, NSString *initialsTitle) {
    if (isInitialsQuery(query) && [initialsTitle hasPrefix:query]) return YES;
    return [foldedTitle hasPrefix:query];
}

#pragma mark - the settings opened before

// A place is an array of the setting names the results led through, the searched page's row first and the row last:
// what the search remembers so the same setting is found again in any language and in the look it belongs to. It is
// never a title (those are translated and change with the language) and never what was typed.
static BOOL isPlace(id value) {
    if (![value isKindOfClass:NSArray.class] || ![value count]) return NO;
    for (id name in (NSArray *)value) {
        if (![name isKindOfClass:NSString.class] || ![name length]) return NO;
    }
    return YES;
}

static NSArray<NSArray<NSString *> *> *recentPlaces(NSArray *newest, NSArray *(^resolve)(NSArray *)) {
    NSMutableArray<NSArray<NSString *> *> *places = [NSMutableArray array];
    if (newest) [places addObject:resolve ? resolve(newest) : newest];
    for (id entry in [NSUserDefaults.standardUserDefaults arrayForKey:SGKeySearchRecents] ?: @[]) {
        if (places.count == kMostRecents) break;
        if (!isPlace(entry)) continue;
        NSArray *place = resolve ? resolve(entry) : entry;
        if (![places containsObject:place]) [places addObject:place];
    }
    return places;
}

NSArray<NSArray<NSString *> *> *SGSearchRecents(void) {
    return recentPlaces(nil, nil);
}

void SGSearchForgetRecents(void) {
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeySearchRecents];
}

#pragma mark - a row the search finds

@interface SGSettingsHit ()
@property (nonatomic, copy) NSString *title, *subtitle, *goal;
@property (nonatomic, copy) NSString *prerequisiteTitle, *requiredChoice;
@property (nonatomic, copy) NSArray<NSString *> *trail, *place;
@property (nonatomic, copy) NSString *symbol;
@property (nonatomic, strong) UIColor *tint;
@property (nonatomic, strong) UIImage *tileGlyph;
@property (nonatomic, copy) UIViewController *(^open)(void);
@property (nonatomic) BOOL opens;
// The whole text a word may be found in, and the title on its own, folded; and the same with each syllable as its
// initial, kept from the raw text in case folding decomposes Hangul.
@property (nonatomic, copy) NSString *folded, *foldedTitle, *initials, *initialsTitle;
@property (nonatomic, copy) NSString *foldedControlTitle, *foldedGoal;
@end

@implementation SGSettingsHit
@end

// What a row is remembered as: its own name, else its key, which the switch it stores under already gives it. A row
// with neither is not one the search can lead back to, and nor is a row under a page row with neither.
static NSString *nameOf(SGModRow *row) {
    return row.searchIdentifier.length ? row.searchIdentifier : row.key.length ? row.key : nil;
}

// A prerequisite can occur before or after the row that needs it, or in a different section.
// Evaluate each visibility predicate at most once, only on a path the current pass needs.
static BOOL rowVisible(SGModRow *row, NSMapTable<SGModRow *, NSNumber *> *visibility) {
    if (!row.visible) return YES;
    NSNumber *shown = [visibility objectForKey:row];
    if (!shown) {
        shown = @(row.visible());
        [visibility setObject:shown forKey:row];
    }
    return shown.boolValue;
}

static BOOL containsControl(NSArray<SGModSection *> *sections, SGModRow *control) {
    for (SGModSection *section in sections)
        if ([section.rows indexOfObjectIdenticalTo:control] != NSNotFound) return YES;
    return NO;
}

// Only an explicit preference dependency may explain a hidden row. A visibility predicate alone could mean a
// different look, unsupported hardware or missing data. Follow dependent controls only on the same page.
static SGModRow *reachableControl(NSArray<SGModSection *> *sections, SGModRow *row,
                                  NSMapTable<SGModRow *, NSNumber *> *visibility, NSString **choice) {
    NSMutableSet *visited = nil;
    while (!rowVisible(row, visibility)) {
        SGModRow *control = row.searchPrerequisite;
        if (!control || control.searchShortcut || !control.title.length || !containsControl(sections, control)) return nil;
        if (!visited) visited = [NSMutableSet set];
        if ([visited containsObject:row]) return nil;
        [visited addObject:row];
        *choice = row.searchRequirement;
        row = control;
    }
    SGModRow *blocking = nil;
    if (!row.waitsOn || !SGWaitingOnSwitch(sections, row, &blocking)) return row;
    if (blocking == row || blocking.searchShortcut || !blocking.title.length || !rowVisible(blocking, visibility)) return nil;
    *choice = nil;
    return blocking;
}

static SGSettingsHit *hitFor(SGModRow *row, SGModRow *lead, NSArray<NSString *> *trail, NSArray<NSString *> *place,
                             UIViewController *(^opener)(void), NSString *prerequisiteTitle, NSString *choice) {
    SGSettingsHit *hit = [SGSettingsHit new];
    hit.title = row.title;
    hit.subtitle = row.subtitle;
    hit.goal = row.searchGoal;
    if (hit.goal.length) hit.foldedGoal = SGSearchFold(hit.goal);
    hit.trail = trail;
    hit.place = place;
    hit.symbol = lead.symbol;
    hit.tint = lead.tint;
    hit.tileGlyph = lead.tileGlyph;
    // A row that opens a page is found as that page, whatever kind it is; a choice row's list is not one, and the
    // row itself is what is found.
    hit.prerequisiteTitle = prerequisiteTitle;
    hit.requiredChoice = choice;
    hit.opens = !prerequisiteTitle && row.page && !row.choice;
    hit.open = hit.opens ? row.page : opener;
    NSString *foldedTitle = SGSearchFold(row.title);
    NSString *initialsTitle = initialsForFolded(row.title, foldedTitle);
    hit.foldedTitle = foldedTitle;
    hit.initialsTitle = initialsTitle;
    NSString *keywords = row.searchKeywords;
    NSString *control = row.searchControlTitle;
    if (control.length) {
        hit.foldedControlTitle = SGSearchFold(control);
        keywords = keywords.length ? [keywords stringByAppendingFormat:@"\n%@", control] : control;
    }
    NSString *parent = row.searchPrerequisite.title ?: prerequisiteTitle;
    if (row.subtitle.length || trail.count || keywords.length || row.info.length || parent.length || hit.goal.length) {
        NSString *rest = [@[row.subtitle ?: @"", [trail componentsJoinedByString:@" "], keywords ?: @"",
                            row.info ?: @"", parent ?: @"", row.searchRequirement ?: @"", hit.goal ?: @""]
                          componentsJoinedByString:@"\n"];
        NSString *foldedRest = SGSearchFold(rest);
        NSString *initialsRest = initialsForFolded(rest, foldedRest);
        hit.folded = [NSString stringWithFormat:@"%@\n%@", foldedTitle, foldedRest];
        hit.initials = (initialsTitle == foldedTitle && initialsRest == foldedRest)
            ? hit.folded
            : [NSString stringWithFormat:@"%@\n%@", initialsTitle, initialsRest];
    } else {
        hit.folded = foldedTitle;
        hit.initials = initialsTitle;
    }
    return hit;
}

#pragma mark - the pages read so far

// A page still to be read: what builds it, the pages above its rows, the names of the settings those pages are, what
// picking one of its rows opens, and the searched page's row its tile comes from. It is built in the pass that reads
// it, so one pass builds one page.
@interface SGSettingsPending : NSObject
@property (nonatomic, copy) UIViewController *(^factory)(void);
@property (nonatomic, copy) NSArray<NSString *> *trail;
@property (nonatomic, copy) NSArray<NSString *> *names;   // the place's names so far; nil when the chain has a gap
@property (nonatomic, copy) UIViewController *(^opener)(void);
@property (nonatomic, copy) NSString *prerequisiteTitle;
@property (nonatomic, strong) SGModRow *top;
@property (nonatomic) NSUInteger depth;
@end

@implementation SGSettingsPending
@end

static char kRenameKey, kPlacesKey;

void SGSettingsIndexRenamesWith(SGModPage *page, void (^rename)(void)) {
    objc_setAssociatedObject(page, &kRenameKey, rename, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

void SGSettingsIndexMovesWith(SGModPage *page, NSArray *(^resolve)(NSArray *)) {
    objc_setAssociatedObject(page, &kPlacesKey, resolve, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

@implementation SGSettingsIndex {
    NSMutableArray<SGSettingsHit *> *_all, *_suggested;
    NSMutableArray<SGSettingsPending *> *_todo;
    NSUInteger _waiting;
    NSArray *(^_resolve)(NSArray *);
    NSSet<NSArray<NSString *> *> *_recentPlaces, *_recentParents;
    // The index only appends rows. Keep the bounded ranks for the current query as each page arrives.
    NSString *_matchedQuery;
    NSUInteger _matchedThrough;
    NSArray<NSMutableArray<SGSettingsHit *> *> *_ranks;
    NSArray<SGSettingsHit *> *_matches;
}

- (void)startWithRoot:(SGModPage *)root {
    [self startWithRoot:root recentsOnly:NO];
}

- (BOOL)recentsOnly {
    return _recentPlaces != nil;
}

- (void)startWithRoot:(SGModPage *)root recentsOnly:(BOOL)recentsOnly {
    [self stop];
    _all = [NSMutableArray array];
    _todo = [NSMutableArray array];
    _resolve = objc_getAssociatedObject(root, &kPlacesKey);
    if (!root) return;
    void (^rename)(void) = objc_getAssociatedObject(root, &kRenameKey);
    if (rename) rename();
    if (recentsOnly) {
        _recentPlaces = [NSSet setWithArray:recentPlaces(nil, _resolve)];
        NSMutableSet *parents = [NSMutableSet set];
        for (NSArray *place in _recentPlaces) {
            for (NSUInteger depth = 1; depth < place.count && depth <= kDepth; depth++)
                [parents addObject:[place subarrayWithRange:NSMakeRange(0, depth)]];
        }
        _recentParents = parents;
    }
    [self read:root.sections trail:@[] names:@[] opener:nil blockedBy:nil top:nil depth:0];
}

- (BOOL)running {
    return _todo != nil || _waiting != 0;
}

- (void)stop {
    _generation++;
    _all = _suggested = nil;
    _todo = nil;
    _waiting = 0;
    _recentPlaces = _recentParents = nil;
    _matchedQuery = nil;
    _ranks = nil;
    _matches = nil;
    _matchedThrough = 0;
}

// Runs the pass the index was asked for, then asks for the one after it. A scheduled selector is given an object, so
// the generation travels in a number and is unboxed here; a pass of a build the index left (started again, or
// stopped) builds nothing.
- (void)stepScheduled:(NSNumber *)generation {
    if (generation.unsignedIntegerValue != _generation || ![self step]) return;
    [self performSelector:@selector(stepScheduled:) withObject:generation afterDelay:0];
}

- (void)scheduleStep {
    [self performSelector:@selector(stepScheduled:) withObject:@(_generation) afterDelay:0];
}

- (BOOL)step {
    if (!_todo) return NO;
    if (!_todo.count) {
        // Read to the end: the passes are over, and what was read stays.
        _todo = nil;
        if (_grew) _grew();   // so the results can say there are none
        return NO;
    }
    SGSettingsPending *pending = _todo.firstObject;
    [_todo removeObjectAtIndex:0];
    [self readPending:pending];
    if (_grew) _grew();
    return YES;
}

- (void)readPending:(SGSettingsPending *)pending {
    UIViewController *child = pending.factory ? pending.factory() : nil;
    NSArray *sections;
    if ([child isKindOfClass:SGModPage.class]) sections = ((SGModPage *)child).sections;
    else if ([child conformsToProtocol:@protocol(SGSettingsSearchPages)])
        sections = @[SGSection(nil, [(id<SGSettingsSearchPages>)child sg_searchPageRows])];
    else return;
    [self read:sections trail:pending.trail names:pending.names opener:pending.opener
         blockedBy:pending.prerequisiteTitle top:pending.top depth:pending.depth];
}

// Reads a page's rows, adds their hits, and puts the page each of them opens in line to be read, within reach.
- (void)read:(NSArray<SGModSection *> *)sections trail:(NSArray<NSString *> *)trail names:(NSArray<NSString *> *)names opener:(UIViewController *(^)(void))opener
   blockedBy:(NSString *)blockedBy top:(SGModRow *)top depth:(NSUInteger)depth {
    NSMapTable *visibility = [NSMapTable strongToStrongObjectsMapTable];
    for (SGModSection *section in sections) {
        for (SGModRow *row in section.rows) {
            if (row.searchShortcut || !row.title.length) continue;
            NSString *name = nameOf(row);
            NSArray *place = name && names ? [names arrayByAddingObject:name] : nil;
            BOOL include = !_recentPlaces || (place && [_recentPlaces containsObject:place]);
            BOOL descend = !_recentParents || (place && [_recentParents containsObject:place]);
            // A category contributes to the displayed trail only. Walk its rows even if its own ID wasn't saved.
            BOOL suggest = !depth && row.searchSuggested;
            if (!include && !descend && !row.categoryContents && !suggest) continue;
            NSString *choice = nil;
            SGModRow *control = reachableControl(sections, row, visibility, &choice);
            if (!control) continue;
            NSString *prerequisite = blockedBy ?: (control != row ? control.title : nil);
            if (prerequisite) suggest = NO;
            SGModRow *lead = top ?: row;
            if (include || suggest) {
                SGSettingsHit *hit = hitFor(row, lead, trail, place, opener, prerequisite, blockedBy ? nil : choice);
                if (include) [_all addObject:hit];
                if (suggest) {
                    if (!_suggested) _suggested = [NSMutableArray array];
                    [_suggested addObject:hit];
                }
            }
            // Never construct a hidden destination. A visible, disabled page still contributes searchable rows,
            // but every descendant must lead back to the accessible switch, even after asynchronous indexing.
            BOOL readChild = descend && row.page && !row.choice && !row.searchLeaf && depth < kDepth;
            if ((!row.categoryContents && !readChild) || !rowVisible(row, visibility)) continue;
            UIViewController *(^destination)(void) = prerequisite ? opener : row.page;
            if (row.categoryContents) {
                // Categories are a visual grouping. Keep direct results available on the
                // first pass, with the same icons, search depth and saved places as before.
                [self read:@[row.categoryContents] trail:[trail arrayByAddingObject:row.title]
                     names:names opener:destination blockedBy:prerequisite top:nil depth:depth];
            } else {
                SGSettingsPending *pending = [SGSettingsPending new];
                pending.factory = row.page;
                pending.trail = [trail arrayByAddingObject:row.title];
                // A page whose own row has no name keeps the chain broken, so none of its rows is remembered.
                pending.names = place;
                pending.opener = destination;
                pending.prerequisiteTitle = prerequisite;
                pending.top = lead;
                pending.depth = depth + 1;
                if (!row.whenPageReady) {
                    [_todo addObject:pending];
                    continue;
                }
                _waiting++;
                NSUInteger generation = _generation;
                __weak typeof(self) weakSelf = self;
                row.whenPageReady(^{
                    SGSettingsIndex *index = weakSelf;
                    if (!index || index.generation != generation) return;
                    index->_waiting--;
                    if (!index->_todo) {
                        index->_todo = [NSMutableArray array];
                        [index scheduleStep];
                    }
                    [index->_todo addObject:pending];
                });
            }
        }
    }
}

- (NSArray<SGSettingsHit *> *)hitsForQuery:(NSString *)query {
    query = [SGSearchFold(query) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (!query.length || !_all) return @[];
    if (![_matchedQuery isEqualToString:query]) {
        _matchedQuery = [query copy];
        _matchedThrough = 0;
        NSMutableArray *ranks = [NSMutableArray arrayWithCapacity:SGMatchRankCount];
        for (NSUInteger rank = 0; rank < SGMatchRankCount; rank++) [ranks addObject:[NSMutableArray array]];
        _ranks = ranks;
        _matches = nil;
    }
    if (_matches && _matchedThrough == _all.count) return _matches;

    // Classify the query once per pass, not twice per word for every row. A title match also matches the
    // complete text. Scan the longer keywords and trail only when the title misses.
    NSArray<NSString *> *words = [query componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSMutableIndexSet *initials = [NSMutableIndexSet indexSet];
    for (NSUInteger i = 0; i < words.count; i++)
        if (SGSearchIsInitialsWord(words[i])) [initials addIndex:i];
    BOOL initialsQuery = isInitialsQuery(query);
    for (NSUInteger i = _matchedThrough; i < _all.count && _ranks[SGMatchTitle].count < kMostHits; i++) {
        SGSettingsHit *hit = _all[i];
        // An exact "Player" can arrive after "Player styles", even after 60
        // prefixes. Keep the top ranks bounded without dropping later titles.
        if ([hit.foldedTitle isEqualToString:query]) { [_ranks[SGMatchTitle] addObject:hit]; continue; }
        if ([hit.foldedControlTitle isEqualToString:query]) {
            if (_ranks[SGMatchControl].count < kMostHits) [_ranks[SGMatchControl] addObject:hit];
            continue;
        }
        if (_ranks[SGMatchPrefix].count == kMostHits) continue;
        if ([hit.foldedTitle hasPrefix:query] || (initialsQuery && [hit.initialsTitle hasPrefix:query])) {
            [_ranks[SGMatchPrefix] addObject:hit];
            continue;
        }
        BOOL found = YES, inTitle = YES, touchesTitle = NO;
        for (NSUInteger j = 0; j < words.count; j++) {
            NSString *word = words[j];
            if (!word.length) continue;
            BOOL useInitials = [initials containsIndex:j];
            if ([(useInitials ? hit.initialsTitle : hit.foldedTitle) containsString:word]) {
                touchesTitle = YES;
                continue;
            }
            inTitle = NO;
            if (![(useInitials ? hit.initials : hit.folded) containsString:word]) { found = NO; break; }
        }
        if (!found) continue;
        // "Player volume" should prefer Volume on the Player page to an incidental mention in help text.
        SGMatchRank priority = touchesTitle ? SGMatchSomeTitleWords : SGMatchOtherText;
        if (inTitle) priority = SGMatchTitleWords;
        else if ([hit.foldedGoal isEqualToString:query]) priority = SGMatchGoal;
        NSMutableArray *rank = _ranks[priority];
        if (rank.count < kMostHits) [rank addObject:hit];
    }
    _matchedThrough = _all.count;
    // Return an immutable snapshot. A later page can displace even the 60th match with a better one.
    NSMutableArray<SGSettingsHit *> *hits = [NSMutableArray array];
    for (NSArray *rank in _ranks) {
        NSUInteger room = kMostHits - hits.count;
        if (!room) break;
        [hits addObjectsFromArray:rank.count <= room ? rank : [rank subarrayWithRange:NSMakeRange(0, room)]];
    }
    _matches = [hits copy];
    return _matches;
}

- (void)rememberPlace:(NSArray<NSString *> *)place {
    if (isPlace(place)) [NSUserDefaults.standardUserDefaults setObject:recentPlaces(place, _resolve) forKey:SGKeySearchRecents];
}

- (NSArray<SGSettingsHit *> *)suggestedHits {
    return [_suggested copy] ?: @[];
}

- (NSArray<SGSettingsHit *> *)suggestionsAfter:(NSArray<SGSettingsHit *> *)recents {
    if (!_suggested.count || recents.count >= kMostRecents) return @[];
    if (self.running && (_recentPlaces ? _recentPlaces.count : SGSearchRecents().count) > recents.count) return @[];
    NSMutableArray *suggestions = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (SGSettingsHit *recent in recents) if (recent.place) [seen addObject:recent.place];
    for (SGSettingsHit *hit in _suggested) {
        if (hit.place && [seen containsObject:hit.place]) continue;
        if (hit.place) [seen addObject:hit.place];
        [suggestions addObject:hit];
        if (recents.count + suggestions.count == kMostRecents) break;
    }
    return suggestions;
}

- (NSArray<SGSettingsHit *> *)recentHits {
    NSMutableArray<SGSettingsHit *> *hits = [NSMutableArray array];
    for (NSArray<NSString *> *place in recentPlaces(nil, _resolve)) {
        for (SGSettingsHit *hit in _all) {
            if (![hit.place isEqualToArray:place]) continue;
            [hits addObject:hit];
            break;
        }
    }
    return hits;
}

@end
