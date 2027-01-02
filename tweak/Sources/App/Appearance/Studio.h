// Tap the sample player to compare accents before saving. Quick swatches and
// the app icon gallery sit above the given sections. The accent written is the stored look's
// (Redesigned/Kit/SGRAccent.h or Native/Appearance/Appearance.h), so a page opened after flipping Redesigned UI sets
// the colour the restart brings.
#import <UIKit/UIKit.h>

@class SGModSection;

UIViewController *SGStudioAppearancePage(NSArray<SGModSection *> *sections);
