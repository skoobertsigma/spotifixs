#import "Redesigned/Kit/SGRModeFinish.h"
#import "Redesigned/Kit/SGRModeRail.h"
#import "Redesigned/Kit/SGRHeaderInfo.h"
#import "Shared/Fonts/Fonts.h"

// Count just the static key faces. UIKit owns the glyph's view and layer.
static BOOL previewKeysMatch(UIView *row, SGVisualMode mode) {
    if (row.subviews.count != 3) return NO;
    for (UIButton *key in row.subviews) {
        if (!key.currentImage || key.userInteractionEnabled || key.isAccessibilityElement) return NO;
        NSUInteger faces = 0;
        for (CALayer *layer in key.layer.sublayers) {
            if (layer.delegate || !layer.contents || layer.hidden) continue;
            if (!CGRectEqualToRect(layer.frame, key.bounds) || layer.animationKeys.count) return NO;
            ++faces;
        }
        if (faces != (mode ? 1 : 0)) return NO;
    }
    return YES;
}

static BOOL previewPlayReadable(UIView *playlist, UIButton *play, CGFloat required) {
    CAGradientLayer *plate = [playlist valueForKey:@"plate"];
    UIColor *title = [play titleColorForState:UIControlStateNormal];
    if (![plate isKindOfClass:CAGradientLayer.class] || plate.superlayer != play.layer ||
        plate.colors.count < 2 || ![title isEqual:play.tintColor]) return NO;
    CGFloat ink = SGLuminanceRGB(SGRModePlayRGB(title)) + .05;
    for (id stop in plate.colors) {
        UIColor *color = [UIColor colorWithCGColor:(__bridge CGColorRef)stop];
        CGFloat fill = SGLuminanceRGB(SGRModePlayRGB(color)) + .05;
        if (MAX(fill, ink) / MIN(fill, ink) < required) return NO;
    }
    return YES;
}

static void checkCinemaStrip(UIViewController *picker, NSDictionary<NSNumber *, UIButton *> *chips,
                             NSOperationQueue *photos, void (^check)(BOOL, NSString *)) {
    UIScrollView *strip = [picker valueForKey:@"strip"];
    for (NSNumber *reverse in @[@NO, @YES]) {
        BOOL rtl = reverse.boolValue;
        strip.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft
                                             : UISemanticContentAttributeForceLeftToRight;
        [picker.view setNeedsLayout];
        [picker.view layoutIfNeeded];
        NSUInteger nearby = 0, visible = 0, total = 0;
        for (NSOperation *request in photos.operations)
            if (!request.cancelled && request.queuePriority == NSOperationQueuePriorityNormal) ++nearby;
        CGRect previous = CGRectNull;
        BOOL spaced = YES, selected = NO;
        for (NSInteger i = 0; i < SGModeCount; ++i) {
            UIButton *chip = chips[@(i)];
            if (chip.hidden) continue;
            ++total;
            CGRect frame = [chip convertRect:chip.bounds toView:strip];
            if (!CGRectIsNull(previous))
                spaced &= rtl ? CGRectGetMaxX(frame) < CGRectGetMinX(previous) : CGRectGetMinX(frame) > CGRectGetMaxX(previous);
            previous = frame;
            if (CGRectIntersectsRect(frame, strip.bounds)) {
                ++visible;
                selected |= (chip.accessibilityTraits & UIAccessibilityTraitSelected) != 0;
            }
        }
        check(total == 20 && visible > 0 && visible < 8 && spaced && selected,
              [NSString stringWithFormat:@"Cinema strip RTL %d, %lu of %lu visible, spaced %d selected %d in %@",
               rtl, (unsigned long)visible, (unsigned long)total, spaced, selected, NSStringFromCGRect(strip.bounds)]);
        check(nearby < 12, [NSString stringWithFormat:@"Cinema strip RTL %d scheduled %lu thumbnails",
                           rtl, (unsigned long)nearby]);
    }
    strip.semanticContentAttribute = UISemanticContentAttributeUnspecified;
    [picker.view setNeedsLayout];
    [picker.view layoutIfNeeded];
}

