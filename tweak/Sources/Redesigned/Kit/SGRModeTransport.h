#pragma once
#import "SGRModeFinish.h"

// The picker renders the selected mode, which may differ from the launch
// choice. These only paint behind existing controls and never take a touch.
// Returns the vertical offset that fits, so the symbol can share the key center.
CGFloat SGRModePlaceKey(UIView *host, SGVisualMode mode, BOOL play, CGFloat diameter, CGFloat verticalOffset);
void SGRModeConnectKeys(UIView *host, SGVisualMode mode, UIView *previous, UIView *play, UIView *next, BOOL onPage);
void SGRModeMarkSeparator(CALayer *line, SGVisualMode mode, BOOL rtl);
void SGRModeMarkPlaying(UIView *cell, UIView *row, SGVisualMode mode, BOOL playing);
