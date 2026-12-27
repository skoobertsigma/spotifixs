#import "Core/SGCore.h"
#import "Core/SGVisualMode.h"
#import "Redesigned/Kit/SGRPass.h"
#import "Redesigned/Kit/SGRChips.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Playlist.h"

static char kToolbarFade;
static Class toolbarClass(void) {
    return NSClassFromString(@"Toolbar_Core.ToolbarBarView") ?: NSClassFromString(@"Reprise_ActionsBarKit.ActionsBarView");
}
static Class toolbarChipsClass(void) {
    return NSClassFromString(@"Toolbar_Core.ToolbarChipCollectionView") ?: NSClassFromString(@"Reprise_ActionsBarKit.ActionsBarChipCollectionView");
}

// Keep the native chips, spacing and hit targets. Share only spare horizontal
// space. A longer translation, a new tool or a narrower screen gets the
// toolbar's own edge insets and scrolling back.
@interface SGRPlaylistToolInsets : NSObject
@property(nonatomic) UIEdgeInsets native, applied;
@end
@implementation SGRPlaylistToolInsets
@end

static void centerTools(UIScrollView *tools, BOOL playlist) {
    static char key;
    if (!tools || tools.tracking || tools.dragging || tools.decelerating) return;
    SGRPlaylistToolInsets *saved = objc_getAssociatedObject(tools, &key);
    UIEdgeInsets current = tools.contentInset, adjusted = tools.adjustedContentInset;
    BOOL owns = saved && current.left == saved.applied.left && current.right == saved.applied.right;
    UIEdgeInsets native = current;
    if (owns) {
        native.left = saved.native.left;
        native.right = saved.native.right;
    }
    CGFloat usable = CGRectGetWidth(tools.bounds) - (adjusted.left - current.left) - (adjusted.right - current.right);
    CGFloat space = (usable - tools.contentSize.width) / 2;
    BOOL fits = playlist && tools.contentSize.width > 0 && space > MAX(native.left, native.right);
    UIEdgeInsets target = native;
    if (fits) {
        target.left = target.right = space;
        if (!saved) {
            saved = [SGRPlaylistToolInsets new];
            objc_setAssociatedObject(tools, &key, saved, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        saved.native = native;
        saved.applied = target;
    } else if (saved) {
        objc_setAssociatedObject(tools, &key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!UIEdgeInsetsEqualToEdgeInsets(current, target)) tools.contentInset = target;
    if (fits || owns) {
        CGPoint offset = tools.contentOffset;
        UIEdgeInsets inset = tools.adjustedContentInset;
        CGFloat x = -inset.left;
        if (!fits && tools.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft)
            x = MAX(x, tools.contentSize.width - CGRectGetWidth(tools.bounds) + inset.right);
        if (fabs(offset.x - x) > 0.5) tools.contentOffset = CGPointMake(x, offset.y);
    }
}

@interface SGRToolbarFade : NSObject
@property(nonatomic, weak) UICollectionView *list;
@property(nonatomic, weak) UIView *toolbar, *page;
@property(nonatomic, copy) NSIndexPath *path;
@property(nonatomic) CGFloat threshold, width;
- (void)update;
@end
@implementation SGRToolbarFade
- (void)dealloc { [_list removeObserver:self forKeyPath:@"contentOffset" context:&kToolbarFade]; }
- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context == &kToolbarFade) [self update];
    else [super observeValueForKeyPath:key ofObject:object change:change context:context];
}
- (void)update {
    UICollectionView *list = self.list;
    UIView *toolbar = self.toolbar, *page = self.page;
    if (!toolbar.window || !page || ![toolbar isDescendantOfView:list]) return;
    NSIndexPath *path = nil;
    for (UIView *v = toolbar.superview; v && v != list; v = v.superview) {
        if ([v isKindOfClass:UICollectionViewCell.class] && (path = [list indexPathForCell:(id)v])) break;
    }
    UICollectionViewLayoutAttributes *item = path ? [list.collectionViewLayout layoutAttributesForItemAtIndexPath:path] : nil;
    CGRect frame = item ? [list convertRect:item.frame toView:page] : [toolbar convertRect:toolbar.bounds toView:page];
    CGFloat offset = list.contentOffset.y, height = MAX(1, CGRectGetHeight(frame));
    CGFloat candidate = CGRectGetMaxY(frame) + offset - (page.safeAreaInsets.top + 44);
    if (self.width != list.bounds.size.width || (path && ![path isEqual:self.path])) {
        self.path = path;
        self.width = list.bounds.size.width;
        self.threshold = candidate;
    } else {
        CGFloat rest = SGRPlaylistRestingOffset(list);
        self.threshold = offset <= rest + 2 && candidate-offset >= height ? candidate : MIN(self.threshold, candidate);
    }
    CGFloat alpha = MAX(0, MIN(1, (self.threshold-offset)/height));
    Class chips = toolbarChipsClass();
    for (UIView *part in toolbar.subviews) {
        if (![part isKindOfClass:chips]) continue;
        [UIView performWithoutAnimation:^{ part.layer.opacity = alpha; }];
        part.userInteractionEnabled = alpha > 0.05;
    }
}
@end

static void toolbarPass(UIView *toolbar) {
    if (![toolbar isKindOfClass:toolbarClass()]) return;
    for (UIView *list = toolbar.superview; list; list = list.superview) {
        if (![list isKindOfClass:UICollectionView.class] || ![list.accessibilityIdentifier isEqual:SGRPlaylistListIdentifier]) continue;
        UIView *page = SGRPlaylistPageOf(list);
        if (!page) return;
        SGRToolbarFade *fade = objc_getAssociatedObject(list, &kToolbarFade);
        if (!fade) {
            fade = [SGRToolbarFade new];
            fade.list = (id)list;
            objc_setAssociatedObject(list, &kToolbarFade, fade, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [list addObserver:fade forKeyPath:@"contentOffset" options:0 context:&kToolbarFade];
        }
        fade.page = page;
        fade.toolbar = toolbar;
        [fade update];
        return;
    }
}

%ctor {
    if (!SGRedesignedUI()) return;
    BOOL legacy = SGBelowiOS26(), centered = SGCurrentVisualMode() != SGModeNormal;
    if (!legacy && !centered) return;
    Class toolbar = toolbarClass();
    SGRPassView(toolbarChipsClass(), ^(UIView *v) {
        if (centered && v.window) {
            UIScrollView *tools = [v isKindOfClass:UIScrollView.class] ? (id)v : (id)SGRChildOfClass(v, UIScrollView.class);
            centerTools(tools, [v.superview isKindOfClass:toolbar] && SGRPlaylistPageOf(v));
        }
        if (legacy) toolbarPass(v.superview);
    });
    if (!legacy) return;
    SGRPassView(toolbar, ^(UIView *v) { toolbarPass(v); });
    SGRPassView(NSClassFromString(@"Toolbar_ChipKit.ToolbarChipControl"), ^(UIView *v) {
        if (!v.window || CGRectIsEmpty(v.bounds)) return;
        UIView *ancestor = v.superview;
        while (ancestor && ![ancestor isKindOfClass:toolbar]) ancestor = ancestor.superview;
        UIView *list = ancestor.superview;
        while (list && !([list isKindOfClass:UICollectionView.class] && [list.accessibilityIdentifier isEqual:SGRPlaylistListIdentifier]))
            list = list.superview;
        if (!list || !SGRPlaylistPageOf(list)) return;
        static char chipGlass;
        v.backgroundColor = UIColor.clearColor;
        UIView *glass = SGRGlassCapsuleInside(v, &chipGlass, v.bounds.size, NO);
        UIView *content = [glass isKindOfClass:UIVisualEffectView.class] ? ((UIVisualEffectView *)glass).contentView :
            [glass isKindOfClass:SGLegacyGlassView.class] ? ((SGLegacyGlassView *)glass).contentView : nil;
        if (content) {
            static char shadeKey;
            UIView *shade = objc_getAssociatedObject(content, &shadeKey);
            if (!shade) {
                shade = [[UIView alloc] initWithFrame:content.bounds];
                shade.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
                shade.userInteractionEnabled = NO;
                shade.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
                [content insertSubview:shade atIndex:0];
                objc_setAssociatedObject(content, &shadeKey, shade, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            shade.layer.cornerRadius = v.bounds.size.height/2;
        }
        for (UIView *part in v.subviews) {
            if (SGRIsGlassShape(part) || !CGSizeEqualToSize(part.bounds.size, v.bounds.size) ||
                SGClassNamed(part.class, @"Loading")) continue;
            part.backgroundColor = UIColor.clearColor;
            for (UIView *sub in part.subviews) if ([sub isKindOfClass:UIVisualEffectView.class]) SGRConcealView(sub);
        }
    });
    Class chip = NSClassFromString(@"_TtCE15Encore_ChipsKitO16EncoreFoundation6Encore8ChipView");
    SGRPassView(chip, ^(UIView *v) {
        if (v.window && SGRPlaylistHeaderOf(v)) SGRGlassEncoreChip(v);
    });
    SGRPassView(NSClassFromString(@"_TtCCE16Encore_ButtonKitO16EncoreFoundation6Encore6Button7Primary"), ^(UIView *v) {
        for (UIView *row = v.superview; row; row = row.superview) {
            if ([row.accessibilityIdentifier isEqual:SGRPlaylistCurationIdentifier] && SGRPlaylistHeaderOf(row)) {
                SGRGlassFlatBox(v, NO);
                return;
            }
            if ([row isKindOfClass:UICollectionView.class]) break;
        }
    });
}
