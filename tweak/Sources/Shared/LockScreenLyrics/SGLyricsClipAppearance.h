#import "SGLyricsClip.h"
#import "Shared/Fonts/Fonts.h"

// Both the lock screen and its gallery use the face registered for this
// launch, including an imported family's current generation.
static inline SGLyricsClipFont SGLyricsClipCurrentFont(void) {
    switch (SGAppFontDrawn()) {
        case SGAppFontRounded: return (SGLyricsClipFont){SGLyricsClipFontRounded, nil};
        case SGAppFontSerif:   return (SGLyricsClipFont){SGLyricsClipFontSerif, nil};
        case SGAppFontMono:    return (SGLyricsClipFont){SGLyricsClipFontMono, nil};
        case SGAppFontCustom:  return (SGLyricsClipFont){SGLyricsClipFontFamily, SGAppFontFamilyDrawn(), SGAppFontImportRevisionDrawn()};
        case SGAppFontFamily:
        case SGAppFontLibrary: return (SGLyricsClipFont){SGLyricsClipFontFamily, SGAppFontFamilyDrawn()};
        default:               return (SGLyricsClipFont){0};
    }
}
