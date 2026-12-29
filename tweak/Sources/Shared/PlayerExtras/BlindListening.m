#import "PlayerExtras.h"
#import "MusicJournal.h"
#import "Core/SGGlass.h"
#import "Core/SGLocalize.h"
#import "Core/SGViewTree.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/Player/SGPlayingArtwork.h"
#import "Shared/Player/SongMenuURI.h"
#import "Shared/SongBookmarks/BookmarkStore.h"

NSString *SGBlindTitle(void) { return SGL(@"extras.blind.title", @"Blind listening"); }

static NSString *unavailable(void) {
    return SGL(@"extras.blind.play", @"Play a song on this iPhone first.");
}
static NSString *songURI(void) {
    NSString *uri = SGSongMenuCanonicalURI(SGURIString(SGPlayerState().track.URI));
    return SGBookmarkSongURI(uri) ? uri : nil;
}

@interface SGBlindPlayer : UIViewController <SGPlayerStateObserver>
@property (nonatomic, strong) SGAccountScope *owner;
@end

@implementation SGBlindPlayer {
    UIImageView *_cover;
    UILabel *_name, *_caption;
    UIStackView *_stars;
    UIButton *_reveal, *_play, *_skip;
    NSString *_uri, *_uid;
    BOOL _revealed, _saving;
    NSUInteger _turn, _rating;
}

- (UIButton *)button:(NSString *)title symbol:(NSString *)symbol selector:(SEL)action {
    UIButtonConfiguration *config = [UIButtonConfiguration tintedButtonConfiguration];
    config.baseForegroundColor = UIColor.whiteColor;
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    if (symbol) config.image = [UIImage systemImageNamed:symbol]; else config.title = title;
    config.contentInsets = NSDirectionalEdgeInsetsMake(8, 8, 8, 8);
    UIButton *button = [UIButton buttonWithConfiguration:config primaryAction:nil];
    button.accessibilityLabel = title;
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:46].active = YES;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:.046 green:.05 blue:.085 alpha:1];
    self.view.accessibilityViewIsModal = YES;
    SGViewSetRedactsDiagnosticText(self.view, YES);
    UIButton *close = [self button:SGL(@"common.close", @"Close") symbol:@"xmark" selector:@selector(close)];
    close.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:close];

    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];
    _cover = [UIImageView new];
    _cover.contentMode = UIViewContentModeScaleAspectFill;
    _cover.layer.cornerRadius = 24;
    _cover.clipsToBounds = YES;
    _cover.tintColor = [UIColor colorWithRed:.72 green:.77 blue:1 alpha:1];
    _cover.backgroundColor = [UIColor colorWithWhite:1 alpha:.07];
    UIView *art = [UIView new];
    [art addSubview:_cover];
    _cover.translatesAutoresizingMaskIntoConstraints = NO;
    _name = [UILabel new];
    _caption = [UILabel new];
    for (UILabel *label in @[_name, _caption]) {
        label.font = [UIFont preferredFontForTextStyle:label == _name ? UIFontTextStyleTitle2 : UIFontTextStyleBody];
        label.adjustsFontForContentSizeCategory = YES;
        label.numberOfLines = 0;
        label.textAlignment = NSTextAlignmentCenter;
        label.textColor = label == _name ? UIColor.whiteColor : UIColor.secondaryLabelColor;
    }
    _stars = [UIStackView new];
    _stars.distribution = UIStackViewDistributionFillEqually;
    _stars.spacing = 5;
    for (int i = 1; i <= 5; ++i) {
        UIButton *star = [self button:[NSString stringWithFormat:SGL(@"extras.blind.rate", @"Rate %d out of 5"), i]
            symbol:@"star" selector:@selector(rate:)];
        star.tag = i;
        [_stars addArrangedSubview:star];
    }
    _play = [self button:SGL(@"settings.gestures.action.play_pause", @"Play or pause") symbol:@"playpause.fill" selector:@selector(playPause)];
    _skip = [self button:SGL(@"settings.liveactivity.preview.control.next", @"Next") symbol:@"forward.end.fill" selector:@selector(skip)];
    _reveal = [self button:SGL(@"extras.blind.reveal", @"Reveal song") symbol:nil selector:@selector(reveal)];
    UIStackView *controls = [[UIStackView alloc] initWithArrangedSubviews:@[_play, _skip]];
    controls.distribution = UIStackViewDistributionFillEqually;
    controls.spacing = 12;
    UIStackView *list = [[UIStackView alloc] initWithArrangedSubviews:@[art, _name, _caption, _stars, _reveal, controls]];
    list.axis = UILayoutConstraintAxisVertical;
    list.spacing = 18;
    list.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:list];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide, *content = scroll.contentLayoutGuide;
    NSLayoutConstraint *size = [_cover.widthAnchor constraintEqualToAnchor:list.widthAnchor multiplier:.72];
    size.priority = UILayoutPriorityDefaultHigh;
    NSLayoutConstraint *width = [list.widthAnchor constraintEqualToAnchor:safe.widthAnchor constant:-44];
    width.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        [close.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-18],
        [close.topAnchor constraintEqualToAnchor:safe.topAnchor constant:4],
        [close.widthAnchor constraintEqualToConstant:46],
        [scroll.topAnchor constraintEqualToAnchor:close.bottomAnchor constant:4],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [list.topAnchor constraintEqualToAnchor:content.topAnchor constant:12],
        [list.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-20],
        [list.centerXAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.centerXAnchor],
        [content.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor],
        [list.widthAnchor constraintLessThanOrEqualToConstant:420], width,
        [list.widthAnchor constraintLessThanOrEqualToAnchor:safe.widthAnchor constant:-24],
        [_cover.topAnchor constraintEqualToAnchor:art.topAnchor],
        [_cover.bottomAnchor constraintEqualToAnchor:art.bottomAnchor],
        [_cover.centerXAnchor constraintEqualToAnchor:art.centerXAnchor],
        [_cover.heightAnchor constraintEqualToAnchor:_cover.widthAnchor],
        [_cover.widthAnchor constraintLessThanOrEqualToAnchor:safe.heightAnchor multiplier:.35], size
    ]];
    SGAddPlayerStateObserver(self);
    for (NSString *name in @[SGAccountDidChange, SGPlayerPlaybackLocationDidChangeNotification, SGCurrentArtworkDidChange])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(changed:) name:name object:nil];
    [self playerStateDidChange:SGPlayerState()];
}

