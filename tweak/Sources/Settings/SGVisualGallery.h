#import <UIKit/UIKit.h>

// The centered preview is full size under its scale transform. Supply a
// nonempty name list and configure selectedIndex and makePreview before layout.
// Browsing is transient. Only onSet commits a choice.
@interface SGVisualGallery<Preview : UIView *> : UIView <UIScrollViewDelegate>
- (instancetype)initWithFrame:(CGRect)frame title:(NSString *)title names:(NSArray<NSString *> *)names;
@property (nonatomic) NSInteger selectedIndex;
// Defaults to the initial selection. Use NSNotFound for no saved choice.
@property (nonatomic) NSInteger savedIndex;
@property (nonatomic, copy) NSArray<NSString *> *notes;
@property (nonatomic, readonly) Preview currentPreview;
@property (nonatomic, readonly) Preview focusedPreview;
@property (nonatomic, copy) dispatch_block_t onFocusChanged;
@property (nonatomic) BOOL motionEnabled;
@property (nonatomic, copy) void (^onSet)(NSInteger index);
@property (nonatomic, copy) void (^onBack)(void);
@property (nonatomic, strong) UIMenu *options;
@property (nonatomic, copy) Preview (^makePreview)(NSInteger index, CGSize size);
@property (nonatomic, copy) void (^refreshPreview)(Preview sample, NSInteger index);
- (void)reloadPreviews;
// For subclasses that also lay out content relative to the full-size safe area.
- (void)layoutPreview:(Preview)preview size:(CGSize)size margins:(UIEdgeInsets)margins;

// Optional zoom handoff when the underlying view is also a full-size preview.
- (void)presentCards;
- (void)dismissToIndex:(NSInteger)index completion:(dispatch_block_t)completion;
@end
