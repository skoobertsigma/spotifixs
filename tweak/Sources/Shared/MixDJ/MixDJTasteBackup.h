#import <Foundation/Foundation.h>
@class SGModRow;

// Install-local Files permission, excluded from settings exports and diagnostics by SGPrivatePreferenceKeys.
#define SGKeyMixDJTasteFiles @"spotifyglass.mixdj.taste.files"

SGModRow *SGMixDJTasteBackupRow(void (^reload)(void));
void SGMixDJTasteBackupResume(void);
void SGMixDJTasteBackupChanged(void);
void SGMixDJTasteBackupStop(void);
