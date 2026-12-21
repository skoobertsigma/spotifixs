#import <UIKit/UIKit.h>

// Echo headphones around a waveform that rises when the DJ is on. Both images are drawn on the
// main thread at the requested height and round(height * 1.2) wide. No external artwork is needed.

// Single-color template for the player, menus, notices and settings tiles.
UIImage *SGMixDJBadge(BOOL on, CGFloat height);

// Original-color header artwork, in muted lavender when off. Keeps the original entry point for callers.
UIImage *SGMixDJBall(BOOL lit, CGFloat height);
