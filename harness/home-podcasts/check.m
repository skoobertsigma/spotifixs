// Podcasts and audiobooks on Home. HomeHeader.x's Logos output is included, so the filter menu and the way back from a hidden
// filter are driven over Spotify's chips as recorded on a device (Home_PillUIKit pills with the identifiers
// home-feed-default, home-feed-music-chip, home-feed-podcasts-chip). Also the pill's Friday ring, by the weekday.
#import <UIKit/UIKit.h>
#import "harness-fail.h"
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRMotionBudget.h"
#import "Home.h"

#import "../reduce-motion-fixture.h"
// Drive the application state read alongside the lifecycle notifications we send.
static UIApplicationState fixtureState = UIApplicationStateActive;
@interface UIApplication (FridayCheck)
- (UIApplicationState)fridayFixtureState;
@end
@implementation UIApplication (FridayCheck)
- (UIApplicationState)fridayFixtureState { return fixtureState; }
@end
#define applicationState fridayFixtureState
static BOOL lowPower;
static NSProcessInfoThermalState heat;
#define SGRMotionHeldForPowerOrHeat() SGRMotionHeldFor(lowPower, heat)
#include "HomeHeader.gen.m"
#undef SGRMotionHeldForPowerOrHeat
#undef applicationState

#pragma mark - helpers

static NSUInteger sg_checks;
#define CHECK(condition) do { sg_checks++; HARNESS_CHECK(condition); } while (0)

static NSUserDefaults *defaults(void) { return NSUserDefaults.standardUserDefaults; }

static void until(NSString *what, BOOL (^ready)(void)) {
    double deadline = NSProcessInfo.processInfo.systemUptime + 45;
    while (!ready()) {
        if (NSProcessInfo.processInfo.systemUptime >= deadline) HARNESS_FAIL(@"waiting for %@", what);
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    }
}

static void drainChips(void) {
    __block BOOL done = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ done = YES; });
    until(@"previous chip actions delivered", ^BOOL { return done; });
}

static void setHidePodcasts(BOOL hidden) {
    [defaults() setBool:hidden forKey:SGRKeyHomeHidePodcasts];
    SGPrefsChanged();
    drainChips();
}

#pragma mark - Home

static UIControl *makeChip(NSString *identifier, NSString *label, NSUInteger *fired) {
    UIControl *chip = [UIControl new];
    chip.accessibilityIdentifier = identifier;
    chip.accessibilityLabel = label;
    if (fired) [chip addAction:[UIAction actionWithHandler:^(UIAction *action) { (*fired)++; }] forControlEvents:UIControlEventPrimaryActionTriggered];
    return chip;
}

static NSArray<NSString *> *menuTitles(void) {
    NSMutableArray<NSString *> *titles = [NSMutableArray array];
    UIMenu *filters = (UIMenu *)menuElements().firstObject;
    for (UIAction *action in filters.children) [titles addObject:action.title];
    return titles;
}

// The page holds its stack weakly (sg_stack).
static UIStackView *sg_heldStack;
static NSUInteger sg_defaultFired, sg_musicFired, sg_podcastsFired, sg_audiobooksFired;

// Spotify's chips in their order: All, Music, Podcasts, and an Audiobooks one where the region has it.
static UIStackView *chipStack(void) {
    sg_defaultFired = sg_musicFired = sg_podcastsFired = sg_audiobooksFired = 0;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[
        makeChip(@"home-feed-default", @"전체", &sg_defaultFired),
        makeChip(@"home-feed-music-chip", @"음악", &sg_musicFired),
        makeChip(@"home-feed-podcasts-chip", @"팟캐스트", &sg_podcastsFired),
        makeChip(@"home-feed-audiobooks-chip", @"오디오북", &sg_audiobooksFired),
    ]];
    stack.distribution = UIStackViewDistributionFillEqually;
    stack.frame = CGRectMake(0, 0, 400, 34);
    [stack layoutIfNeeded];
    sg_stack = sg_heldStack = stack;
    return stack;
}

