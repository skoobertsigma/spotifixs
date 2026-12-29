#pragma once
#import <UIKit/UIKit.h>

UIViewController *SGListenLaterPage(void);
UIViewController *SGComparePlaylistsPage(void);
UIViewController *SGPreferredVersionsPage(void);
UIViewController *SGPersonalTagsPage(void);
UIViewController *SGProducerPage(void);

// Main queue, after the source menu dismisses. Accept Spotify URIs and public links.
void SGListenLaterAdd(NSString *uri);       // track or album
void SGComparePlaylist(NSString *uri);      // playlist, preselects the first list
void SGPreferVersion(NSString *uri);        // track to replace
void SGTagSong(NSString *uri);              // track
void SGExploreProducers(NSString *uri);     // track
