#import "Core/SGPowerMode.h"

#pragma mark - the DJ

// Spotifix's own piece of PlayerFooter.x, not Retrine's: the Mix DJ's glyph (Shared/MixDJ) on the ordinary player's row.
// It needs the row's ink (footerRest, PlayerFooter.x) and press (footerPress, PlayerFooterDisc.inc), so PlayerFooter.x
// imports it after PlayerFooterLyrics.inc; refreshFooterInk (PlayerFooterGlyphs.inc) calls markDJ. Spotify's own AI DJ
// player (DJPlayer.x) has a row of its own and does not show it.
static char kDJGlyphKey, kDJSignalKey;
static __weak SGRGlyphButton *sg_djGlyph;

static void markDJ(void) {
    SGRGlyphButton *glyph = sg_djGlyph;
    if (!glyph) return;
    BOOL on = SGMixDJOn();
    // The DJ's custom headset is measured by its actual height. The Encore row is smaller than the symbol row.
    UIImage *badge = SGMixDJBadge(on, SGEnabled(SGRKeyPlayerMusicIcons) ? 22 : 18);
    if (glyph.glyph.image != badge) {
        glyph.glyph.image = badge;
        glyph.largeContentImage = badge;
        [glyph setNeedsLayout];
    }
    // Off, in the row's ink over the backdrop (footerRest), as Lyrics and the queue are at rest.
    UIColor *ink = on ? SGRAccent() : footerRest(glyph);
    if (![glyph.glyph.tintColor isEqual:ink]) glyph.glyph.tintColor = ink;
    BOOL talking = on && SGMixDJSpeaking();
    glyph.accessibilityValue = !on ? SGL(@"common.off", @"Off") : talking ? SGL(@"settings.mixdj.on_air", @"On air") : SGL(@"common.on", @"On");
    // The dot distinguishes a live DJ from the output control even without colour. Only it pulses during
    // speech, keeping the headset at full contrast, including during a long press or a route change.
    UIView *signal = objc_getAssociatedObject(glyph, &kDJSignalKey);
    signal.hidden = !on;
    if (on && ![signal.backgroundColor isEqual:ink]) signal.backgroundColor = ink;
    CALayer *layer = signal.layer;
    BOOL pulse = talking && !SGRReduceMotion();
    if (pulse && ![layer animationForKey:@"onAir"]) {
        CABasicAnimation *breathe = [CABasicAnimation animationWithKeyPath:@"opacity"];
        breathe.additive = YES;
        breathe.fromValue = @0;
        breathe.toValue = @-0.4;
        breathe.duration = 0.65;
        breathe.autoreverses = YES;
        breathe.repeatCount = HUGE_VALF;
        breathe.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        // Kept over a trip to the background, which would otherwise end a repeating animation for good.
        breathe.removedOnCompletion = NO;
        breathe.preferredFrameRateRange = CAFrameRateRangeMake(10, 30, 30);
        [layer addAnimation:breathe forKey:@"onAir"];
    } else if (!pulse && [layer animationForKey:@"onAir"]) {
        [layer removeAnimationForKey:@"onAir"];
    }
}

