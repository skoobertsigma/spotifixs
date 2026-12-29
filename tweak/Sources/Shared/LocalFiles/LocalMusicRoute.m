#import "LocalMusicPages.h"
#import "Core/SGLocalize.h"
#import "Shared/ArtworkManager/SGLibraryArtwork.h"
#import "Shared/Navigation/Links.h"
#import "Shared/WireGuard/SGWGABI.h"

// Only intercept the library's own selection event. A similarly named playlist,
// a long press, playback, and opening the original list by URI all stay native.
static BOOL openLocalCollection(UICollectionView *list, NSIndexPath *path) {
    if (!NSThread.isMainThread || !path || list.isEditing) return NO;
    UICollectionViewCell *cell = [list cellForItemAtIndexPath:path];
    if (!cell || ![[list indexPathForCell:cell] isEqual:path]) return NO;
    NSString *uri = [SGRLibraryItem libraryURIIn:cell];
    if (![uri hasPrefix:@"spotify:local-files"]) return NO;
    NSString *base = [uri componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"?#"]].firstObject;
    if (![base isEqual:@"spotify:local-files"]) return NO;
    UIResponder *host = list.nextResponder;
    while (host && ![host isKindOfClass:UIViewController.class]) host = host.nextResponder;
    UIViewController *owner = (id)host;
    while (owner.parentViewController && ![owner.parentViewController isKindOfClass:UINavigationController.class] &&
           ![owner.parentViewController isKindOfClass:UITabBarController.class]) owner = owner.parentViewController;
    if (!owner || owner.presentedViewController ||
        (owner.navigationController && owner.navigationController.topViewController != owner)) return NO;

    SGLocalMusicPage *page = (id)SGLocalMusicLibraryPage(NO);
    NSString *title = [@"Spotify · " stringByAppendingString:SGL(@"settings.localfiles.title", @"Local files")];
    page.spotifyListAction = [UIAction actionWithTitle:title image:[UIImage systemImageNamed:@"list.bullet.rectangle"]
        identifier:@"local.spotify-list" handler:^(UIAction *action) {
            SGOpenSpotifyURI([NSURL URLWithString:uri]);
        }];
    [list deselectItemAtIndexPath:path animated:NO];
    SGShowPage(owner, page);
    return YES;
}

static void installLocalSelection(Class binder) {
    SEL selector = @selector(collectionView:didSelectItemAtIndexPath:);
    Method method = class_getInstanceMethod(binder, selector);
    if (!SGWGMethodMatches(method, "v", @[@"@", @"@"])) return;
    void (*original)(id, SEL, UICollectionView *, NSIndexPath *) = (void *)method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(^(id target, UICollectionView *list, NSIndexPath *path) {
        if (!openLocalCollection(list, path)) original(target, selector, list, path);
    });
    class_replaceMethod(binder, selector, replacement, method_getTypeEncoding(method));
}

__attribute__((constructor)) static void installLocalMusicRoute(void) {
    @autoreleasepool {
        installLocalSelection(NSClassFromString(@"_TtC28YourLibrary_YourLibraryXImpl28YourLibraryContentViewBinder"));
        installLocalSelection(NSClassFromString(@"_TtC21YourLibrary_CommonKit51YourLibraryReusableContentBinderCollectionInterface"));
        installLocalSelection(NSClassFromString(@"_TtC28YourLibrary_YourLibraryXImpl34YourLibrarySearchContentViewBinder"));
    }
}
