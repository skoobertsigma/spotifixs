// The base of every page of the mod's, pushable onto Spotify's own navigation stack.
#import <UIKit/UIKit.h>

@interface SGPage : UITableViewController
// Once a second while this page is visible and the app active; nil for a static page.
@property (nonatomic) SEL refreshSelector;
// A search overlay may cover the table without sending viewDidDisappear.
@property (nonatomic) BOOL refreshPaused;
@end

extern void (^SGSettingsBarLayout)(SGPage *page);

// Registers SGPage as one of Spotify's pages; called once, from the settings hook's %ctor.
void SGRegisterPages(void);
// Pages that supply their own Back and Set controls own the full screen.
@protocol SGStandaloneSettingsPage <NSObject>
@end

// Pushes the page if it can go on Spotify's stack, presents it otherwise.
void SGShowPage(UIViewController *owner, UIViewController *page);
// Mod Settings, pushed onto the selected tab's stack; `source` is any view on the tab bar.
void SGOpenModSettings(UIView *source);