// Exercise the real draft picker with the harness's no-track snapshot. Keep
// the photo queue suspended so switching frames also tests a pending decode.
static void checkModePreview(UIViewController *picker, UISegmentedControl *frame,
                             NSDictionary<NSNumber *, UIButton *> *chips, void (^check)(BOOL, NSString *)) {
    UIView *sample = frame.superview;
    if (!sample) { check(NO, @"missing preview"); return; }
    UIView *panel = [sample valueForKey:@"panel"];
    UIImageView *scene = [sample valueForKey:@"scene"], *art = [sample valueForKey:@"art"];
    UIImage *snapshot = art.image;
    UILabel *track = [sample valueForKey:@"track"], *artist = [sample valueForKey:@"artist"];
    UIButton *eye = [picker valueForKey:@"eye"];
    NSOperationQueue *photos = [picker valueForKey:@"images"];
    photos.suspended = YES;
    // Give the picker a trait environment without letting a window resize
    // its root controller to the screen during the split-width checks.
    __attribute__((objc_precise_lifetime)) UIWindow *host = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 390, 568)];
    picker.view.autoresizingMask = UIViewAutoresizingNone;
    picker.view.frame = CGRectMake(0, 0, 320, 568);
    [host addSubview:picker.view];
    void (^layout)(void) = ^{
        [picker.view layoutIfNeeded];
        [sample layoutIfNeeded];
    };
    void (^show)(NSInteger) = ^(NSInteger index) {
        frame.selectedSegmentIndex = index;
        [frame sendActionsForControlEvents:UIControlEventValueChanged];
        layout();
    };

    [chips[@(SGModeAeroDay)] sendActionsForControlEvents:UIControlEventTouchUpInside];
    NSOperation *inFlight = [picker valueForKey:@"requestedPhoto"];
    check(!frame.hidden && inFlight != nil && frame.numberOfSegments == 3, @"Home, Player and Playlist share a picker");
    show(1);
    check(inFlight == [picker valueForKey:@"requestedPhoto"] && !inFlight.cancelled,
          @"switching Classic frames shares the pending photo");
    UIView *keys = [sample valueForKey:@"transport"];
    UIButton *play = [sample valueForKey:@"play"];
    UIView *mini = [sample valueForKey:@"glyph"];
    check(panel.isAccessibilityElement && panel.accessibilityLabel.length && keys.accessibilityElementsHidden &&
          !keys.userInteractionEnabled && keys.subviews.count == 3, @"one accessible sample without playback actions");
    check(!keys.hidden && mini.hidden && CGRectGetHeight(panel.bounds) > 92, @"full player replaces the mini");
    [eye sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(panel.hidden && scene.alpha == 1 && !frame.hidden, @"photo only hides the entire player");
    [eye sendActionsForControlEvents:UIControlEventTouchUpInside];
    show(2);
    UIView *playlist = [sample valueForKey:@"playlist"];
    UIView *actions = [playlist valueForKey:@"actions"], *row = [playlist valueForKey:@"row"];
    UILabel *heading = [playlist valueForKey:@"heading"], *song = [playlist valueForKey:@"song"];
    UIImageView *cover = [playlist valueForKey:@"cover"], *thumb = [playlist valueForKey:@"thumb"];
    UIButton *shuffle = [playlist valueForKey:@"shuffle"], *more = [playlist valueForKey:@"more"];
    UIButton *playKey = [playlist valueForKey:@"play"];
    CALayer *line = [playlist valueForKey:@"line"];
    check(playlist && !playlist.hidden && keys.hidden && mini.hidden && art.hidden && !playlist.userInteractionEnabled &&
          playlist.accessibilityElementsHidden && panel.isAccessibilityElement && panel.accessibilityLabel.length,
          @"playlist replaces the player with one accessible image");
    check(inFlight == [picker valueForKey:@"requestedPhoto"] && !inFlight.cancelled && cover.image == snapshot &&
          thumb.image == snapshot, @"playlist uses the same in-flight wallpaper and opening track");
    for (UIButton *key in actions.subviews) {
        check(key.currentImage && !key.userInteractionEnabled && !key.isAccessibilityElement && !key.allTargets.count,
              @"preview buttons cannot start playback or edit a playlist");
    }
    [eye sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(panel.hidden && scene.alpha == 1, @"photo only also hides playlist marks");
    [eye sendActionsForControlEvents:UIControlEventTouchUpInside];
    show(0);
    check(playlist.hidden && !art.hidden && keys.hidden && !mini.hidden && CGRectGetWidth(art.bounds) == 52 && CGRectGetHeight(panel.bounds) == 92,
          @"Home restores the mini and original sleeve");

    sample.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    if (@available(iOS 17.0, *))
        sample.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryAccessibilityExtraExtraExtraLarge;
    show(1);
    UISegmentedControl *collection = [picker valueForKey:@"collection"];
    for (SGVisualMode mode = SGModeAeroDay; mode < SGModeCount; ++mode) {
        if (mode == SGModeAfterHours) {
            collection.selectedSegmentIndex = 1;
            [collection sendActionsForControlEvents:UIControlEventValueChanged];
            show(1);
            checkCinemaStrip(picker, chips, photos, check);
        }
        [chips[@(mode)] sendActionsForControlEvents:UIControlEventTouchUpInside];
        layout();
        CALayer *rail = [sample valueForKey:@"rail"], *fill = rail.sublayers.firstObject;
        check(frame.selectedSegmentIndex == 1 && !keys.hidden && !panel.hidden && art.image == snapshot,
              @"comparison keeps the player and opening artwork");
        check(CGRectContainsRect(panel.bounds, keys.frame) && CGRectContainsRect(panel.bounds, art.frame) &&
              CGRectContainsRect(panel.bounds, track.frame) && CGRectContainsRect(panel.bounds, artist.frame) &&
              !CGRectIntersectsRect(art.frame, track.frame) && !CGRectIntersectsRect(art.frame, artist.frame) &&
              CGRectGetMaxY(artist.frame) < CGRectGetMinY(rail.frame) && CGRectGetMaxY(rail.frame) < CGRectGetMinY(keys.frame),
              @"small RTL player fits artwork, large type, rail and keys");
        UIColor *playerInk = mode == SGModeBubbles ? SGColorRGB(0xF3FEFF) : SGRModeRailInk(mode);
        check(rail.mask && rail.bounds.size.height == SGRModeRailHeight(mode) &&
              CGColorEqualToColor(fill.backgroundColor, playerInk.CGColor) &&
              fabs(CGRectGetMaxX(fill.frame) - rail.bounds.size.width) < .01 && fill.frame.origin.x > 0,
              @"selected player rail fills from the right");
        check(previewKeysMatch(keys, mode) && [keys.layer.sublayers.firstObject isKindOfClass:CAShapeLayer.class] &&
              [play.tintColor isEqual:SGRModePlayInk(mode)], @"transport uses the draft surface and ink");
        if (SGInt(SGKeyAppFont, -1) == -1) {
            UIFont *expected = SGRModeLabelFontFor(mode, [UIFont systemFontOfSize:20 weight:UIFontWeightSemibold], UIFontWeightSemibold);
            check([track.font.familyName isEqual:expected.familyName], @"draft mode sets the player typeface");
        }
        if (mode == SGModeBubbles) {
            UIColor *trackColor = [UIColor colorWithWhite:1 alpha:.28];
            show(0);
            CALayer *miniRail = [sample valueForKey:@"rail"];
            check(!mini.hidden && keys.hidden && CGColorEqualToColor(rail.backgroundColor, trackColor.CGColor) &&
                  CGColorEqualToColor(miniRail.backgroundColor, trackColor.CGColor) &&
                  CGColorEqualToColor(miniRail.sublayers.firstObject.backgroundColor, SGColorRGB(0x8DEEDC).CGColor),
                  @"Bubbles restores mint on Home and keeps the unplayed track on both surfaces");
            show(1);
        }
        if (mode == SGModeLunaXP) {
            UISlider *strength = [picker valueForKey:@"strength"];
            strength.value = 0;
            [strength sendActionsForControlEvents:UIControlEventValueChanged];
            check(scene.alpha == 0 && !keys.hidden, @"zero strength keeps the player");
        }
        NSOperation *poster = [picker valueForKey:@"requestedPoster"];
        show(2);
        NSOperation *wallpaper = [picker valueForKey:@"requestedPhoto"];
        [playlist layoutIfNeeded];
        check(cover.image == snapshot && thumb.image == snapshot && keys.hidden && !playlist.hidden &&
              CGRectEqualToRect(playlist.frame, panel.bounds), @"playlist keeps the comparison artwork");
        check(previewPlayReadable(playlist, playKey, 4.5), @"playlist Play stays readable across every gradient stop");
        if (@available(iOS 17.0, *)) {
            // Trait propagation and layout are separate UIKit passes. Let the
            // sample invalidate itself as it would for a live settings change.
            [playlist updateTraitsIfNeeded];
            [playlist layoutIfNeeded];
            NSArray *original = [[playlist valueForKey:@"plate"] colors];
            UIAccessibilityContrast baseline = playlist.traitCollection.accessibilityContrast;
            playlist.traitOverrides.accessibilityContrast = UIAccessibilityContrastHigh;
            [playlist updateTraitsIfNeeded];
            [playlist layoutIfNeeded];
            NSArray *increased = [[playlist valueForKey:@"plate"] colors];
            check(playlist.traitCollection.accessibilityContrast == UIAccessibilityContrastHigh &&
                  previewPlayReadable(playlist, playKey, 7),
                  [NSString stringWithFormat:@"higher contrast applies to the current playlist, mode %ld, trait %ld",
                   (long)mode, (long)playlist.traitCollection.accessibilityContrast]);
            [playlist.traitOverrides removeTrait:UITraitAccessibilityContrast.class];
            [playlist updateTraitsIfNeeded];
            [playlist layoutIfNeeded];
            check(playlist.traitCollection.accessibilityContrast == baseline &&
                  [original isEqual:[[playlist valueForKey:@"plate"] colors]], @"contrast restores the original Play colors");
            if (mode == SGModeTokyoStereo) {
                show(1);
                sample.traitOverrides.accessibilityContrast = UIAccessibilityContrastHigh;
                [sample updateTraitsIfNeeded];
                show(2);
                [playlist layoutIfNeeded];
                check(!playlist.hidden && previewPlayReadable(playlist, playKey, 7) &&
                      [increased isEqual:[[playlist valueForKey:@"plate"] colors]],
                      @"playlist revealed after a contrast change matches its visible high-contrast colors");
                [sample.traitOverrides removeTrait:UITraitAccessibilityContrast.class];
                [sample updateTraitsIfNeeded];
                [playlist layoutIfNeeded];
                check([original isEqual:[[playlist valueForKey:@"plate"] colors]],
                      @"restoring inherited contrast leaves no high-contrast colors behind");
            }
        }
        check(CGRectContainsRect(playlist.bounds, actions.frame) && CGRectContainsRect(playlist.bounds, row.frame) &&
              CGRectContainsRect(playlist.bounds, heading.frame) && CGRectContainsRect(row.bounds, song.frame) &&
              (cover.hidden || (CGRectContainsRect(playlist.bounds, cover.frame) && CGRectGetMaxY(cover.frame) < CGRectGetMinY(heading.frame))) &&
              CGRectGetMaxY(heading.frame) < CGRectGetMinY(actions.frame) && CGRectGetMaxY(actions.frame) < CGRectGetMinY(row.frame) &&
              !CGRectIntersectsRect(thumb.frame, song.frame), @"compact playlist keeps large text clear of controls and art");
        check(heading.textAlignment == (SGRModePlaylistLeading(mode) ? NSTextAlignmentRight : NSTextAlignmentCenter),
              [NSString stringWithFormat:@"mode %ld playlist heading alignment %ld", (long)mode, (long)heading.textAlignment]);
        check(SGRModePlaylistLeading(mode) ? CGRectGetMinX(shuffle.frame) > CGRectGetMaxX(more.frame)
                                          : CGRectGetMinX(more.frame) > CGRectGetMaxX(shuffle.frame),
              [NSString stringWithFormat:@"mode %ld right-to-left action order %@", (long)mode, NSStringFromCGRect(shuffle.frame)]);
        check(CGRectGetMinX(thumb.frame) > CGRectGetMaxX(song.frame),
              [NSString stringWithFormat:@"mode %ld RTL thumb %@ and song %@", (long)mode,
               NSStringFromCGRect(thumb.frame), NSStringFromCGRect(song.frame)]);
        check([row.layer.sublayers.firstObject isKindOfClass:CAShapeLayer.class] && line.sublayers.count == 1 &&
              line.sublayers.firstObject.transform.m11 < 0 &&
              [actions.layer.sublayers.firstObject isKindOfClass:CAShapeLayer.class] == !SGFlag(SGRKeyFlatHeaderButtons, NO),
              @"playlist has one playing row, one rail mark and the configured action strip");
        if (mode == SGModeLunaXP) check(scene.alpha == 0, @"playlist keeps the draft photo strength");
        if (mode == SGModeDigitalRain) {
            sample.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;
            [sample setNeedsLayout];
            layout();
            [playlist layoutIfNeeded];
            check(heading.textAlignment == NSTextAlignmentLeft && CGRectGetMaxX(thumb.frame) < CGRectGetMinX(song.frame) &&
                  CGRectGetMaxX(shuffle.frame) < CGRectGetMinX(more.frame) && line.sublayers.firstObject.transform.m11 > 0,
                  @"a visible playlist can return to left-to-right without reselecting a mode");
            sample.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
            [sample setNeedsLayout];
            NSArray<NSString *> *titles = @[SGL(@"settings.home.title", @"Home"), SGL(@"settings.player.title", @"Player"),
                                            SGL(@"settings.pixie.category.playlist", @"Playlist")];
            UISegmentedControl *named = [[UISegmentedControl alloc] initWithItems:titles];
            named.apportionsSegmentWidthsByContent = YES;
            CGFloat titleWidth = named.intrinsicContentSize.width;
            // Exercise both directions across the breakpoint, then return to a small phone.
            for (NSNumber *width in @[@224, @390, @224, @320]) {
                picker.view.frame = CGRectMake(0, 0, width.doubleValue, 568);
                [host layoutIfNeeded];
                layout();
                [playlist layoutIfNeeded];
                check(CGSizeEqualToSize(picker.view.bounds.size, CGSizeMake(width.doubleValue, 568)) &&
                      CGRectGetWidth(sample.bounds) == width.doubleValue - 32 && CGRectEqualToRect(playlist.frame, panel.bounds),
                      [NSString stringWithFormat:@"requested %@ pt, picker %@, sample %@, playlist %@", width,
                       NSStringFromCGRect(picker.view.bounds), NSStringFromCGRect(sample.bounds), NSStringFromCGRect(playlist.bounds)]);
                if (width.integerValue == 390) {
                    check(playKey.currentTitle.length && playKey.currentImage, @"wider playlist restores the play label");
                } else {
                    check(!playKey.currentTitle.length && playKey.currentImage &&
                          CGRectGetWidth(playKey.bounds) == CGRectGetHeight(playKey.bounds),
                          [NSString stringWithFormat:@"narrow Play key %@, title %@, image %d, playlist %@",
                           NSStringFromCGRect(playKey.frame), playKey.currentTitle, playKey.currentImage != nil,
                           NSStringFromCGRect(playlist.bounds)]);
                }
                BOOL needsIcons = width.integerValue == 224 || titleWidth > CGRectGetWidth(sample.bounds) - 72;
                for (NSUInteger i = 0; i < titles.count; ++i) {
                    UIImage *image = [frame imageForSegmentAtIndex:i];
                    NSString *title = [frame titleForSegmentAtIndex:i];
                    BOOL icon = image.accessibilityLabel.length && [image.accessibilityLabel isEqual:titles[i]];
                    BOOL text = !image && [title isEqual:titles[i]];
                    check(needsIcons ? icon : text,
                          [NSString stringWithFormat:@"%@ pt toolbar segment %lu, expected %@ %@, title %@, image %d, label %@",
                           width, (unsigned long)i, needsIcons ? @"icon" : @"title", titles[i], title, image != nil,
                           image.accessibilityLabel]);
                }
                check(frame.selectedSegmentIndex == 2 && !playlist.hidden && panel.alpha == 1 &&
                      heading.textAlignment == NSTextAlignmentRight && CGRectGetMinX(shuffle.frame) > CGRectGetMaxX(more.frame) &&
                      CGRectContainsRect(playlist.bounds, heading.frame) && CGRectContainsRect(playlist.bounds, actions.frame) &&
                      CGRectContainsRect(playlist.bounds, row.frame) && !CGRectIntersectsRect(frame.frame, eye.frame) &&
                      CGRectGetMaxY(heading.frame) < CGRectGetMinY(actions.frame) && CGRectGetMaxY(actions.frame) < CGRectGetMinY(row.frame),
                      @"resizing a playlist keeps all controls visible and preserves the selected view");
            }
        }
        show(1);
        if (SGModeCinema(mode)) {
            check(poster && !poster.cancelled && poster == [picker valueForKey:@"requestedPoster"] &&
                  wallpaper && !wallpaper.cancelled && wallpaper == [picker valueForKey:@"requestedPhoto"],
                  @"Cinema comparison reuses both outstanding requests");
        }
    }
    collection.selectedSegmentIndex = 0;
    [collection sendActionsForControlEvents:UIControlEventValueChanged];
    show(1);
    [chips[@(SGModeNormal)] sendActionsForControlEvents:UIControlEventTouchUpInside];
    layout();
    CALayer *plain = [sample valueForKey:@"rail"];
    check(!plain.mask && previewKeysMatch(keys, SGModeNormal) && ![keys.layer.sublayers.firstObject isKindOfClass:CAShapeLayer.class] &&
          !keys.hidden && play.currentImage && !scene.image && eye.hidden, @"Normal keeps plain transport glyphs");
    show(2);
    [playlist layoutIfNeeded];
    CALayer *plainPlay = [playlist valueForKey:@"plate"];
    check(plainPlay.superlayer == playKey.layer && CGColorEqualToColor(plainPlay.backgroundColor, UIColor.whiteColor.CGColor) &&
          [playKey.tintColor isEqual:UIColor.blackColor], @"Normal restores the plain playlist Play button");
    check(![actions.layer.sublayers.firstObject isKindOfClass:CAShapeLayer.class] &&
          ![row.layer.sublayers.firstObject isKindOfClass:CAShapeLayer.class] && !line.sublayers.count &&
          heading.textAlignment == NSTextAlignmentCenter, @"Normal clears all themed playlist decoration");
    [picker.view removeFromSuperview];
    photos.suspended = NO;
}

static void findViews(UIView *root, Class kind, NSMutableArray *found) {
    if ([root isKindOfClass:kind]) [found addObject:root];
    for (UIView *sub in root.subviews) findViews(sub, kind, found);
}

// Simulate choosing two different strengths and backing out of the page.
// A swipe or a thumbnail tap is only a preview, including after a restart was deferred.
static void checkModeDraft(UIViewController *(^makePicker)(void), void (^check)(BOOL, NSString *)) {
    if (!makePicker) { check(NO, @"missing mode picker"); return; }
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id oldChoice = [defaults objectForKey:SGKeyVisualMode];
    id oldStrengths = [defaults objectForKey:SGKeyModeStrengths];
    UIViewController *picker = makePicker();
    NSMutableArray *controls = [NSMutableArray array];
    findViews(picker.view, UIControl.class, controls);
    NSMutableDictionary *chips = [NSMutableDictionary dictionary];
    UISlider *strength = nil;
    UISegmentedControl *collection = nil, *frame = nil;
    for (UIControl *control in controls) {
        if ([control.accessibilityIdentifier isEqual:@"spotifix.collection"]) collection = (id)control;
        if ([control.accessibilityIdentifier isEqual:@"spotifix.cinema.frame"]) frame = (id)control;
        if ([control.accessibilityIdentifier isEqual:@"spotifix.mode.strength"]) strength = (UISlider *)control;
        else if ([control.accessibilityIdentifier hasPrefix:@"spotifix.mode."]) chips[@(control.tag)] = control;
    }
    check(chips.count == SGModeCount && strength && picker.navigationItem.rightBarButtonItem, @"all modes, slider and Save");
    [chips[@(SGModeNightCity)] sendActionsForControlEvents:UIControlEventTouchUpInside];
    strength.value = 36;
    [strength sendActionsForControlEvents:UIControlEventValueChanged];
    [chips[@(SGModeLunaXP)] sendActionsForControlEvents:UIControlEventTouchUpInside];
    strength.value = 0;
    [strength sendActionsForControlEvents:UIControlEventValueChanged];
    [chips[@(SGModeNightCity)] sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(strength.value == 36, @"each mode keeps its draft strength");
    check(collection && frame, @"Cinema collection and player preview");
    collection.selectedSegmentIndex = 1;
    [collection sendActionsForControlEvents:UIControlEventValueChanged];
    NSInteger count = 0;
    for (UIButton *chip in chips.allValues) {
        if (chip.hidden) continue;
        check(SGModeCinema(chip.tag) != NULL, @"only films in Cinema");
        ++count;
    }
    check(count == 20, @"all twenty Cinema scenes are available");
    [chips[@(SGModeArrakis)] sendActionsForControlEvents:UIControlEventTouchUpInside];
    frame.selectedSegmentIndex = 1;
    [frame sendActionsForControlEvents:UIControlEventValueChanged];
    strength.value = 51;
    [strength sendActionsForControlEvents:UIControlEventValueChanged];
    collection.selectedSegmentIndex = 0;
    [collection sendActionsForControlEvents:UIControlEventValueChanged];
    check(strength.value == 36 && frame.selectedSegmentIndex == 0, @"return to the original draft");
    collection.selectedSegmentIndex = 1;
    [collection sendActionsForControlEvents:UIControlEventValueChanged];
    check(strength.value == 51, @"the film draft survived the collection switch");
    collection.selectedSegmentIndex = 0;
    [collection sendActionsForControlEvents:UIControlEventValueChanged];
    [chips[@(SGModeNormal)] sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(strength.superview.hidden, @"Normal has no mode wallpaper");
    checkModePreview(picker, frame, chips, check);
    picker = nil;
    check([([defaults objectForKey:SGKeyVisualMode] ?: NSNull.null) isEqual:oldChoice ?: NSNull.null] &&
          [([defaults objectForKey:SGKeyModeStrengths] ?: NSNull.null) isEqual:oldStrengths ?: NSNull.null],
          @"backing out of a preview does not write preferences");
}
