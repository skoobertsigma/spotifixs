#import <Foundation/Foundation.h>

@class UIImage;

// A build may supply a project key. Personal keys stay in Keychain.
// Only the lookup switch is stored in preferences.
#define SGKeyFanartLogos @"spotifyglass.redesign.artist.fanartLogos"
#define SGFanartKeyDidChange @"spotifyglass.fanart.keyChanged"
NSString *SGFanartProjectKey(void);
NSString *SGFanartKey(void);
BOOL SGFanartHasPersonalKey(void);
BOOL SGFanartValidKey(NSString *key);
BOOL SGFanartSaveKey(NSString *key); // nil removes it
NSString *SGMarkAudioKey(void); // optional v2 key, read on the provider queue
void SGFanartLogo(NSString *artistURI, void (^done)(UIImage *image, BOOL definitive));
