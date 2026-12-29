#pragma once
#import <UIKit/UIKit.h>
@class SPTPlayerState;

#define SGKeyAlbumThemes @"spotifyglass.redesign.albumThemes"

UIViewController *SGAlbumThemesPage(void);
// -1 means follow the schedule or manual mode. Normal (0) is an explicit override.
NSInteger SGAlbumThemeForState(SPTPlayerState *state);

@interface SGAlbumThemeMenu : NSObject
+ (UIMenu *)menuForAlbumURI:(NSString *)uri title:(NSString *)title artist:(NSString *)artist;
@end
