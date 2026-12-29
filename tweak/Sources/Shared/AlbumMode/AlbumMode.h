#pragma once
#import <Foundation/Foundation.h>

@class SGModRow;

#define SGKeyAlbumMode @"spotifyglass.albumMode"

SGModRow *SGAlbumModeRow(void);
// The playback gate is separate from each feature's saved preference.
BOOL SGAlbumModeActive(void);
void SGMixDJAlbumModeChanged(void);
