#import <Foundation/Foundation.h>
@class SGModRow;

#define SGKeyEchoCooldown @"spotifyglass.mixdj.cooldown."

// Main queue. Only Echo candidates are tested. Playback commands and the
// listener's queue never go through this filter.
BOOL SGEchoCooldownAllows(NSString *trackURI);
void SGEchoCooldownStarted(NSString *trackURI);
void SGEchoCooldownChanged(void);
SGModRow *SGEchoCooldownRow(void);
