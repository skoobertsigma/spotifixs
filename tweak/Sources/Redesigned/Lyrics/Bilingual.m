#import "LyricsText.h"
#import "AutoTranslation.h"
#import "Shared/PlayerExtras/PlayerExtras.h"
#import "Settings/SGModPage.h"
#import "Core/SGLocalize.h"

NSString *SGBilingualTitle(void) { return SGL(@"extras.bilingual.title", @"Bilingual lyrics"); }

UIViewController *SGBilingualPage(void) {
    SGModRow *shown = SGOptionRow(SGBilingualTitle(), nil, SGRKeyBilingualLyrics);
    shown.changed = ^(BOOL on) {
        [NSNotificationCenter.defaultCenter postNotificationName:SGRLyricsTextDidChangeNotification object:nil];
    };
    NSMutableArray *style = [NSMutableArray arrayWithObject:SGRLyricsTextSizesRow()];
    for (SGRLyricsText text = SGRLyricsTextLyrics; text <= SGRLyricsTextTranslation; text++) {
        [style addObject:SGPageRow(SGRLyricsTextName(text), ^UIViewController *{
            return SGRLyricsTextLookPage(text);
        })];
    }
    return [[SGModPage alloc] initWithTitle:SGBilingualTitle()
        intro:SGL(@"extras.bilingual.intro", @"Show original lyrics, pronunciation and translation together when available. Style each separately. Turn this off to return to your usual language choices.")
        sections:@[SGSection(nil, @[shown]), SGSection(nil, style),
            SGSection(nil, @[SGRAutoTranslationRow(), SGRAutoTranslationOrderRow()])] footer:nil];
}
