#import "LibraryActions.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/LibraryExtras/LibraryExtras.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

static UIAction *shortcut(NSString *uri, NSString *name, NSString *title, NSString *symbol,
                          void (*perform)(NSString *), BOOL playing, void (^selected)(dispatch_block_t)) {
    NSString *identifier = [@"library." stringByAppendingString:name];
    SGAccountScope *account = SGAccountScope.current;
    dispatch_block_t fire = ^{
        if (account != SGAccountScope.current) return;
        if (playing && ![uri isEqual:SGURIString(SGPlayerState().track.URI)]) return;
        SGMarkFeatureSeen([@"160.listening." stringByAppendingString:name]);
        perform(uri);
    };
    return [UIAction actionWithTitle:title image:[UIImage systemImageNamed:symbol] identifier:identifier
        handler:^(UIAction *action) {
            if (selected) selected(fire);
            else dispatch_async(dispatch_get_main_queue(), fire);
        }];
}

static UIAction *later(NSString *uri, BOOL playing, void (^selected)(dispatch_block_t)) {
    return shortcut(uri, @"later", SGL(@"library.later", @"Listen Later"), @"tray.and.arrow.down", SGListenLaterAdd, playing, selected);
}

UIAction *SGListenLaterAction(NSString *uri) {
    return SGSpotifyValidURI(uri, @"track") ? later(uri, NO, nil) : nil;
}

UIAction *SGLibraryPageAction(NSString *uri, void (^selected)(dispatch_block_t)) {
    if (SGSpotifyValidURI(uri, @"album")) return later(uri, NO, selected);
    if (!SGSpotifyValidURI(uri, @"playlist")) return nil;
    return shortcut(uri, @"compare", SGL(@"library.compare", @"Playlist Comparison"), @"square.on.square", SGComparePlaylist, NO, selected);
}

UIMenu *SGLibrarySongMenu(NSString *uri) {
    if (!SGSpotifyValidURI(uri, @"track")) return nil;
    return [UIMenu menuWithTitle:SGL(@"settings.library.title", @"Library") image:[UIImage systemImageNamed:@"books.vertical"]
        identifier:@"libraryActions" options:0 children:@[
            later(uri, YES, nil),
            shortcut(uri, @"tags", SGL(@"library.tags", @"Personal Tags"), @"tag", SGTagSong, YES, nil),
            shortcut(uri, @"versions", SGL(@"library.versions", @"Preferred Song Versions"), @"checkmark.seal", SGPreferVersion, YES, nil),
            shortcut(uri, @"producers", SGL(@"library.producers", @"Producer Explorer"), @"person.2", SGExploreProducers, YES, nil),
        ]];
}
