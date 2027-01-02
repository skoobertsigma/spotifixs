#import "SGLockScreenSample.h"
#import "AnimatedArtwork.h"
#import "Core/SGCore.h"
#import "Shared/LockScreenLyrics/SGLyricsClipAppearance.h"
#import "Shared/LockScreenLyrics/SGLyricsClipDrawing.h"
#import "Shared/LyricsBackground/LyricsBackground.h"
#import "Shared/LyricsBackground/LyricsBackgroundSettings.h"

static UIImageView *symbol(NSString *name, CGFloat points) {
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:points weight:UIImageSymbolWeightMedium];
    UIImageView *view = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:name withConfiguration:config]];
    view.tintColor = UIColor.whiteColor;
    view.contentMode = UIViewContentModeCenter;
    return view;
}

static UIView *playerCard(UIImage *cover, BOOL moving) {
    UIImageView *thumb = [[UIImageView alloc] initWithImage:cover];
    thumb.layer.cornerRadius = 8;
    thumb.clipsToBounds = YES;
    [thumb.widthAnchor constraintEqualToConstant:44].active = YES;
    [thumb.heightAnchor constraintEqualToConstant:44].active = YES;
    UILabel *title = [UILabel new], *artist = [UILabel new];
    title.text = SGLockSampleTitle;
    title.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    title.textColor = UIColor.whiteColor;
    artist.text = SGLockSampleArtist;
    artist.font = [UIFont systemFontOfSize:15];
    artist.textColor = [UIColor colorWithWhite:1 alpha:.68];
    UIStackView *track = [[UIStackView alloc] initWithArrangedSubviews:@[title, artist]];
    track.axis = UILayoutConstraintAxisVertical;
    UIImageView *motion = symbol(moving ? @"livephoto" : @"livephoto.slash", 21);
    [motion setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *heading = [[UIStackView alloc] initWithArrangedSubviews:@[thumb, track, motion]];
    heading.spacing = 12;
    heading.alignment = UIStackViewAlignmentCenter;
    UIView *bar = [UIView new], *played = [UIView new];
    bar.backgroundColor = [UIColor colorWithWhite:1 alpha:.25];
    played.backgroundColor = [UIColor colorWithWhite:1 alpha:.85];
    bar.layer.cornerRadius = played.layer.cornerRadius = 2;
    played.translatesAutoresizingMaskIntoConstraints = NO;
    [bar addSubview:played];
    [NSLayoutConstraint activateConstraints:@[
        [bar.heightAnchor constraintEqualToConstant:4],
        [played.widthAnchor constraintEqualToAnchor:bar.widthAnchor multiplier:.38],
        [played.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor],
        [played.topAnchor constraintEqualToAnchor:bar.topAnchor],
        [played.bottomAnchor constraintEqualToAnchor:bar.bottomAnchor],
    ]];
    UIStackView *controls = [[UIStackView alloc] initWithArrangedSubviews:@[
        symbol(@"backward.fill", 22), symbol(@"pause.fill", 29), symbol(@"forward.fill", 22)]];
    controls.distribution = UIStackViewDistributionFillEqually;
    UIStackView *card = [[UIStackView alloc] initWithArrangedSubviews:@[heading, bar, controls]];
    card.axis = UILayoutConstraintAxisVertical;
    card.spacing = 15;
    card.layoutMarginsRelativeArrangement = YES;
    card.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(16, 18, 16, 18);
    card.backgroundColor = [UIColor colorWithWhite:.13 alpha:.78];
    card.layer.cornerRadius = 28;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    return card;
}

UIView *SGLockArtworkSample(NSString *key, NSInteger index, CGSize size) {
    // Snapshot on main. Never take the artwork migration, player, or video
    // acquisition path while the gallery browses a proposed value.
    SGLockArtwork artwork = [key isEqual:SGKeyLockScreenArtwork] ? index : SGInt(SGKeyLockScreenArtwork, SGLockArtworkOff);
    BOOL pickingStyle = [key isEqual:SGKeyLockScreenLyricsStyle];
    BOOL pickingBackground = [key isEqual:SGLyricsBackgroundLockScreen];
    BOOL pickingLayout = [key isEqual:SGKeyLockScreenLyricsLayout];
    BOOL pickingSize = [key isEqual:SGKeyLockScreenLyricsSize];
    if (pickingStyle || ((pickingLayout || pickingSize) && !SGLockArtworkShowsLyrics(artwork))) artwork = SGLockArtworkLyrics;
    SGLyricsBackgroundStyle background = SGLyricsBackgroundRead(SGLyricsBackgroundLockScreen);
    if (pickingBackground) {
        background.mode = (SGLyricsBackgroundMode)index;
        artwork = SGLockArtworkShowsLyrics(artwork) ? SGLockArtworkLyrics : SGLockArtworkEverySong;
    }
    SGLyricsClipLayout layout = pickingLayout ? index : SGInt(SGKeyLockScreenLyricsLayout, SGLyricsClipLeft);
    // Scenes and Over the artwork supply their own backgrounds. Demonstrate
    // the fallback on a layout that actually uses it.
    if ((pickingStyle || pickingBackground) && (SGLyricsClipIsScene(layout) || layout == SGLyricsClipOverArtwork))
        layout = SGLyricsClipLeft;
    SGLyricsClipTextSize textSize = SGLyricsClipNormalizedTextSize(pickingSize ? index : SGInt(SGKeyLockScreenLyricsSize, SGLyricsClipTextMedium));
    BOOL lyrics = SGLockArtworkShowsLyrics(artwork);
    BOOL scene = lyrics && SGLyricsClipIsScene(layout);
    BOOL over = lyrics && layout == SGLyricsClipOverArtwork;
    BOOL dimmed = over && SGFlag(SGKeyLockScreenDimArtwork, NO);
    BOOL motion = artwork == SGLockArtworkMotion || (artwork == SGLockArtworkMotionLyrics && !scene && (!over || dimmed));
    BOOL breathe = artwork == SGLockArtworkEverySong || (lyrics && !scene && !motion &&
        (pickingStyle ? index : SGInt(SGKeyLockScreenLyricsStyle, SGLyricsClipStill)) == SGLyricsClipAnimated);
    NSString *translation = SGFlag(SGKeyLockScreenTranslation, NO) ? SGLockSampleLines[2].translation : nil;
    SGLyricsClipFont face = SGLyricsClipCurrentFont();
    UIImage *cover = SGLyricsSampleCover();
    SGLockScreenSample *screen = [[SGLockScreenSample alloc] initWithSize:size card:playerCard(cover, motion || breathe)];
    if (artwork == SGLockArtworkOff) {
        screen.squareCover = YES;
        screen.picture.image = cover;
        return screen;
    }
    if (scene) screen.wallpaper.backgroundColor = [UIColor colorWithWhite:layout == SGLyricsClipVinyl ? 14./255 : 0 alpha:1];
    if (motion) background = (SGLyricsBackgroundStyle){SGLyricsBackgroundCover, lyrics ? .54 : .12, 0, 0};
    // Show the peak of the breathing loop with the words fixed in place.
    if (breathe) screen.wallpaper.transform = CGAffineTransformMakeScale(1 + kBreath, 1 + kBreath);

    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("spotifyglass.lock.gallery", dispatch_queue_attr_make_with_qos_class(
            DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    });
    __weak SGLockScreenSample *destination = screen;
    dispatch_async(queue, ^{
        if (!destination) return;
        CGSize raster = SGLyricsClipSize(720);
        CGImageRef backdrop = NULL, picture = NULL;
        if (dimmed) backdrop = SGLyricsClipDimmedArtwork(cover.CGImage, raster);
        else if (!over && !scene) backdrop = SGLyricsBackgroundCreate(cover.CGImage, raster, background);
        if (lyrics) {
            NSString *previous = SGLockSampleLines[1].line;
            NSString *line = SGLockSampleLines[2].line;
            NSString *next = SGLockSampleLines[2].next;
            CGFloat scale = SGLyricsClipTextScale(textSize);
            if (motion) SGLyricsClipNewWords(previous, line, translation, next, raster, layout, face, scale, NO, NULL, &picture);
            else SGLyricsClipNewPicture(backdrop, cover.CGImage, previous, line, translation, next, raster, layout, face, scale, &picture);
        }
        UIImage *wallpaper = backdrop ? [UIImage imageWithCGImage:backdrop] : scene ? nil : cover;
        UIImage *frame = picture ? [UIImage imageWithCGImage:picture] : nil;
        CGImageRelease(backdrop);
        CGImageRelease(picture);
        dispatch_async(dispatch_get_main_queue(), ^{
            destination.wallpaper.image = wallpaper;
            destination.picture.image = frame;
        });
    });
    return screen;
}
