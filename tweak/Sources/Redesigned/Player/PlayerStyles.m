#import "PlayerStyles.h"
#import "PlayerStylesClock.h"
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRRefinements.h"
#import "Redesigned/Lyrics/SGRKaraokeView.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Shared/HeadGestures/HeadGestures.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Shared/LyricsSources/LyricsSources.h"
#import "Shared/Player/SGPlayerClock.h"
#import "Player.h"
#import "PlayerTransport.h"
#import "PlayerTrackMotion.h"

// Persisted in gallery order. Reopening Player styles remembers the choice,
// while leaving the normal player and its background preferences intact.
typedef NS_ENUM(NSInteger, SGRStyleKind) {
    SGRStyleHero, SGRStyleVinyl, SGRStyleCinema, SGRStyleClassic,
    SGRStyleBedside, SGRStyleArc, SGRStyleTime, SGRStyleEnd
};

static NSInteger SGRStyleCount(void) { return SGRStyleEnd; }

static NSString *SGRStyleName(NSInteger index) {
    switch (index) {
        case SGRStyleHero: return SGL(@"player.styles.flagship", @"Flagship");
        case SGRStyleVinyl: return SGL(@"player.styles.turntable", @"Turntable");
        case SGRStyleCinema: return SGL(@"player.styles.cinema", @"Cinema");
        case SGRStyleClassic: return SGL(@"player.styles.wheel", @"Click Wheel");
        case SGRStyleBedside: return SGL(@"player.styles.bedside", @"Bedside");
        case SGRStyleTime: return SGL(@"player.styles.timeline", @"Timeline");
        default: return SGL(@"settings.visualizer.style.choice.poster", @"Poster");
    }
}

#import "PlayerStylesSurface.inc"
#import "PlayerStylesPoster.inc"
#import "PlayerStylesObjects.inc"
#import "PlayerStylesLayouts.inc"
#import "PlayerStylesGallery.inc"

static SGRStyleSurface *SGRMakeStyle(NSInteger index, CGSize size, BOOL preview) {
    CGRect frame = (CGRect){CGPointZero, size};
    SGRStyleSurface *surface;
    switch (index) {
        case SGRStyleHero: surface = [[SGRStyleDeck alloc] initWithFrame:frame]; break;
        case SGRStyleBedside: surface = [[SGRStyleBed alloc] initWithFrame:frame]; break;
        case SGRStyleVinyl: surface = [[SGRStyleTurntable alloc] initWithFrame:frame]; break;
        case SGRStyleCinema: surface = [[SGRStyleWide alloc] initWithFrame:frame]; break;
        case SGRStyleTime: surface = [[SGRStyleTimeline alloc] initWithFrame:frame]; break;
        case SGRStyleClassic: surface = [[SGRStyleWheel alloc] initWithFrame:frame]; break;
        default: surface = [[SGRStylePoster alloc] initWithFrame:frame]; break;
    }
    surface.preview = preview;
    surface.userInteractionEnabled = !preview;
    return surface;
}

static void placeStyle(SGRStyleSurface *face, CGSize size, UIEdgeInsets margins) {
    BOOL rotate = [face isKindOfClass:SGRStyleWide.class] && size.height > size.width;
    face.bounds = CGRectMake(0, 0, rotate ? size.height : size.width, rotate ? size.width : size.height);
    face.center = CGPointMake(size.width / 2, size.height / 2);
    face.transform = rotate ? CGAffineTransformMakeRotation(M_PI_2) : CGAffineTransformIdentity;
    face.margins = rotate ? UIEdgeInsetsMake(margins.right, margins.top, margins.left, margins.bottom) : margins;
}

#if !defined(SGR_STYLE_SURFACES_ONLY)
#import "PlayerMix.h"
#import "PlayerStylesTransitions.inc"
#import "PlayerStylesSettings.inc"
#import "PlayerStylesSession.inc"
#endif
