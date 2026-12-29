#import "SGAppBackground.h"
#import "SGAppBackgroundStore.h"
#import "SGAppBackgroundView.h"
#import "Shared/Player/SGPlayingArtwork.h"
#import "Core/SGCore.h"
#import "Core/SGVisualMode.h"
#import "Core/SGTopController.h"

CGColorRef (*SGBackgroundPaint)(CALayer *, CGColorRef);
static NSMapTable<UIView *, SGAppBackgroundView *> *hosts;
static NSMapTable<UIView *, id> *fills;
static NSHashTable<UIView *> *decorations;
static BOOL updating;
static SGBackgroundMode appliedMode;
static NSString *const artistIdentifier = @"creator-page";
static char drawerBackgroundKey;

@interface SGBackgroundSizing : NSObject
@end
static SGBackgroundSizing *sizing;
static NSHashTable<CALayer *> *awaitingSize;

static void stopSizing(CALayer *layer) {
    if (![awaitingSize containsObject:layer]) return;
    [awaitingSize removeObject:layer];
    [layer removeObserver:sizing forKeyPath:@"bounds"];
}

CGColorRef SGBackgroundUnderlyingFill(UIView *view) {
    return view.layer.backgroundColor ?: (__bridge CGColorRef)[fills objectForKey:view];
}

@protocol SGPageField <NSObject>
@property (nonatomic, readonly) UIView *accentPage;
@end

static BOOL decoration(UIView *view) {
    return [view isKindOfClass:objc_lookUpClass("SGHomeGradientView")] ||
        [view isKindOfClass:objc_lookUpClass("SGRHomeTintView")] ||
        [view isKindOfClass:objc_lookUpClass("SGRPageAmbient")] ||
        ([view isKindOfClass:objc_lookUpClass("SGRArtworkField")] && [(id<SGPageField>)view accentPage]);
}

static BOOL libraryCard(NSString *identifier) {
    return [identifier isEqual:@"Components.UI.CardLibrary"] ||
        [identifier isEqual:@"Components.UI.AddArtistCardLibrary"] ||
        [identifier isEqual:@"Components.UI.AddPodcastCardLibrary"] ||
        [identifier isEqual:@"Components.UI.AddEventCardLibrary"] ||
        [identifier isEqual:@"Components.UI.ImportMusicCardLibrary"];
}

static BOOL excluded(UIView *view) {
    if (SGIsGlassSurface(view) || [view isKindOfClass:UIImageView.class] ||
        [view isKindOfClass:UILabel.class] || [view isKindOfClass:UITextView.class] ||
        [view isKindOfClass:objc_lookUpClass("SGRPlayerBackground")] ||
        [view isKindOfClass:objc_lookUpClass("SGRKaraokeView")] ||
        [view isKindOfClass:objc_lookUpClass("SGRSurfacePlate")] ||
        [view isKindOfClass:objc_lookUpClass("SGRSearchCardPlate")] ||
        [view isKindOfClass:SGAppBackgroundView.class] || [view isKindOfClass:UINavigationBar.class] ||
        [view isKindOfClass:UITabBar.class] || [view isKindOfClass:UISearchBar.class]) return YES;
    NSString *identifier = view.accessibilityIdentifier;
    // An artist is still a Detail page for ink. Keep its own canvas and
    // artwork field opaque even when a browsing host sits above it in the tree.
    if (appliedMode == SGBackgroundScene && [identifier isEqual:artistIdentifier]) return YES;
    if (([view isKindOfClass:UIControl.class] && !libraryCard(identifier)) ||
        [identifier isEqual:@"Components.UI.CardLibrary.Artwork"] || [identifier isEqual:@"Artwork.Row.Library"]) return YES;
    if ([identifier isEqual:@"sheet-view"] || [identifier isEqual:@"SPTNowPlayingBar"] ||
        [identifier isEqual:@"SearchToolBar.Header"] || [identifier hasPrefix:@"NPV"]) return YES;
    UIResponder *owner = view.nextResponder;
    if (![owner isKindOfClass:UIViewController.class]) return NO;
    // Keep the playlist's cover and its own color field. Stop at the page
    // boundary before installing a picture, clearing rows or hiding the field.
    if (appliedMode != SGBackgroundSolid && SGBackgroundPlaylistOwner(owner)) return YES;
    if ([owner isKindOfClass:objc_lookUpClass("SGPage")] || [owner isKindOfClass:UIAlertController.class] ||
        [owner isKindOfClass:objc_lookUpClass("_TtC18Search_FeatureImpl20HeaderViewController")]) return YES;
    Class cls = owner.class;
    if (SGDrawerContentController(cls)) return NO;
    if (SGClassNamed(cls, @"NowPlaying") || SGClassNamed(cls, @"NPV") || SGClassNamed(cls, @"Lyrics") ||
        SGClassNamed(cls, @"Settings") || SGClassNamed(cls, @"Sheet") || SGClassNamed(cls, @"Menu")) return YES;
    return [(UIViewController *)owner presentingViewController] != nil;
}

