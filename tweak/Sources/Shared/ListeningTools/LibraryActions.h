#pragma once
#import <UIKit/UIKit.h>

UIMenu *SGLibrarySongMenu(NSString *uri);
UIAction *SGListenLaterAction(NSString *uri);
// An album or playlist menu has a hidden Spotify sheet to dismiss first.
UIAction *SGLibraryPageAction(NSString *uri, void (^selected)(dispatch_block_t));