- (void)changed:(NSNotification *)note { [self playerStateDidChange:SGPlayerState()]; }
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (BOOL)accessibilityPerformEscape { [self close]; return YES; }

- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (_owner != SGAccountScope.current || SGPlayerPlaybackIsRemote()) { [self close]; return; }
    NSString *uri = songURI();
    NSString *uid = [state.track respondsToSelector:@selector(UID)] ? state.track.UID : nil;
    if (!_turn || !((_uri == uri || [_uri isEqual:uri]) && (_uid == uid || [_uid isEqual:uid]))) {
        _uri = [uri copy];
        _uid = [uid copy];
        _turn++;
        _rating = 0;
        _revealed = _saving = NO;
    }
    [self render];
}

- (BOOL)current {
    SPTPlayerTrack *track = SGPlayerState().track;
    NSString *uid = [track respondsToSelector:@selector(UID)] ? track.UID : nil;
    return _owner && _owner == SGAccountScope.current && [_uri isEqual:songURI()] &&
        (_uid == uid || [_uid isEqual:uid]) && !SGPlayerPlaybackIsRemote();
}

- (void)render {
    SPTPlayerTrack *track = SGPlayerState().track;
    BOOL show = _revealed && [self current];
    UIImage *art = show ? SGCurrentArtwork() : nil;
    _cover.contentMode = art ? UIViewContentModeScaleAspectFill : UIViewContentModeCenter;
    _cover.image = art ?: [UIImage systemImageNamed:show ? @"music.note" : @"questionmark"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:58 weight:UIImageSymbolWeightSemibold]];
    NSString *title = show && [track respondsToSelector:@selector(trackTitle)] ? track.trackTitle : nil;
    NSString *artist = show && [track respondsToSelector:@selector(artistName)] ? track.artistName : nil;
    _name.text = show ? title ?: _uri : SGBlindTitle();
    _caption.text = show ? artist : _uri ? SGL(@"extras.blind.hint", @"Rate the song or reveal it. Ratings go to your music journal.") : unavailable();
    _stars.hidden = !_uri || (show && !_rating);
    _reveal.hidden = !_uri || show;
    _stars.userInteractionEnabled = _reveal.enabled = !_saving && !show;
    _play.enabled = _uri != nil;
    _skip.enabled = SGPlayerState().track != nil;
    for (UIButton *star in _stars.arrangedSubviews) {
        BOOL filled = star.tag <= (NSInteger)_rating;
        UIButtonConfiguration *config = star.configuration;
        config.image = [UIImage systemImageNamed:filled ? @"star.fill" : @"star"];
        config.baseForegroundColor = filled ? UIColor.systemYellowColor : UIColor.whiteColor;
        star.configuration = config;
        star.accessibilityTraits = UIAccessibilityTraitButton | (filled ? UIAccessibilityTraitSelected : 0);
    }
}

