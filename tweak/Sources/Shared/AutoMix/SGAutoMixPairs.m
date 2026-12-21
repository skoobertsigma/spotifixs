#import "SGAutoMixPairs.h"
#import "SGAutoMixPlan.h"

static NSString *sg_draftKey;
static SGAutoMixPair sg_draft;

static NSString *pairKey(NSString *fromID, NSString *toID) {
    return fromID.length && toID.length ? [NSString stringWithFormat:@"%@>%@", fromID, toID] : nil;
}

static NSDictionary *allPairs(void) {
    id stored = [NSUserDefaults.standardUserDefaults objectForKey:SGKeyAutoMixPairs];
    return [stored isKindOfClass:NSDictionary.class] ? stored : @{};
}

// A stored second: -1 (AutoMix's own) unless it is a finite number in range (an exit past 0, an entry from 0).
static double secondOf(id value, double lowest, BOOL inclusive) {
    if (![value isKindOfClass:NSNumber.class]) return -1;
    double second = [value doubleValue];
    if (!isfinite(second) || second < lowest || (!inclusive && second == lowest)) return -1;
    return second;
}

static int choiceOf(NSArray *points, NSUInteger index, int count) {
    if (points.count <= index || ![points[index] isKindOfClass:NSNumber.class]) return 0;
    int choice = [points[index] intValue];
    return choice >= 0 && choice < count ? choice : 0;
}

static BOOL isAutomatic(SGAutoMixPair pair) {
    return pair.exit < 0 && pair.entry < 0 && !pair.volume && !pair.eq && !pair.effect;
}

BOOL SGAutoMixPairFor(NSString *fromID, NSString *toID, SGAutoMixPair *pair) {
    NSString *key = pairKey(fromID, toID);
    if (key && sg_draftKey && [key isEqualToString:sg_draftKey]) {
        *pair = sg_draft;
        return YES;
    }
    return SGAutoMixPairStored(fromID, toID, pair) || (SGMixDJPlansTransitions() && SGAutoMixPairPlanned(fromID, toID, pair));
}

BOOL SGAutoMixPairStored(NSString *fromID, NSString *toID, SGAutoMixPair *pair) {
    NSString *key = pairKey(fromID, toID);
    if (!key) return NO;
    NSArray *points = allPairs()[key];
    if (![points isKindOfClass:NSArray.class] || points.count < 2) return NO;
    SGAutoMixPair read = {secondOf(points[0], 0, NO), secondOf(points[1], 0, YES), choiceOf(points, 2, SGAutoMixVolumeCut + 1),
                          choiceOf(points, 3, SGAutoMixEQFull + 1), choiceOf(points, 4, SGAutoMixEffectReverb + 1)};
    if (isAutomatic(read)) return NO;
    *pair = read;
    return YES;
}

void SGAutoMixPairSave(NSString *fromID, NSString *toID, SGAutoMixPair pair) {
    NSString *key = pairKey(fromID, toID);
    if (!key) return;
    if (!(pair.exit > 0) || !isfinite(pair.exit)) pair.exit = -1;
    if (!(pair.entry >= 0) || !isfinite(pair.entry)) pair.entry = -1;
    if (isAutomatic(pair)) {
        SGAutoMixPairForget(fromID, toID);
        return;
    }
    NSMutableDictionary *pairs = [allPairs() mutableCopy];
    pairs[key] = @[@(pair.exit < 0 ? -1 : round(pair.exit * 1000) / 1000), @(pair.entry < 0 ? -1 : round(pair.entry * 1000) / 1000),
                   @(pair.volume), @(pair.eq), @(pair.effect)];
    [NSUserDefaults.standardUserDefaults setObject:pairs forKey:SGKeyAutoMixPairs];
}

void SGAutoMixPairForget(NSString *fromID, NSString *toID) {
    NSString *key = pairKey(fromID, toID);
    if (!key || !allPairs()[key]) return;
    NSMutableDictionary *pairs = [allPairs() mutableCopy];
    [pairs removeObjectForKey:key];
    [NSUserDefaults.standardUserDefaults setObject:pairs forKey:SGKeyAutoMixPairs];
}

NSUInteger SGAutoMixPairCount(void) {
    return allPairs().count;
}

void SGAutoMixPairForgetAll(void) {
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyAutoMixPairs];
}

void SGAutoMixPairSetDraft(NSString *fromID, NSString *toID, const SGAutoMixPair *pair) {
    NSString *key = pair ? pairKey(fromID, toID) : nil;
    sg_draftKey = key;
    if (key) sg_draft = *pair;
}

// Claude's plans as stored (SGKeyAutoMixPlanned), read once and written through: AutoMix asks for a pair on every
// timing of a song's end.
static NSMutableDictionary<NSString *, NSArray *> *sg_planned;

static NSMutableDictionary<NSString *, NSArray *> *planned(void) {
    if (!sg_planned) {
        id stored = [NSUserDefaults.standardUserDefaults objectForKey:SGKeyAutoMixPlanned];
        sg_planned = [stored isKindOfClass:NSDictionary.class] ? [stored mutableCopy] : [NSMutableDictionary dictionary];
    }
    return sg_planned;
}

static void writePlanned(void) {
    [NSUserDefaults.standardUserDefaults setObject:[sg_planned copy] forKey:SGKeyAutoMixPlanned];
}

static double plannedAt(NSArray *points) {
    return [points isKindOfClass:NSArray.class] && points.count > 5 && [points[5] isKindOfClass:NSNumber.class] ? [points[5] doubleValue] : 0;
}

