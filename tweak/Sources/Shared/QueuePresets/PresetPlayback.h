#import <Foundation/Foundation.h>

@class SGAccountScope;

typedef NS_ENUM(NSInteger, SGPresetOutcome) {
    SGPresetUnavailable, SGPresetUnconfirmed, SGPresetRestored
};

// Main queue, only after the user confirms replacing playback.
void SGPresetRestore(NSDictionary *record, SGAccountScope *account, void (^done)(SGPresetOutcome));