- (void)playPause {
    if (![self current]) return;
    id<SPTPlayer> player = SGPublishedPlayer();
    if (SGPlayerState().isPaused) {
        if ([player respondsToSelector:@selector(resume:)]) [player resume:nil];
    } else if ([player respondsToSelector:@selector(pause:)]) [player pause:nil];
}
- (void)skip {
    if (_owner != SGAccountScope.current || SGPlayerPlaybackIsRemote()) return;
    id<SPTPlayer> player = SGPublishedPlayer();
    if ([player respondsToSelector:@selector(skipToNextTrackWithOptions:)]) [player skipToNextTrackWithOptions:nil];
    else if ([player respondsToSelector:@selector(skipToNextTrack)]) [player skipToNextTrack];
}
- (void)reveal {
    if (![self current]) return;
    _revealed = YES;
    [self render];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, _name);
}
- (void)rate:(UIButton *)sender {
    if (![self current] || _saving || _revealed) return;
    _saving = YES;
    _rating = sender.tag;
    [self render];
    NSUInteger turn = _turn;
    SGJournalRate(_owner, _uri, _rating, ^(BOOL ok) {
        if (![self current] || turn != self->_turn) return;
        self->_saving = NO;
        if (ok) [self reveal];
        else {
            self->_rating = 0;
            [self render];
            if (self.viewIfLoaded.window)
                SGPresentInformation(self, SGBlindTitle(), SGL(@"extras.blind.save_error", @"Couldn’t save the rating. Try again or reveal the song."));
        }
    });
}
@end

UIViewController *SGBlindPage(void) {
    SGModRow *start = SGActionRow(SGL(@"extras.blind.start", @"Start blind listening"), nil, ^{
        UIViewController *presenter = SGTopController();
        SGAccountScope *account = SGAccountScope.current;
        if (!account || !songURI() || SGPlayerPlaybackIsRemote()) {
            SGPresentInformation(presenter, SGBlindTitle(), unavailable());
            return;
        }
        SGBlindPlayer *page = [SGBlindPlayer new];
        page.owner = account;
        page.modalPresentationStyle = UIModalPresentationFullScreen;
        page.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
        SGPresentDark(page);
        [presenter presentViewController:page animated:!UIAccessibilityIsReduceMotionEnabled() completion:nil];
    });
    return [[SGModPage alloc] initWithTitle:SGBlindTitle()
        intro:SGL(@"extras.blind.intro", @"Hide the cover, song and artist in this player until you rate or reveal them. Each new song starts hidden. The Lock Screen and other apps still show what’s playing.")
        sections:@[SGSection(nil, @[start, SGPageRow(SGJournalTitle(), ^UIViewController *{ return SGJournalPage(); })])] footer:nil];
}
