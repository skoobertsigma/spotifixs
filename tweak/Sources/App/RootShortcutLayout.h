#import <UIKit/UIKit.h>

@class SGModRow;

#define SGKeyRootShortcuts @"spotifyglass.settings.shortcuts"

@interface SGShortcutItem : NSObject
@property (nonatomic, readonly) SGModRow *row;
@property (nonatomic) NSUInteger width, height; // zero width fits the remaining space on the last line
@end

// The editor owns its own draft. Only Done writes to defaults.
@interface SGShortcutLayout : NSObject
@property (nonatomic) NSUInteger columns;
@property (nonatomic, readonly) NSArray<SGShortcutItem *> *visibleItems;
@property (nonatomic, readonly) NSArray<SGModRow *> *availableRows;
- (instancetype)initWithDefaults:(NSArray<SGModRow *> *)defaults catalog:(NSArray<SGModRow *> *)catalog
                           saved:(id)saved;
- (SGShortcutLayout *)draft;
- (NSDictionary *)representation;
- (void)reset;
- (void)addRow:(SGModRow *)row replacing:(SGShortcutItem *)item;
- (void)removeItem:(SGShortcutItem *)item;
- (void)moveItem:(SGShortcutItem *)item toIndex:(NSUInteger)index;
- (void)save;
@end
