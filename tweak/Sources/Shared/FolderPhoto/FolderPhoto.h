#import <UIKit/UIKit.h>

// Main thread. A cold lookup returns nil while the thumbnail loads. The notification's object is
// the folder key, posted when a stored image becomes available and after a save or removal.
extern NSNotificationName const SGFolderPhotoChanged;
UIImage *SGFolderPhoto(NSString *key);
void SGEditFolderPhoto(UIView *anchor, NSString *key, NSString *title);