static void checkSelector(SGRFocusFilters *strip, UIView *indicator, UIControl *confirmed, SGRFocusFilter *target) {
    CHECK(strip.active == confirmed && strip.indicator == indicator);
    CHECK(indicator && indicator.superview == strip.labels && !indicator.hidden);
    CHECK(!indicator.userInteractionEnabled && !indicator.isAccessibilityElement);
    CHECK(target && !target.hidden && CGRectContainsRect(target.frame, indicator.frame));
    CHECK(fabs(CGRectGetMinX(indicator.frame) - CGRectGetMinX(target.frame)) < 0.5);
    CHECK(fabs(CGRectGetMaxX(indicator.frame) - CGRectGetMaxX(target.frame)) < 0.5);
    CHECK(fabs(CGRectGetMidY(indicator.frame) - CGRectGetMidY(target.frame)) < 0.5);
    CHECK(fabs(CGRectGetHeight(indicator.frame) - 34) <= 2);
}

static void checkFocusIndicator(SGRFocusFilters *strip, UIView *indicator, UIControl *source) {
    NSArray *views = strip.labels.subviews;
    NSUInteger depth = [views indexOfObjectIdenticalTo:indicator];
    SGRFocusFilter *target = nil;
    for (SGRFocusFilter *button in strip.choices) {
        CHECK(button.superview == strip.labels && [views indexOfObjectIdenticalTo:button] > depth);
        BOOL selected = button.source == source;
        CHECK(button.selected == selected);
        CHECK(((button.accessibilityTraits & UIAccessibilityTraitSelected) != 0) == selected);
        if (selected) {
            CHECK(!target);
            target = button;
        }
    }
    checkSelector(strip, indicator, source, target);
}