void SGAutoMixPairSetPlanned(NSString *fromID, NSString *toID, const SGAutoMixPair *pair, NSString *why) {
    NSString *key = pairKey(fromID, toID);
    if (!key) return;
    NSMutableDictionary<NSString *, NSArray *> *plans = planned();
    if (!pair) {
        if (!plans[key]) return;
        [plans removeObjectForKey:key];
        writePlanned();
        return;
    }
    [plans removeObjectForKey:key];
    // Held to what a saved pair can be, as SGAutoMixPairSave and SGAutoMixPairStored do.
    SGAutoMixPair kept = *pair;
    if (!(kept.exit > 0) || !isfinite(kept.exit)) kept.exit = -1;
    if (!(kept.entry >= 0) || !isfinite(kept.entry)) kept.entry = -1;
    if (kept.volume < 0 || kept.volume > SGAutoMixVolumeCut) kept.volume = 0;
    if (kept.eq < 0 || kept.eq > SGAutoMixEQFull) kept.eq = 0;
    if (kept.effect < 0 || kept.effect > SGAutoMixEffectReverb) kept.effect = 0;
    if (isAutomatic(kept)) {
        writePlanned();
        return;
    }
    plans[key] = @[@(kept.exit < 0 ? -1 : round(kept.exit * 1000) / 1000), @(kept.entry < 0 ? -1 : round(kept.entry * 1000) / 1000),
                   @(kept.volume), @(kept.eq), @(kept.effect), @(round(NSDate.date.timeIntervalSince1970)), why.length ? why : @""];
    // The oldest planned go first.
    if (plans.count > kSGAutoMixMostPlanned) {
        NSArray<NSString *> *oldest = [plans keysSortedByValueUsingComparator:^NSComparisonResult(NSArray *x, NSArray *y) {
            double a = plannedAt(x), b = plannedAt(y);
            return a < b ? NSOrderedAscending : a > b ? NSOrderedDescending : NSOrderedSame;
        }];
        for (NSUInteger i = 0; i < oldest.count && plans.count > kSGAutoMixMostPlanned; i++) [plans removeObjectForKey:oldest[i]];
    }
    writePlanned();
}

BOOL SGAutoMixPairPlanned(NSString *fromID, NSString *toID, SGAutoMixPair *pair) {
    NSString *key = pairKey(fromID, toID);
    NSArray *points = key ? planned()[key] : nil;
    if (![points isKindOfClass:NSArray.class] || points.count < 5) return NO;
    SGAutoMixPair read = {secondOf(points[0], 0, NO), secondOf(points[1], 0, YES), choiceOf(points, 2, SGAutoMixVolumeCut + 1),
                          choiceOf(points, 3, SGAutoMixEQFull + 1), choiceOf(points, 4, SGAutoMixEffectReverb + 1)};
    if (isAutomatic(read)) return NO;
    *pair = read;
    return YES;
}

NSString *SGAutoMixPairPlannedWhy(NSString *fromID, NSString *toID) {
    NSString *key = pairKey(fromID, toID);
    NSArray *points = key ? planned()[key] : nil;
    if (![points isKindOfClass:NSArray.class] || points.count < 7 || ![points[6] isKindOfClass:NSString.class]) return nil;
    return [points[6] length] ? points[6] : nil;
}

NSUInteger SGAutoMixPairPlannedCount(void) {
    return planned().count;
}

void SGAutoMixPairForgetPlanned(void) {
    sg_planned = [NSMutableDictionary dictionary];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyAutoMixPlanned];
}

#pragma mark - the DJ's hints

// "<from id>><to id>" to {hint: NSData of an SGAutoMixHint, line}, oldest first in sg_hintOrder.
static NSMutableDictionary<NSString *, NSDictionary *> *sg_hints;
static NSMutableArray<NSString *> *sg_hintOrder;
static const NSUInteger kMostHints = 50;

void SGAutoMixHintSet(NSString *fromID, NSString *toID, const SGAutoMixHint *hint, NSString *line) {
    NSString *key = pairKey(fromID, toID);
    if (!key) return;
    if (!sg_hints) {
        sg_hints = [NSMutableDictionary dictionary];
        sg_hintOrder = [NSMutableArray array];
    }
    [sg_hints removeObjectForKey:key];
    [sg_hintOrder removeObject:key];
    if (!hint || !hint->on) return;
    sg_hints[key] = @{@"hint": [NSData dataWithBytes:hint length:sizeof *hint], @"line": line.length ? line : @""};
    [sg_hintOrder addObject:key];
    while (sg_hintOrder.count > kMostHints) {
        [sg_hints removeObjectForKey:sg_hintOrder.firstObject];
        [sg_hintOrder removeObjectAtIndex:0];
    }
}

BOOL SGAutoMixHintFor(NSString *fromID, NSString *toID, SGAutoMixHint *hint) {
    NSString *key = pairKey(fromID, toID);
    NSData *data = key ? sg_hints[key][@"hint"] : nil;
    if (data.length != sizeof *hint) return NO;
    SGAutoMixPair pair;
    if (SGAutoMixPairFor(fromID, toID, &pair)) return NO;
    memcpy(hint, data.bytes, sizeof *hint);
    return hint->on;
}

void SGAutoMixHintsClear(void) {
    [sg_hints removeAllObjects];
    [sg_hintOrder removeAllObjects];
}

NSString *SGAutoMixHintLine(NSString *fromID, NSString *toID) {
    NSString *key = pairKey(fromID, toID);
    NSString *line = key ? sg_hints[key][@"line"] : nil;
    return line.length ? line : nil;
}
