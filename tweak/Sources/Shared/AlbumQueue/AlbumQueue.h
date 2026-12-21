#import <Foundation/Foundation.h>
@class UIView, UIViewController;
BOOL SGAlbumQueueIsAlbumURI(NSString *uri);
// SGAlbumQueueNotice, the confirmation notice shown under the Dynamic Island, is declared in AlbumQueueNotice.h.
// Its Spotifix variants (the MixDJ, AutoMix and DJ queue use them): a notice that stays until replaced, one held for
// `stay` seconds (0 for the usual), and one with a drawn mark in place of a symbol (taken as a template, so it wears
// the notice's tint; `symbol` stands in when `image` is nil). AlbumQueueMenu.x implements them.
#import "AlbumQueueNotice.h"
@interface SGAlbumQueueNotice ()
+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol persistent:(BOOL)persistent;
+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol persistent:(BOOL)persistent
          stay:(NSTimeInterval)stay;
+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail image:(UIImage *)image symbol:(NSString *)symbol;
+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail image:(UIImage *)image symbol:(NSString *)symbol
          stay:(NSTimeInterval)stay;
@end

// Spotify's ⋯ buttons. An album header's identifier ends in the album's id.
#define SGAlbumQueueButtonPrefix @"Components.UI.ContextMenuButton-"

// Records the album of a tapped header ⋯, checked against Spotify's Creative Work page.
void SGAlbumQueueMarkSource(UIView *view);
void SGAlbumQueueInstall(UIViewController *menu);
// Resolves the album, then uses Spotify's bulk queue command. Completion is on main.
void SGAlbumQueueAdd(NSString *uri, void (^done)(NSUInteger count, NSString *error));
void SGQueueTrackURIs(NSArray<NSString *> *uris, void (^done)(BOOL queued));
// Strict context response parser: order and repeated tracks are preserved; partial albums fail.
NSArray<NSString *> *SGAlbumQueueTrackURIs(id context, NSString *uri, NSString **error);
