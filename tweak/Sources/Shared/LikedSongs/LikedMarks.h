#import <UIKit/UIKit.h>
#import <objc/runtime.h>

// Spotify replaces the trailing items as its bar Play arrives and leaves.
// Only a redesigned Liked Songs page registers buttons on its own item.
static inline const void *SGLikedBarButtonsKey(void) { return sel_registerName("sg_likedBarButtons"); }
static inline NSArray<UIBarButtonItem *> *SGLikedKeepBarButtons(UINavigationItem *item, NSArray<UIBarButtonItem *> *items) {
    NSArray *buttons = objc_getAssociatedObject(item, SGLikedBarButtonsKey());
    if (!buttons.count) return items;
    NSMutableArray *merged = [items mutableCopy] ?: [NSMutableArray array];
    for (UIBarButtonItem *button in buttons)
        if (![merged containsObject:button]) [merged addObject:button];
    return merged;
}

@interface SGLikedMark : UIControl
@property (nonatomic, copy, readonly) NSString *uri;
@property (nonatomic, strong, readonly) UIImageView *indicator;
- (void)bind:(NSString *)uri selected:(BOOL)selected;
@end

typedef NSDictionary<NSIndexPath *, NSString *> SGLikedRows;

NSString *SGLikedValidTrack(NSString *uri);
BOOL SGLikedPlaylist(UIViewController *controller);
NSString *SGLikedTrackURI(UIScrollView *list, UIView *cell);
NSArray<NSString *> *SGLikedPlaylistURIs(UICollectionView *list, id controller, NSArray<NSString *> *visible);

@interface SGLikedMarks : NSObject <UIGestureRecognizerDelegate>
@property (nonatomic, strong, readonly) NSMutableOrderedSet<NSString *> *selected;
@property (nonatomic, copy) SGLikedRows *(^rows)(void);
@property (nonatomic, copy) dispatch_block_t changed;
- (instancetype)initWithList:(UIScrollView *)list;
- (void)detach;
- (BOOL)allSelected:(NSArray<NSString *> *)uris;
- (void)selectAll:(NSArray<NSString *> *)uris;
- (void)deselectAll;
- (void)restrictTo:(NSSet<NSString *> *)available;
@end