// Held, the DJ's glyph offers what is changed most without the sheet: the switch, Mix it up, the vibe (the one playing
// checked) and the sheet itself. Built each time it opens, so it is never stale.
static UIMenu *djMenu(void) {
    BOOL on = SGMixDJOn();
    UIAction *power = [UIAction actionWithTitle:on ? SGL(@"settings.mixdj.turn_off", @"Turn DJ off") : SGL(@"settings.mixdj.turn_on", @"Turn DJ on") image:[UIImage systemImageNamed:on ? @"power.circle" : @"power.circle.fill"]
                                     identifier:nil handler:^(UIAction *action) { SGMixDJSetOn(!SGMixDJOn()); }];
    NSArray<NSDictionary *> *vibes = [SGMixDJKnownMixes() arrayByAddingObjectsFromArray:SGMixDJMadeVibes()];
    NSString *current = SGMixDJVibeURI();
    BOOL others = SGMixDJCanMixItUp();
    UIAction *mix = [UIAction actionWithTitle:SGL(@"settings.mixdj.shuffle", @"Mix it up") image:[UIImage systemImageNamed:@"shuffle"] identifier:nil
                                      handler:^(UIAction *action) { SGMixDJMixItUp(); }];
    if (!others) mix.attributes = UIMenuElementAttributesDisabled;
    NSMutableArray<UIMenuElement *> *choices = [NSMutableArray array];
    BOOL automatic = SGMixDJFollowsPlaylist();
    UIAction *playlist = [UIAction actionWithTitle:SGL(@"settings.mixdj.auto_vibe", @"Follow playlist") image:[UIImage systemImageNamed:@"music.note.list"] identifier:nil
                                           handler:^(UIAction *action) {
        SGMixDJFollowPlaylist();
        if (!SGMixDJOn()) SGMixDJSetOn(YES);
    }];
    playlist.state = automatic ? UIMenuElementStateOn : UIMenuElementStateOff;
    [choices addObject:playlist];
    UIAction *follow = [UIAction actionWithTitle:SGL(@"settings.mixdj.follow", @"Follow the song") image:[UIImage systemImageNamed:@"arrow.triangle.branch"] identifier:nil
                                         handler:^(UIAction *action) {
        SGMixDJSetVibe(nil, nil);
        if (!SGMixDJOn()) SGMixDJSetOn(YES);
    }];
    follow.state = automatic || current ? UIMenuElementStateOff : UIMenuElementStateOn;
    [choices addObject:follow];
    BOOL listed = !current;
    for (NSDictionary *vibe in vibes) {
        NSString *uri = vibe[@"uri"], *name = vibe[@"name"];
        if (![uri isKindOfClass:NSString.class] || !uri.length || ![name isKindOfClass:NSString.class]) continue;
        UIAction *choice = [UIAction actionWithTitle:name image:nil identifier:nil handler:^(UIAction *action) {
            SGMixDJSetVibe(uri, name);
            if (!SGMixDJOn()) SGMixDJSetOn(YES);
        }];
        if ([uri isEqualToString:current]) {
            if (!automatic) choice.state = UIMenuElementStateOn;
            listed = YES;
        }
        [choices addObject:choice];
    }
    // The playing playlist may be outside the mixes. Tapping it pins it.
    if (!listed) {
        NSString *name = SGMixDJVibeName() ?: @"Your vibe";
        UIAction *mine = [UIAction actionWithTitle:name image:nil identifier:nil handler:^(UIAction *action) {
            SGMixDJSetVibe(current, name);
            if (!SGMixDJOn()) SGMixDJSetOn(YES);
        }];
        if (!automatic) mine.state = UIMenuElementStateOn;
        [choices insertObject:mine atIndex:2];
    }
    UIMenu *vibeMenu = [UIMenu menuWithTitle:SGL(@"settings.mixdj.vibe", @"Vibe") image:nil identifier:nil options:UIMenuOptionsDisplayInline children:choices];
    UIAction *open = [UIAction actionWithTitle:SGL(@"settings.mixdj.open", @"Open DJ…") image:[UIImage systemImageNamed:@"slider.horizontal.3"] identifier:nil
                                       handler:^(UIAction *action) { SGMixDJShowSheet(); }];
    UIMenu *top = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[power, mix]];
    UIMenu *bottom = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[open]];
    NSString *title = [@"DJ " stringByAppendingString:SGMixDJPersonaName() ?: @""];
    if (!on) return [UIMenu menuWithTitle:title children:@[top, vibeMenu, bottom]];
    // Steering the next songs (MixDJ.h), while the DJ is on; dimmed with no song to steer from.
    NSString *artist = SGMixDJPlayingArtist();
    NSArray<NSArray *> *steers = @[@[SGL(@"settings.mixdj.energy", @"More energy"), @"bolt.fill", @(SGMixDJSteerMoreEnergy)], @[SGL(@"settings.mixdj.calmer", @"Calmer"), @"leaf.fill", @(SGMixDJSteerCalmer)],
                                   @[SGL(@"settings.mixdj.similar", @"More like this"), @"sparkles", @(SGMixDJSteerMoreLikeThis)],
                                   @[artist ? [NSString stringWithFormat:SGL(@"settings.mixdj.exclude_named", @"Not %@"), artist] : SGL(@"settings.mixdj.exclude", @"Not this artist"), @"hand.thumbsdown.fill", @(SGMixDJSteerNotThisArtist)]];
    BOOL canSteer = SGMixDJCanSteer();
    // The nudges in force (MixDJ.h): named in the header, and how long each lasts under its own item.
    NSArray<NSDictionary *> *inForce = SGMixDJSteeringList();
    NSMutableArray<UIMenuElement *> *nudges = [NSMutableArray array];
    for (NSArray *steer in steers) {
        SGMixDJSteer kind = (SGMixDJSteer)[steer[2] integerValue];
        UIAction *nudge = [UIAction actionWithTitle:steer[0] image:[UIImage systemImageNamed:steer[1]] identifier:nil
                                            handler:^(UIAction *action) { SGMixDJSteerTo(kind); }];
        if (!canSteer) nudge.attributes = UIMenuElementAttributesDisabled;
        for (NSDictionary *nudgeInForce in inForce) {
            NSString *lasts = nudgeInForce[@"lasts"];
            if (kind == SGMixDJSteerNotThisArtist || [nudgeInForce[@"kind"] integerValue] != kind || ![lasts isKindOfClass:NSString.class] || !lasts.length) continue;
            nudge.subtitle = [[lasts substringToIndex:1].uppercaseString stringByAppendingString:[lasts substringFromIndex:1]];
        }
        [nudges addObject:nudge];
    }
    // Not this artist can be taken back for a moment (SGMixDJUndoableBan).
    NSString *banned = SGMixDJUndoableBan();
    if (banned)
        [nudges addObject:[UIAction actionWithTitle:[NSString stringWithFormat:@"Undo “Not %@”", banned]
                                              image:[UIImage systemImageNamed:@"arrow.uturn.backward"] identifier:nil
                                            handler:^(UIAction *action) { SGMixDJUndoBan(); }]];
    // The menu's header holds a line: the nudges in force by name ("Steering: More energy + No Drake"), with no count that
    // could read as songs; how long each lasts is under its item and on the card.
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (NSDictionary *nudgeInForce in inForce) if ([nudgeInForce[@"name"] isKindOfClass:NSString.class]) [names addObject:nudgeInForce[@"name"]];
    NSString *steerTitle = names.count ? [@"Steering: " stringByAppendingString:[names componentsJoinedByString:@" + "]] : @"Steer";
    UIMenu *steerMenu = [UIMenu menuWithTitle:steerTitle
                                        image:nil identifier:nil options:UIMenuOptionsDisplayInline children:nudges];
    return [UIMenu menuWithTitle:title children:@[top, steerMenu, vibeMenu, bottom]];
}