static BOOL searchSwitcher(UIView *view) {
    return [view.accessibilityIdentifier isEqual:@"SearchViewSwitcherViewController"];
}

static BOOL searchContent(UIView *view) {
    for (UIView *v = view; v; v = v.superview) {
        if ([v isKindOfClass:UICollectionReusableView.class] || [v isKindOfClass:UITableViewCell.class]) return NO;
        if (searchSwitcher(v)) return YES;
    }
    return NO;
}

static BOOL candidate(UIView *view, CGColorRef color) {
    if (!color || view.layer.cornerRadius > 0) return NO;
    if (objc_getAssociatedObject((__bridge id)color, SGBackgroundCanvasKey())) return YES;
    if (!SGIsBaseSurface(color)) return NO;
    NSString *identifier = view.accessibilityIdentifier;
    return [view isMemberOfClass:UIView.class] || [view isKindOfClass:UIScrollView.class] ||
        [view isKindOfClass:UICollectionReusableView.class] || [view isKindOfClass:UITableViewCell.class] ||
        SGBrowsingPage(view) || SGClassNamed(view.class, @"CellContentView") ||
        [view isKindOfClass:objc_lookUpClass("_TtC21YourLibrary_CommonKit22YourLibraryContentView")] ||
        [view isKindOfClass:objc_lookUpClass("_TtC21YourLibrary_CommonKit47YourLibrarySwipeableCollectionViewCellContainer")] ||
        libraryCard(identifier) || [identifier hasSuffix:@".Row.Library"] ||
        SGClassNamed(view.class, @"ListRow") || SGClassNamed(view.class, @"Shelf") ||
        [identifier hasPrefix:@"Components.UI.RetrievalRowElementUI"] || [identifier isEqual:@"Encore.ListRow"] ||
        searchContent(view);
}

static BOOL participating(UIView *view) {
    for (UIView *v = view; v; v = v.superview) {
        if (excluded(v) || decoration(v)) return NO;
        if ([hosts objectForKey:v]) return YES;
    }
    return NO;
}

// Auto Layout can attach a painted list or wrapper before it has a height. A hairline
// can start the same way, so wait for real bounds rather than stripping both.
static BOOL readyToClear(UIView *view) {
    if (!SGKeepsColor(view)) return YES;
    if (!view.bounds.size.height && ![awaitingSize containsObject:view.layer]) {
        [awaitingSize addObject:view.layer];
        [view.layer addObserver:sizing forKeyPath:@"bounds" options:0 context:NULL];
    }
    return NO;
}

static CGColorRef repaint(CALayer *layer, CGColorRef color) {
    if (updating) return color;
    UIView *view = (id)layer.delegate;
    if (![view isKindOfClass:UIView.class] || view.layer != layer) return color;
    if (hosts.count && candidate(view, color) && participating(view) && readyToClear(view)) {
        [fills setObject:(__bridge id)color forKey:view];
        return NULL;
    }
    [fills removeObjectForKey:view];
    return color;
}

