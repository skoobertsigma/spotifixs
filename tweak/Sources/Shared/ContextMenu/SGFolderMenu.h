#import <UIKit/UIKit.h>

#define SGFolderRowIdentifier @"app.retrine.folderCover"
#define SGFolderHeaderIdentifier @"YourLibraryFolderHeader.contextMenu"

void SGEditFolderCover(NSString *uri, NSString *title);
void SGFolderMenuInstall(UIViewController *sheet);
UIView *SGFolderMenuSource(UIViewController *sheet);
