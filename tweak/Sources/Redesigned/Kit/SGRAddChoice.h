#pragma once
#import "Core/SGPrefs.h"
#import "SGRFocus.h"
#import "SGRRefinements.h"

// Preserve the legacy switch, including an explicit Off, when no style has been chosen.
static inline SGRPlayerAddStyle SGRPreferredAddStyle(void) {
    NSInteger stored = SGInt(SGRKeyPlayerAddStyle, -1);
    if (stored == -1 && ![NSUserDefaults.standardUserDefaults objectForKey:SGRKeyPlayerStarAdd]
        && !SGHidden(SGKeyStock)) return SGRFocus() ? SGRPlayerAddStyleHeart : SGRPlayerAddStyleEchoHeart;
    return SGRPlayerAddStyleFrom(stored, SGHidden(SGRKeyPlayerStarAdd));
}