// The DJ's glyph on the row, nil (and any one there taken off) while it is not to show.
static SGRGlyphButton *djGlyphIn(UIView *host, BOOL shown) {
    SGRGlyphButton *glyph = objc_getAssociatedObject(host, &kDJGlyphKey);
    if (!shown) {
        if (sg_djGlyph == glyph) sg_djGlyph = nil;
        UIView *signal = objc_getAssociatedObject(glyph, &kDJSignalKey);
        [signal.layer removeAnimationForKey:@"onAir"];
        [glyph removeFromSuperview];
        return nil;
    }
    if (!glyph) {
        glyph = [SGRGlyphButton buttonWithSymbol:nil pointSize:kLyricsGlyphSize title:SGL(@"menu.dj", @"DJ")];
        glyph.accessibilityIdentifier = @"spotifix.footer.dj";
        UIView *signal = [[UIView alloc] initWithFrame:CGRectMake((kFooterPlatter - 4) / 2, kFooterPlatter - 7, 4, 4)];
        signal.layer.cornerRadius = 2;
        signal.userInteractionEnabled = NO;
        signal.accessibilityElementsHidden = YES;
        signal.hidden = YES;
        [glyph addSubview:signal];
        objc_setAssociatedObject(glyph, &kDJSignalKey, signal, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        glyph.accessibilityHint = SGL(@"settings.mixdj.open_hint", @"Opens the DJ. Touch and hold for quick controls.");
        glyph.onTap = ^{ SGMixDJShowSheet(); };
        glyph.menuProvider = ^UIMenu *{ return djMenu(); };
        // Pressed, the Music app's dimming, as the row's other glyphs (footerPress).
        footerPress(glyph);
        objc_setAssociatedObject(host, &kDJGlyphKey, glyph, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            for (NSNotificationName name in @[SGMixDJChangedNotification, SGMixDJSpeakingNotification,
                                              UIAccessibilityReduceMotionStatusDidChangeNotification, SGOptimizedModeDidChange]) {
                [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                    dispatch_async(dispatch_get_main_queue(), ^{ markDJ(); });
                }];
            }
        });
    }
    if (glyph.superview != host) [host addSubview:glyph];
    sg_djGlyph = glyph;
    markDJ();
    return glyph;
}