static void checkFocusFilterChanges(void) {
    BOOL previousFocus = sgr_focusAtLaunch;
    sgr_focusAtLaunch = YES;
    UIStackView *stack = chipStack();
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 460, 48)];
    header.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;
    stack.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;
    [header addSubview:stack];
    sg_header = header;
    UILabel *title = [UILabel new];
    UIControl *all = (UIControl *)stack.arrangedSubviews[0];
    UIControl *music = (UIControl *)stack.arrangedSubviews[1];
    UIControl *podcasts = (UIControl *)stack.arrangedSubviews[2];
    [stack.arrangedSubviews.lastObject removeFromSuperview];
    all.accessibilityLabel = @"All";
    music.accessibilityLabel = @"Music";
    podcasts.accessibilityLabel = @"Podcasts";
    all.selected = YES;
    setHidePodcasts(NO);
    [stack layoutIfNeeded];
    CHECK(placeFilters(header, stack, title, 24, 400));
    SGRFocusFilters *strip = objc_getAssociatedObject(header, &kFocusFiltersKey);
    CHECK(strip.choices.count == 3);
    UIView *indicator = strip.indicator;
    checkFocusIndicator(strip, indicator, all);
    SGRFocusFilter *home = strip.choices[0], *songs = strip.choices[1], *shows = strip.choices[2];
    CHECK(home.source == all && songs.source == music && shows.source == podcasts);

    // Two quick taps, followed by the first and then the second Spotify confirmation.
    // Repeated layout must not move the buttons or undo the most recent tap.
    CGRect row = strip.frame, left = home.frame, center = songs.frame, right = shows.frame;
    [songs sendActionsForControlEvents:UIControlEventTouchUpInside];
    checkSelector(strip, indicator, all, songs);
    CHECK(CGRectEqualToRect(home.frame, left) && CGRectEqualToRect(songs.frame, center) && CGRectEqualToRect(shows.frame, right));
    [shows sendActionsForControlEvents:UIControlEventTouchUpInside];
    checkSelector(strip, indicator, all, shows);
    CHECK(CGRectEqualToRect(home.frame, left) && CGRectEqualToRect(songs.frame, center) && CGRectEqualToRect(shows.frame, right));
    CHECK(sg_musicFired == 1 && sg_podcastsFired == 1 && !sg_defaultFired);
    CHECK(placeFilters(header, stack, title, 24, 400));
    checkSelector(strip, indicator, all, shows);
    all.selected = NO;
    music.selected = YES;
    CHECK(placeFilters(header, stack, title, 24, 400));
    checkSelector(strip, indicator, music, shows);
    music.selected = NO;
    podcasts.selected = YES;
    CHECK(placeFilters(header, stack, title, 24, 400));
    checkFocusIndicator(strip, indicator, podcasts);
    CHECK(CGRectEqualToRect(strip.frame, row) && CGRectEqualToRect(home.frame, left));
    CHECK(CGRectEqualToRect(songs.frame, center) && CGRectEqualToRect(shows.frame, right));
    [home sendActionsForControlEvents:UIControlEventTouchUpInside];
    CHECK(sg_defaultFired == 1);
    checkSelector(strip, indicator, podcasts, home);
    [strip cancelPreview];
    checkFocusIndicator(strip, indicator, podcasts);

    // Native animation can put Following before All, leave both parent feeds'
    // identically named children attached and briefly duplicate an unrelated ID.
    static NSUInteger musicFollowFired, podcastsFollowFired, replacementFired;
    musicFollowFired = podcastsFollowFired = replacementFired = 0;
    UIControl *musicFollow = makeChip(@"home-feed-music-following-chip", @"Following", &musicFollowFired);
    UIControl *podcastsFollow = makeChip(@"home-feed-podcasts-following-chip", @"Following", &podcastsFollowFired);
    UIControl *wrapped = makeChip(@"home-feed-wrapped-chip", @"Wrapped", NULL);
    [podcasts removeFromSuperview];
    [stack insertArrangedSubview:podcasts atIndex:0];
    [stack insertArrangedSubview:podcastsFollow atIndex:0];
    [stack insertArrangedSubview:wrapped atIndex:0];
    [stack insertArrangedSubview:musicFollow atIndex:0];
    [stack addArrangedSubview:makeChip(wrapped.accessibilityIdentifier, wrapped.accessibilityLabel, NULL)];
    podcasts.selected = NO;
    music.selected = YES;
    [stack layoutIfNeeded];
    CHECK(placeFilters(header, stack, title, 24, 400));
    CHECK(strip.choices.count == 5 && strip.choices[0] == home && strip.choices[1] == songs && strip.choices[2] == shows);
    SGRFocusFilter *follow = strip.choices[3], *extra = strip.choices[4];
    CHECK(follow.source == musicFollow && [extra.currentTitle isEqual:@"Wrapped"]);
    CHECK(CGRectGetMinX(home.frame) < CGRectGetMinX(songs.frame) && CGRectGetMinX(songs.frame) < CGRectGetMinX(shows.frame));
    CHECK(CGRectGetMinX(shows.frame) < CGRectGetMinX(follow.frame) && CGRectGetMinX(follow.frame) < CGRectGetMinX(extra.frame));
    checkFocusIndicator(strip, indicator, music);

    // The label alone cannot protect a tap when a chip is recycled for the other feed.
    musicFollow.accessibilityIdentifier = podcastsFollow.accessibilityIdentifier;
    [follow sendActionsForControlEvents:UIControlEventTouchUpInside];
    CHECK(!musicFollowFired && !podcastsFollowFired);
    checkFocusIndicator(strip, indicator, music);
    musicFollow.accessibilityIdentifier = @"home-feed-music-following-chip";
    [follow sendActionsForControlEvents:UIControlEventTouchUpInside];
    CHECK(musicFollowFired == 1 && !podcastsFollowFired);
    checkSelector(strip, indicator, music, follow);
    musicFollow.selected = YES;
    CHECK(placeFilters(header, stack, title, 24, 400));
    checkFocusIndicator(strip, indicator, musicFollow);
    header.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    CHECK(placeFilters(header, stack, title, 24, 400));
    CHECK(CGRectGetMinX(home.frame) > CGRectGetMinX(songs.frame) && CGRectGetMinX(songs.frame) > CGRectGetMinX(shows.frame));
    CHECK(CGRectGetMinX(shows.frame) > CGRectGetMinX(follow.frame) && CGRectGetMinX(follow.frame) > CGRectGetMinX(extra.frame));
    checkFocusIndicator(strip, indicator, musicFollow);
    header.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;

    // The overflow menu must use the same canonical order and contextual action.
    musicFollow.selected = NO;
    CHECK(placeFilters(header, stack, title, 24, 210));
    CHECK([menuTitles() isEqualToArray:(@[@"Following", @"Wrapped"])]);
    UIControl *stale = [UIControl new];
    UIMenu *overflow = (UIMenu *)menuElements().firstObject;
    [stale addAction:(UIAction *)overflow.children.firstObject forControlEvents:UIControlEventPrimaryActionTriggered];
    musicFollow.accessibilityIdentifier = podcastsFollow.accessibilityIdentifier;
    [stale sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    CHECK(musicFollowFired == 1 && !podcastsFollowFired);
    musicFollow.accessibilityIdentifier = @"home-feed-music-following-chip";
    music.selected = NO;
    podcasts.selected = YES;
    CHECK(placeFilters(header, stack, title, 24, 210));
    CHECK(strip.choices.count == 5 && strip.choices[3].source == podcastsFollow && strip.choices[4] == extra);
    CHECK(strip.choices[0] == home && strip.choices[1] == songs && strip.choices[2] == shows);
    CHECK([menuTitles() isEqualToArray:(@[@"Following", @"Wrapped"])]);
    [stale sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    CHECK(musicFollowFired == 1 && !podcastsFollowFired);
    UIControl *current = [UIControl new];
    overflow = (UIMenu *)menuElements().firstObject;
    [current addAction:(UIAction *)overflow.children.firstObject forControlEvents:UIControlEventPrimaryActionTriggered];
    [current sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    CHECK(podcastsFollowFired == 1 && musicFollowFired == 1);
    podcastsFollow.selected = YES;
    CHECK(placeFilters(header, stack, title, 24, 400));
    checkFocusIndicator(strip, indicator, podcastsFollow);

    // Both child controls linger when All is selected. Neither belongs in either UI.
    SGRFocusFilter *retired = strip.choices[3];
    podcasts.selected = NO;
    all.selected = YES;
    CHECK(placeFilters(header, stack, title, 24, 400));
    CHECK(strip.choices.count == 4 && strip.choices[0] == home && strip.choices[1] == songs &&
          strip.choices[2] == shows && strip.choices[3] == extra);
    checkFocusIndicator(strip, indicator, all);
    CHECK(!retired.superview);
    [retired sendActionsForControlEvents:UIControlEventTouchUpInside];
    CHECK(podcastsFollowFired == 1);
    CHECK(!placeFilters(header, stack, title, 24, 84));
    CHECK([menuTitles() isEqualToArray:(@[@"All", @"Music", @"Podcasts", @"Wrapped"])]);
    podcastsFollow.selected = NO;
    [musicFollow removeFromSuperview];
    [podcastsFollow removeFromSuperview];

    // A rebuilt chip with the same ID needs its new target, even with the same title.
    UIControl *replacement = makeChip(music.accessibilityIdentifier, music.accessibilityLabel, &replacementFired);
    [music removeFromSuperview];
    [stack insertArrangedSubview:replacement atIndex:1];
    [stack layoutIfNeeded];
    replacement.enabled = NO;
    CHECK(placeFilters(header, stack, title, 24, 400));
    CHECK(strip.choices[1] == songs && songs.source == replacement && !songs.enabled);
    CHECK(songs.accessibilityTraits & UIAccessibilityTraitNotEnabled);
    [songs sendActionsForControlEvents:UIControlEventTouchUpInside];
    CHECK(!replacementFired && sg_musicFired == 1);
    checkFocusIndicator(strip, indicator, all);
    replacement.enabled = YES;
    CHECK(placeFilters(header, stack, title, 24, 400));
    CHECK(songs.enabled && !(songs.accessibilityTraits & UIAccessibilityTraitNotEnabled));
    [songs sendActionsForControlEvents:UIControlEventTouchUpInside];
    CHECK(replacementFired == 1 && sg_musicFired == 1);
    checkSelector(strip, indicator, all, songs);
    all.selected = NO;
    replacement.selected = YES;
    CHECK(placeFilters(header, stack, title, 24, 400));
    checkFocusIndicator(strip, indicator, replacement);
    sg_header = nil;
    sgr_focusAtLaunch = previousFocus;
}

static void checkFocusFilters(void) {
    BOOL previousFocus = sgr_focusAtLaunch;
    sgr_focusAtLaunch = YES;
    UIStackView *stack = chipStack();
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 330, 48)];
    [header addSubview:stack];
    sg_header = header;
    UILabel *title = [UILabel new];
    UIControl *music = (UIControl *)stack.arrangedSubviews[1];
    music.selected = YES;
    setHidePodcasts(NO);
    CHECK(placeFilters(header, stack, title, 24, 170));
    SGRFocusFilters *strip = objc_getAssociatedObject(header, &kFocusFiltersKey);
    CHECK(strip.choices.count == 4 && strip.active == music);
    UIView *indicator = strip.indicator;
    checkFocusIndicator(strip, indicator, music);
    CHECK(strip.bounds.size.width <= 170 && !strip.layer.mask);
    CHECK(filterIsInline(header, music));
    CHECK(!filterIsInline(header, (UIControl *)stack.arrangedSubviews[3]));
    SGRFocusFilter *button = strip.choices[1];
    CHECK(button.source == music && button.selected && button.bounds.size.height == 44);
    CHECK(button.accessibilityTraits & UIAccessibilityTraitSelected);
    CHECK(!(strip.choices.firstObject.accessibilityTraits & UIAccessibilityTraitSelected));
    CHECK([button.currentTitle isEqualToString:music.accessibilityLabel]);
    [button sendActionsForControlEvents:UIControlEventTouchUpInside];
    CHECK(sg_musicFired == 1 && sg_podcastsFired == 0);
    CHECK(placeFilters(header, stack, title, 24, 220));
    CHECK(strip.choices[1] == button);

    // Vary the width and language. Choices appear whole or move to the menu.
    NSArray *titles = @[@"All", @"Music", @"Podcasts", @"Audiobooks"];
    for (NSUInteger i = 0; i < titles.count; i++) stack.arrangedSubviews[i].accessibilityLabel = titles[i];
    CHECK(placeFilters(header, stack, title, 24, 265));
    CHECK(strip.bounds.size.width <= 265);
    for (SGRFocusFilter *choice in strip.choices) {
        CHECK(filterIsInline(header, choice.source) == !choice.hidden);
        if (choice.hidden) continue;
        CHECK(choice.bounds.size.width >= 44 && choice.bounds.size.height == 44);
        CHECK(CGRectContainsRect(strip.bounds, choice.frame));
    }

    // A narrow strip leaves Podcasts and Audiobooks in the overflow menu.
    CHECK(placeFilters(header, stack, title, 24, 142));
    UIControl *books = (UIControl *)stack.arrangedSubviews[3];
    CHECK([menuTitles() isEqualToArray:(@[@"Podcasts", @"Audiobooks"])]);
    UIMenu *overflow = (UIMenu *)menuElements().firstObject;
    UIControl *sender = [UIControl new];
    [sender addAction:(UIAction *)overflow.children.lastObject forControlEvents:UIControlEventPrimaryActionTriggered];
    [sender sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    CHECK(sg_audiobooksFired == 1);
    books.accessibilityLabel = @"Another category";
    [sender sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    CHECK(sg_audiobooksFired == 1);
    books.accessibilityLabel = @"Audiobooks";
    books.enabled = NO;
    overflow = (UIMenu *)menuElements().firstObject;
    CHECK(((UIAction *)overflow.children.lastObject).attributes & UIMenuElementAttributesDisabled);
    books.enabled = YES;
    riseFilters(header, CGAffineTransformIdentity, 0.40);
    CHECK(!strip.userInteractionEnabled && strip.accessibilityElementsHidden && strip.alpha == 1);
    CHECK([menuTitles() isEqualToArray:titles]);
    riseFilters(header, CGAffineTransformIdentity, 1);
    CHECK(strip.userInteractionEnabled && !strip.accessibilityElementsHidden);
    CHECK([menuTitles() isEqualToArray:(@[@"Podcasts", @"Audiobooks"])]);

    music.selected = NO;
    books.selected = YES;
    CHECK(placeFilters(header, stack, title, 24, 170));
    CHECK(strip.active == books && filterIsInline(header, books));
    checkFocusIndicator(strip, indicator, books);
    CHECK(CGRectContainsRect(strip.bounds, strip.choices.lastObject.frame));
    header.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    CHECK(placeFilters(header, stack, title, 24, 250));
    CHECK(CGRectGetMinX(strip.choices.firstObject.frame) > CGRectGetMinX(strip.choices.lastObject.frame));
    CHECK(CGRectGetMaxX(strip.frame) == header.bounds.size.width - SGRSideMargin);
    header.semanticContentAttribute = UISemanticContentAttributeUnspecified;
    books.accessibilityLabel = @"Livres audio et autres contenus pour toute la famille";
    CHECK(!placeFilters(header, stack, title, 24, 170));
    CHECK(strip.hidden && !filterIsInline(header, books));
    CHECK(placeFilters(header, stack, title, 24, 540) && filterIsInline(header, books));
    books.selected = NO;
    music.selected = YES;
    setHidePodcasts(YES);
    CHECK(placeFilters(header, stack, title, 24, 220));
    CHECK(strip.choices.count == 2 && strip.choices[1].source == music);
    CHECK(strip.choices[1] == button);
    checkFocusIndicator(strip, indicator, music);
    [strip layoutIfNeeded];
    CHECK(!strip.hidden && filterIsInline(header, music));
    CHECK(!placeFilters(header, stack, title, 24, 84) && strip.hidden);
    CHECK([menuTitles() isEqualToArray:(@[@"All", @"Music"])]);
    setHidePodcasts(NO);
    sg_header = nil;
    sgr_focusAtLaunch = previousFocus;
}

static void checkMenu(void) {
    chipStack();
    setHidePodcasts(NO);
    NSArray<NSString *> *all = @[@"전체", @"음악", @"팟캐스트", @"오디오북"];
    CHECK([menuTitles() isEqualToArray:all]);
    setHidePodcasts(YES);
    CHECK([menuTitles() isEqualToArray:(@[@"전체", @"음악"])]);
    setHidePodcasts(NO);
    CHECK([menuTitles() isEqualToArray:all]);
}

static void checkLeaving(void) {
    UIStackView *stack = chipStack();
    UIControl *defaultChip = stack.arrangedSubviews[0], *music = stack.arrangedSubviews[1], *podcasts = stack.arrangedSubviews[2];
    setHidePodcasts(NO);
    // Shown: a chosen Podcasts chip is left alone.
    defaultChip.selected = NO;
    podcasts.selected = YES;
    syncPodcastChips(stack);
    drainChips();
    CHECK(sg_defaultFired == 0);

    // Hidden, and chosen: back to the default chip on the next turn, not this one, and once.
    [defaults() setBool:YES forKey:SGRKeyHomeHidePodcasts];
    SGPrefsChanged();
    syncPodcastChips(stack);
    CHECK(sg_defaultFired == 0);
    until(@"default chip action", ^BOOL { return sg_defaultFired > 0; });
    CHECK(sg_defaultFired == 1);
    syncPodcastChips(stack);
    drainChips();
    CHECK(sg_defaultFired == 1);
    CHECK(sg_musicFired == 0 && sg_podcastsFired == 0);

    // Home followed: another chip chosen is left alone.
    podcasts.selected = NO;
    defaultChip.selected = NO;
    music.selected = YES;
    syncPodcastChips(stack);
    drainChips();
    CHECK(sg_defaultFired == 1);

    // Chosen again later, the way back is asked again.
    music.selected = NO;
    podcasts.selected = YES;
    syncPodcastChips(stack);
    until(@"default chip reselected", ^BOOL { return sg_defaultFired >= 2; });
    CHECK(sg_defaultFired == 2);
    podcasts.selected = NO;
    setHidePodcasts(NO);
}

// The switch flipped on while Home is on Podcasts: the observer takes Home off it, with no layout pass of the page.
static void checkLive(void) {
    UIStackView *stack = chipStack();
    setHidePodcasts(NO);
    ((UIControl *)stack.arrangedSubviews[2]).selected = YES;
    drainChips();
    CHECK(sg_defaultFired == 0);
    setHidePodcasts(YES);
    until(@"live preference returned to All", ^BOOL { return sg_defaultFired != 0; });
    CHECK(sg_defaultFired == 1);
    ((UIControl *)stack.arrangedSubviews[2]).selected = NO;
    setHidePodcasts(NO);
}

#pragma mark - Friday

// The device's calendar answers the weekday a check asks for (Sunday 1); 0 leaves it the calendar's own.
static NSInteger sg_weekday;
static IMP sg_component;
static NSInteger answerComponent(NSCalendar *self, SEL _cmd, NSCalendarUnit unit, NSDate *date) {
    if (unit == NSCalendarUnitWeekday && sg_weekday) return sg_weekday;
    return ((NSInteger (*)(NSCalendar *, SEL, NSCalendarUnit, NSDate *))sg_component)(self, _cmd, unit, date);
}

static void answerWeekday(NSInteger weekday) {
    if (!sg_component) {
        Method method = class_getInstanceMethod(NSCalendar.currentCalendar.class, @selector(component:fromDate:));
        sg_component = method_setImplementation(method, (IMP)answerComponent);
    }
    sg_weekday = weekday;
}

static CAAnimation *ringTurn(CALayer *ring) {
    return [ring.sublayers.firstObject animationForKey:@"turn"];
}

static void switchReduceMotion(BOOL on) {
    harnessMotion = on ? reduceMotion : allowMotion;
    [NSNotificationCenter.defaultCenter postNotificationName:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil];
}

// The pill's ring: only on a Friday, one turn in 6 s at no more than 30 frames a second, at the title's opacity as the
// title row scrolls, still while gone, and stopped and resumed by Reduce Motion as it is switched.
static void checkFriday(void) {
    UIWindow *window = [(id)UIApplication.sharedApplication.delegate window];
    UIView *glass = [[SGRHomeGlassHolder alloc] initWithFrame:CGRectMake(200, 100, 100, 44)];
    [window addSubview:glass];
    CGSize size = glass.bounds.size;

    answerWeekday(5);
    layoutFriday(glass, size);
    CHECK(objc_getAssociatedObject(glass, &kFridayKey) == nil);

    answerWeekday(6);
    harnessMotion = reduceMotion;
    layoutFriday(glass, size);
    CALayer *ring = objc_getAssociatedObject(glass, &kFridayKey);
    CHECK(ring && !ring.hidden && ring.superlayer == glass.layer && ring.opacity == 1);
    CHECK(CGRectEqualToRect(ring.frame, CGRectMake(0, 0, 100, 44)));
    NSLog(@"[harness] Friday ring: host Reduce Motion %d, fixture %d, turn %@",
          hostReducesMotion(), SGRReduceMotion(), ringTurn(ring) ? @"on" : @"off");
    CHECK(SGRReduceMotion() && !ringTurn(ring));
    switchReduceMotion(NO);
    CABasicAnimation *turn = (CABasicAnimation *)ringTurn(ring);
    NSLog(@"[harness] Friday ring: host/app state %ld/%ld, host/fixture Reduce Motion %d/%d, window %d, resigning %d, power %d, heat %ld, turn %@, duration %.1f max FPS %.0f",
          (long)UIApplication.sharedApplication.applicationState, (long)fixtureState, hostReducesMotion(), SGRReduceMotion(),
          glass.window != nil, ((SGRHomeGlassHolder *)glass).resigning, lowPower, (long)heat,
          turn ? @"on" : @"off", turn.duration, turn.preferredFrameRateRange.maximum);
    CHECK(turn.duration == 6 && turn.preferredFrameRateRange.maximum == 30);

    extern __weak UIView *harnessSettledPlayerField;
    UIView *cover = [[UIView alloc] initWithFrame:glass.frame];
    [window addSubview:cover];
    harnessSettledPlayerField = cover;
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerVisibilityDidChangeNotification object:nil];
    CHECK(!ringTurn(ring));
    harnessSettledPlayerField = nil;
    [cover removeFromSuperview];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerVisibilityDidChangeNotification object:nil];
    CHECK(ringTurn(ring));
    [glass removeFromSuperview];
    CHECK(!ringTurn(ring));
    [window addSubview:glass];
    CHECK(ringTurn(ring));
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    CHECK(!ringTurn(ring));
    fixtureState = UIApplicationStateInactive;
    layoutFriday(glass, size);
    CHECK(!ringTurn(ring));
    fixtureState = UIApplicationStateActive;
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    CHECK(ringTurn(ring));
    lowPower = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:NSProcessInfoPowerStateDidChangeNotification object:nil];
    CHECK(!ringTurn(ring));
    heat = NSProcessInfoThermalStateSerious;
    lowPower = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:NSProcessInfoPowerStateDidChangeNotification object:nil];
    CHECK(!ringTurn(ring));
    heat = NSProcessInfoThermalStateFair;
    [NSNotificationCenter.defaultCenter postNotificationName:NSProcessInfoThermalStateDidChangeNotification object:nil];
    CHECK(ringTurn(ring));

    fadeRing(glass, 0.4);
    CHECK(ring.opacity == 0.4f && ringTurn(ring) != nil);
    fadeRing(glass, 0);
    CHECK(ring.opacity == 0 && ringTurn(ring) == nil);
    fadeRing(glass, 1);
    CHECK(ring.opacity == 1 && ringTurn(ring) != nil);

    // Reduce Motion switched with no layout after it.
    switchReduceMotion(YES);
    CHECK(ringTurn(ring) == nil);
    switchReduceMotion(NO);
    CHECK(ringTurn(ring) != nil);

    // Saturday's layout hides the ring, and the title faded away and back leaves it hidden and still.
    answerWeekday(7);
    layoutFriday(glass, size);
    CHECK(ring.hidden && ringTurn(ring) == nil);
    fadeRing(glass, 0);
    fadeRing(glass, 1);
    CHECK(ring.hidden && ringTurn(ring) == nil);
    answerWeekday(0);
    [glass removeFromSuperview];
    harnessMotion = useHostMotion;
}

static void run(void) {
    checkFocusFilters();
    checkFocusFilterChanges();
    checkMenu();
    checkLeaving();
    checkLive();
    checkFriday();
    [defaults() removeObjectForKey:SGRKeyHomeHidePodcasts];
    printf("[harness] home-podcasts: %lu checks passed\n", (unsigned long)sg_checks);
    puts("PASS Home podcasts");
    fflush(stdout);
    exit(0);
}

@interface HomePodcastsApp : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation HomePodcastsApp
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    self.window.rootViewController = [UIViewController new];
    // A timer, not a block of the main queue: the checks run the run loop, which would not run the main queue's other blocks from inside one.
    [NSTimer scheduledTimerWithTimeInterval:0 repeats:NO block:^(NSTimer *timer) { run(); }];
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HomePodcastsApp.class));
    }
}