static void bind(UIView *view) {
    if (decoration(view)) {
        if (!view.hidden) {
            [decorations addObject:view];
            view.hidden = YES;
        }
    } else {
        CGColorRef color = view.layer.backgroundColor;
        if (candidate(view, color) && readyToClear(view)) {
            [fills setObject:(__bridge id)color forKey:view];
            view.layer.backgroundColor = NULL;
        }
    }
}

@implementation SGBackgroundSizing
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(CALayer *)layer change:(NSDictionary *)change context:(void *)context {
    if (!layer.bounds.size.height) return;
    stopSizing(layer);
    UIView *view = (id)layer.delegate;
    if (![view isKindOfClass:UIView.class] || view.layer != layer || !view.window || !participating(view)) return;
    BOOL outer = updating;
    updating = YES;
    bind(view);
    updating = outer;
}
@end

static void restore(UIView *view) {
    stopSizing(view.layer);
    id fill = [fills objectForKey:view];
    if (fill) {
        [fills removeObjectForKey:view];
        if (!view.layer.backgroundColor) view.layer.backgroundColor = (__bridge CGColorRef)fill;
    }
    if ([decorations containsObject:view]) {
        [decorations removeObject:view];
        view.hidden = NO;
    }
    SGAppBackgroundView *host = [hosts objectForKey:view];
    if (host) {
        [hosts removeObjectForKey:view];
        if ([view isKindOfClass:UICollectionView.class]) {
            UICollectionView *list = (id)view;
            if (list.backgroundView == host) list.backgroundView = objc_getAssociatedObject(host, &drawerBackgroundKey);
        }
        [host removeFromSuperview];
        [NSNotificationCenter.defaultCenter postNotificationName:SGBackgroundHostDidChange object:view];
    }
}

SGAppBackgroundView *SGBackgroundForRoot(UIView *root) {
    return [hosts objectForKey:root];
}

CALayer *SGBackgroundSceneIn(UIView *container) {
    UIWindow *window = container.window;
    if (!window || SGBackgroundEffectiveMode() != SGBackgroundScene) return nil;
    for (UIView *v = container; v; v = v.superview)
        if ([v.accessibilityIdentifier isEqual:artistIdentifier]) return nil;
    // The previous page can remain mounted behind a horizontal push.
    SGAppBackgroundView *page = nil;
    CGFloat largest = 0;
    for (SGAppBackgroundView *host in hosts.objectEnumerator) {
        if (host.window != window) continue;
        BOOL hidden = NO;
        for (UIView *v = host; v && v != window; v = v.superview)
            if (v.hidden || v.alpha <= .01) { hidden = YES; break; }
        if (hidden) continue;
        CGRect visible = CGRectIntersection(container.bounds, [host convertRect:host.bounds toView:container]);
        if (CGRectIsEmpty(visible)) continue;
        CGFloat area = visible.size.width * visible.size.height;
        if (area > largest) { largest = area; page = host; }
    }
    return [page sceneIn:container];
}

void SGBackgroundRefreshRoot(UIView *root) {
    [[hosts objectForKey:root] refresh:objc_getAssociatedObject(root, SGBackgroundCanvasKey()) ?: SGPageColors];
}

static BOOL canHost(UIView *view, NSString *page) {
    return page && (![view isKindOfClass:UIScrollView.class] ||
                    ([page isEqual:@"drawer"] && [view isKindOfClass:UICollectionView.class]));
}

