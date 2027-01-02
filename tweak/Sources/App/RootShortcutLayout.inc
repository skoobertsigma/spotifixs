#import "RootShortcutLayout.h"
#import "SGShortcutGrid.h"

enum { SGShortcutMaxHeight = 8 };

static NSString *shortcutID(SGModRow *row) {
    NSString *key = row.searchIdentifier;
    // The search index separates the two looks. A pinned page follows the
    // active look, using the very same factory as the directory.
    if ([key hasPrefix:@"page."] && ([key hasSuffix:@".redesigned"] || [key hasSuffix:@".native"]))
        return key.stringByDeletingPathExtension;
    return key;
}

static BOOL shortcutAvailable(SGModRow *row) {
    return row.page && (!row.visible || row.visible());
}

static NSUInteger shortcutDimension(id value, NSInteger min, NSInteger max, NSUInteger fallback) {
    if (![value isKindOfClass:NSNumber.class]) return fallback;
    NSInteger n = [value integerValue];
    return n >= min && n <= max ? (NSUInteger)n : fallback;
}

@implementation SGShortcutItem
- (instancetype)initWithRow:(SGModRow *)row {
    if (!(self = [super init])) return nil;
    _row = row;
    _height = 1;
    return self;
}
@end

@implementation SGShortcutLayout {
    NSArray<SGModRow *> *_defaults, *_catalog;
    NSMutableArray<SGShortcutItem *> *_items;
}

- (instancetype)initWithDefaults:(NSArray<SGModRow *> *)defaults catalog:(NSArray<SGModRow *> *)catalog
                           saved:(id)saved {
    if (!(self = [super init])) return nil;
    _defaults = [defaults copy];
    _items = [NSMutableArray array];
    NSMutableDictionary<NSString *, SGModRow *> *byID = [NSMutableDictionary dictionary];
    NSMutableArray *unique = [NSMutableArray array];
    for (SGModRow *row in [catalog arrayByAddingObjectsFromArray:defaults]) {
        NSString *key = shortcutID(row);
        if (!key.length || !row.page || byID[key]) continue;
        byID[key] = row;
        [unique addObject:row];
    }
    _catalog = [unique copy];
    NSArray *entries = [saved isKindOfClass:NSDictionary.class] ? saved[@"items"] : nil;
    if (![entries isKindOfClass:NSArray.class]) {
        [self reset];
        return self;
    }
    _columns = shortcutDimension(saved[@"columns"], 1, SGShortcutMaxColumns, 2);
    for (NSDictionary *entry in entries) {
        if (![entry isKindOfClass:NSDictionary.class]) continue;
        NSString *key = entry[@"id"];
        if (![key isKindOfClass:NSString.class]) continue;
        SGModRow *row = byID[key];
        if (!row) continue;
        [byID removeObjectForKey:key];
        SGShortcutItem *item = [[SGShortcutItem alloc] initWithRow:row];
        item.width = shortcutDimension(entry[@"width"], 0, SGShortcutMaxColumns, 0);
        item.height = shortcutDimension(entry[@"height"], 1, SGShortcutMaxHeight, 1);
        [_items addObject:item];
    }
    // Empty is intentional. A nonempty payload containing no known pages isn't.
    if (entries.count && !_items.count) [self reset];
    return self;
}

- (SGShortcutLayout *)draft {
    return [[SGShortcutLayout alloc] initWithDefaults:_defaults catalog:_catalog saved:self.representation];
}

- (NSDictionary *)representation {
    NSMutableArray *entries = [NSMutableArray arrayWithCapacity:_items.count];
    for (SGShortcutItem *item in _items) {
        [entries addObject:@{@"id": shortcutID(item.row), @"width": @(item.width), @"height": @(item.height)}];
    }
    return @{@"columns": @(_columns), @"items": entries};
}

- (void)save {
    BOOL original = _columns == 2 && _items.count == _defaults.count;
    for (NSUInteger i = 0; original && i < _items.count; i++) {
        SGShortcutItem *item = _items[i];
        original = item.row == _defaults[i] && item.width == 0 && item.height == 1;
    }
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    if (original) [store removeObjectForKey:SGKeyRootShortcuts];
    else [store setObject:self.representation forKey:SGKeyRootShortcuts];
    SGPrefsChanged();
}

- (void)reset {
    _columns = 2;
    [_items removeAllObjects];
    for (SGModRow *row in _defaults) [_items addObject:[[SGShortcutItem alloc] initWithRow:row]];
}

- (NSArray<SGShortcutItem *> *)visibleItems {
    NSMutableArray *result = [NSMutableArray array];
    for (SGShortcutItem *item in _items) if (shortcutAvailable(item.row)) [result addObject:item];
    return result;
}

- (NSArray<SGModRow *> *)availableRows {
    NSMutableSet *pinned = [NSMutableSet set];
    for (SGShortcutItem *item in _items) [pinned addObject:item.row];
    NSMutableArray *available = [NSMutableArray array];
    for (SGModRow *row in _catalog) {
        if (![pinned containsObject:row] && shortcutAvailable(row)) [available addObject:row];
    }
    return available;
}

- (void)addRow:(SGModRow *)row replacing:(SGShortcutItem *)old {
    if (![self.availableRows containsObject:row]) return;
    SGShortcutItem *item = [[SGShortcutItem alloc] initWithRow:row];
    if (!old) [_items addObject:item];
    else {
        NSUInteger index = [_items indexOfObjectIdenticalTo:old];
        if (index == NSNotFound) return;
        item.width = old.width;
        item.height = old.height;
        _items[index] = item;
    }
}

- (void)removeItem:(SGShortcutItem *)item { [_items removeObjectIdenticalTo:item]; }

- (void)moveItem:(SGShortcutItem *)item toIndex:(NSUInteger)index {
    NSArray *visible = self.visibleItems;
    NSUInteger from = [visible indexOfObjectIdenticalTo:item];
    if (from == NSNotFound || from == index || index >= visible.count) return;
    // Only permute the visible slots. Other looks retain their hidden pins.
    NSMutableArray *order = [visible mutableCopy];
    [order removeObjectAtIndex:from];
    [order insertObject:item atIndex:index];
    NSUInteger i = 0;
    for (NSUInteger slot = 0; slot < _items.count && i < visible.count; slot++) {
        if (_items[slot] == visible[i]) {
            _items[slot] = order[i];
            i++;
        }
    }
}
@end
