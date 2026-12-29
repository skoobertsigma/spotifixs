#pragma once
#import "LibraryExtras.h"
#import "Core/SGLocalize.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/Navigation/Links.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

NSString *SGLibText(id value);
NSString *SGLibURI(NSString *text, NSString *kind); // nil kind allows track or album
NSString *SGLibCurrent(BOOL album);
NSString *SGLibLink(void);
NSString *SGLibSong(void);
NSString *SGLibKey(NSString *collection, SGAccountScope *account);
NSString *SGLibUnavailable(void);
void SGLibNotice(NSString *title, NSString *detail, BOOL success);
void SGLibDidChange(SGAccountScope *account);
void SGLibPlay(NSArray<NSString *> *songs, SGAccountScope *account);

// A property-list record contains uri, title and artist even when offline.
NSDictionary *SGLibRecord(NSString *uri, id title, id artist);
BOOL SGLibValidRecord(id entry, BOOL allowAlbum);
void SGLibLookup(NSString *uri, SGAccountScope *account, void (^reply)(NSDictionary *entry));

@interface SGLibraryPage : SGPage
@property (nonatomic, readonly) SGAccountScope *account;
@property (nonatomic, copy) NSString *intro;
- (instancetype)initWithTitle:(NSString *)title intro:(NSString *)intro;
- (void)accountChanged;
- (void)populate;
- (void)refresh;
- (void)section:(NSString *)name;
- (void)row:(NSString *)name detail:(NSString *)detail icon:(NSString *)icon action:(dispatch_block_t)action;
- (void)item:(NSString *)name detail:(NSString *)detail icon:(NSString *)icon
      action:(dispatch_block_t)action remove:(dispatch_block_t)remove;
- (void)prompt:(NSString *)title hint:(NSString *)hint initial:(NSString *)value apply:(void (^)(NSString *text))apply;
- (void)askURI:(NSString *)kind title:(NSString *)title apply:(void (^)(NSString *uri))apply;
@end