static void scan(UIView *view, BOOL inside) {
    if (excluded(view)) return;
    NSString *page = inside ? nil : SGBrowsingPage(view);
    if (canHost(view, page)) {
        inside = YES;
        if (![hosts objectForKey:view]) {
            SGAppBackgroundView *back = [[SGAppBackgroundView alloc] initWithFrame:view.bounds];
            back.protectsRows = ![page isEqual:@"home"];
            [hosts setObject:back forKey:view];
            if ([view isKindOfClass:UICollectionView.class]) {
                UICollectionView *list = (id)view;
                objc_setAssociatedObject(back, &drawerBackgroundKey, list.backgroundView, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                list.backgroundView = back;
            } else [view insertSubview:back atIndex:0];
            SGBackgroundRefreshRoot(view);
            [NSNotificationCenter.defaultCenter postNotificationName:SGBackgroundHostDidChange object:view];
        }
    }
    if (inside) bind(view);
    if (decoration(view)) return;
    for (UIView *child in view.subviews) scan(child, inside);
}

static void moved(UIView *view) {
    if (updating || !NSThread.isMainThread || [view isKindOfClass:UILabel.class] || [view isKindOfClass:UIImageView.class]) return;
    updating = YES;
    restore(view);
    if (view.window && !excluded(view)) {
        // A switcher child arrives with its list already painted, without a fresh UIView callback for every descendant.
        NSString *page = SGBrowsingPage(view);
        if (searchSwitcher(view.superview) && participating(view.superview)) {
            scan(view, YES);
        } else if (canHost(view, page)) {
            BOOL drawer = [page isEqual:@"drawer"];
            BOOL allowed = YES;
            for (UIView *v = view.superview; v; v = v.superview) {
                if (drawer) {
                    // One stationary wallpaper for the header and its scrolling rows.
                    if ([SGBrowsingPage(v) isEqual:@"drawer"] && canHost(v, @"drawer")) { allowed = NO; break; }
                } else if (excluded(v) || SGBrowsingPage(v)) { allowed = NO; break; }
            }
            if (allowed) scan(view, NO);
            else if (participating(view.superview)) scan(view, YES);
        } else if (hosts.count && (decoration(view) || candidate(view, view.layer.backgroundColor)) && participating(view.superview)) bind(view);
    }
    updating = NO;
}

// While a drawer list is attaching, leave its own work to the outer
// UICollectionView callback. Its cells still get their usual notifications.
static UIView *attachingDrawer;

%group SGBackgroundAttachments
%hook UIView
- (void)didMoveToWindow {
    %orig;
    if (SGBackgroundPaint && self != attachingDrawer) moved(self);
}
%end
%end

// TemplateKit can identify an already mounted detail as an artist. Undo
// both its own host and any clearing inherited from an outer browsing page.
%group SGArtistBackgroundAttachments
%hook _TtC32CreativeWorkPlatform_TemplateKit12TemplateView
- (void)setAccessibilityIdentifier:(NSString *)identifier {
    UIView *page = (UIView *)self;
    BOOL watching = SGBackgroundPaint && !updating && appliedMode == SGBackgroundScene &&
                    NSThread.isMainThread && page.window;
    BOOL wasArtist = watching && [page.accessibilityIdentifier isEqual:artistIdentifier];
    %orig;
    if (!watching || !page.window || wasArtist == [page.accessibilityIdentifier isEqual:artistIdentifier]) return;
    if (wasArtist) moved(page);
    else {
        updating = YES;
        SGForEachView(page, ^(UIView *view) { restore(view); });
        updating = NO;
    }
}
%end
%end

// A drawer list can move from a page with a stationary background to a
// window of its own. Check after UICollectionView has finished changing
// its backgroundView. The UIView callback can run before that handoff.
%group SGDrawerAttachments
%hook UICollectionView
- (void)didMoveToWindow {
    if (!SGBackgroundPaint || updating || !NSThread.isMainThread || !SGDrawerListClass(self.class)) {
        %orig;
        return;
    }
    UIView *outer = attachingDrawer;
    attachingDrawer = self;
    @try {
        %orig;
    } @finally {
        attachingDrawer = outer;
    }
    if (SGBackgroundPaint) moved(self);
}
%end
%end

static void stop(void) {
    SGBackgroundPaint = NULL;
    for (CALayer *layer in awaitingSize.allObjects) stopSizing(layer);
    for (UIView *view in fills.keyEnumerator.allObjects) restore(view);
    for (UIView *view in decorations.allObjects) restore(view);
    for (UIView *root in hosts.keyEnumerator.allObjects) restore(root);
}

static void refreshAll(void) {
    for (UIView *root in hosts) SGBackgroundRefreshRoot(root);
}

static void reconcile(void) {
    SGBackgroundMode mode = SGBackgroundEffectiveMode();
    if (SGNativeUI()) SGEnablePlayingArtwork(mode == SGBackgroundArtwork);
    if (mode == SGBackgroundDefault) {
        if (SGBackgroundPaint) stop();
        return;
    }
    // Pages stay mounted under Settings. Rebuild only when a mounted page
    // starts or stops participating, including a missing photo falling back to a scene.
    BOOL playlistsChanged = (appliedMode == SGBackgroundSolid) != (mode == SGBackgroundSolid);
    BOOL artistsChanged = (appliedMode == SGBackgroundScene) != (mode == SGBackgroundScene);
    appliedMode = mode;
    if (SGBackgroundPaint && (playlistsChanged || artistsChanged) && SGFirstView(SGAppWindow(), ^BOOL(UIView *view) {
        return (playlistsChanged && SGBackgroundPlaylistOwner(view.nextResponder)) ||
               (artistsChanged && [view.accessibilityIdentifier isEqual:artistIdentifier]);
    })) stop();
    if (!hosts) {
        hosts = [NSMapTable weakToStrongObjectsMapTable];
        fills = [NSMapTable weakToStrongObjectsMapTable];
        decorations = [NSHashTable weakObjectsHashTable];
        awaitingSize = [NSHashTable weakObjectsHashTable];
        sizing = [SGBackgroundSizing new];
        %init(SGBackgroundAttachments);
    }
    static BOOL modeAttachments;
    if (!modeAttachments && SGCurrentVisualMode()) {
        modeAttachments = YES;
        %init(SGArtistBackgroundAttachments);
        %init(SGDrawerAttachments);
    }
    if (SGBackgroundPaint) { refreshAll(); return; }
    updating = YES;
    SGBackgroundPaint = repaint;
    UIWindow *window = SGAppWindow();
    if (window) scan(window, NO);
    updating = NO;
}

%ctor {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserverForName:NSUserDefaultsDidChangeNotification object:NSUserDefaults.standardUserDefaults
            queue:nil usingBlock:^(NSNotification *note) {
                if (NSThread.isMainThread) SGBackgroundReload();
                else dispatch_async(dispatch_get_main_queue(), ^{ SGBackgroundReload(); });
            }];
        [center addObserverForName:SGBackgroundThemeWillChange object:nil queue:nil usingBlock:^(NSNotification *note) {
            if (SGBackgroundPaint) stop();
        }];
        for (NSString *name in @[SGAppBackgroundChanged, SGPageThemeDidChange, SGVisualModeDidChange])
            [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) { reconcile(); }];
        [center addObserverForName:SGModeStrengthDidChange object:nil queue:nil usingBlock:^(NSNotification *note) {
            if (SGBackgroundEffectiveMode() == SGBackgroundScene) refreshAll();
        }];
        [center addObserverForName:SGCurrentArtworkDidChange object:nil queue:nil usingBlock:^(NSNotification *note) {
            if (SGBackgroundEffectiveMode() == SGBackgroundArtwork) refreshAll();
        }];
        [center addObserverForName:UIAccessibilityDarkerSystemColorsStatusDidChangeNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { refreshAll(); }];
        SGBackgroundReload();
        if (!SGBackgroundPaint && SGBackgroundEffectiveMode() == SGBackgroundScene) reconcile();
    });
}
