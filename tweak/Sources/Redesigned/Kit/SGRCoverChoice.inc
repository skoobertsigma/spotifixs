// A still collection for comparing cover layouts. Use the same three local
// posters on both sides of a swipe, even when the playing song changes.
static NSArray<NSString *> *collectionTitles(void) {
    return @[SGL(@"settings.visual_mode.periapsis", @"Periapsis"),
             SGL(@"settings.visual_mode.night_city", @"Night City"),
             SGL(@"settings.visual_mode.rain", @"Digital Rain")];
}

static UIImage *collectionArtwork(NSBundle *bundle, NSUInteger index) {
    NSString *const files[] = {@"CinemaCards/orbit.jpg", @"CinemaCards/bridge.jpg", @"CinemaCards/circuit.jpg"};
    return [UIImage imageNamed:files[index] inBundle:bundle compatibleWithTraitCollection:nil] ?: SGRPreviewArt(index);
}

static UIImageView *collectionCover(UIImage *image, CGFloat radius) {
    UIImageView *cover = [[UIImageView alloc] initWithImage:image];
    cover.clipsToBounds = YES;
    cover.contentMode = UIViewContentModeScaleAspectFill;
    cover.layer.cornerCurve = kCACornerCurveContinuous;
    cover.layer.cornerRadius = radius;
    return cover;
}

static UILabel *collectionLabel(NSString *text, CGFloat size, UIFontWeight weight, CGFloat alpha) {
    UILabel *label = SGRPreviewLabel(text, [UIColor colorWithWhite:1 alpha:alpha]);
    label.font = [UIFont systemFontOfSize:size weight:weight];
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = .78;
    return label;
}

static UIView *collectionKey(NSString *symbol, CGFloat size, CGFloat glyph, UIColor *fill) {
    UIView *disc = [[UIView alloc] initWithFrame:CGRectMake(0, 0, size, size)];
    disc.backgroundColor = fill;
    disc.layer.cornerRadius = size / 2;
    SGRPreviewCenter(SGRPreviewAddSymbol(disc, symbol, UIColor.whiteColor), disc.bounds, glyph);
    return disc;
}

@interface SGRCoverLayoutSample : UIView
- (instancetype)initWithSize:(CGSize)size playlist:(BOOL)playlist fullCover:(BOOL)full;
@end

@implementation SGRCoverLayoutSample {
    BOOL _full, _playlist;
    UIImageView *_cover;
    UIView *_fade, *_wash, *_back, *_more, *_shuffle, *_add;
    UIButton *_play;
    UILabel *_title, *_detail;
    NSArray<NSArray<UIView *> *> *_tracks;
}

- (instancetype)initWithSize:(CGSize)size playlist:(BOOL)playlist fullCover:(BOOL)full {
    if (!(self = [super initWithFrame:(CGRect){CGPointZero, size}])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = self.clipsToBounds = YES;
    _full = full;
    _playlist = playlist;
    NSArray<NSString *> *names = collectionTitles();
    NSUInteger index = playlist ? 1 : 0;
    UIColor *field = SGColorRGB(playlist ? 0x190F21 : 0x1A130E);
    self.backgroundColor = field;
    if (!full) {
        _wash = SGRPreviewGradient(@[SGColorRGB(playlist ? 0x652C62 : 0x714521), field], CGPointZero, CGPointMake(.2, 1));
        [self addSubview:_wash];
    }
    NSBundle *bundle = SGResourceBundle();
    _cover = collectionCover(collectionArtwork(bundle, index), full ? 0 : 14);
    _cover.accessibilityIdentifier = @"spotifix.cover.sample.artwork";
    [self addSubview:_cover];
    if (full) {
        _fade = SGRPreviewGradient(@[[field colorWithAlphaComponent:0], field], CGPointMake(.5, 0), CGPointMake(.5, 1));
        [self addSubview:_fade];
    }
    UIColor *glass = [UIColor colorWithWhite:0 alpha:.44], *light = [UIColor colorWithWhite:1 alpha:.14];
    _back = collectionKey(@"chevron.backward", 38, 17, glass);
    _more = collectionKey(@"ellipsis", 38, 18, glass);
    _title = collectionLabel(names[index], 28, UIFontWeightBold, 1);
    _detail = collectionLabel(playlist ? SGL(@"settings.pixie.category.playlist", @"Playlist")
                                       : SGL(@"settings.pixie.category.album", @"Album"), 16, UIFontWeightMedium, .72);
    _title.textAlignment = _detail.textAlignment = NSTextAlignmentCenter;
    _shuffle = collectionKey(@"shuffle", SGRActionHeight, 21, light);
    _add = collectionKey(@"plus", SGRActionHeight, 20, light);
    _play = [UIButton buttonWithType:UIButtonTypeCustom];
    _play.backgroundColor = UIColor.whiteColor;
    _play.layer.cornerRadius = SGRActionHeight / 2;
    _play.tintColor = UIColor.blackColor;
    [_play setTitleColor:UIColor.blackColor forState:UIControlStateNormal];
    _play.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    _play.titleLabel.adjustsFontSizeToFitWidth = YES;
    [_play setImage:[UIImage systemImageNamed:@"play.fill"] forState:UIControlStateNormal];
    [_play setTitle:[NSString stringWithFormat:@" %@ ", SGL(@"settings.artist.play.header", @"Play")]
            forState:UIControlStateNormal];
    for (UIView *view in @[_back, _more, _title, _detail, _shuffle, _play, _add]) [self addSubview:view];
    NSMutableArray *tracks = [NSMutableArray array];
    for (NSUInteger i = 0; i < names.count; i++) {
        NSUInteger song = (i + 1) % names.count;
        UIView *lead = playlist ? (UIView *)collectionCover(song == index ? _cover.image : collectionArtwork(bundle, song), 6)
                                : collectionLabel(@(i + 1).stringValue, 15, UIFontWeightMedium, .55);
        UILabel *name = collectionLabel(names[song], 17, UIFontWeightSemibold, 1);
        UIImageView *dots = SGRPreviewSymbol(@"ellipsis", [UIColor colorWithWhite:1 alpha:.68]);
        [tracks addObject:@[lead, name, dots]];
        for (UIView *part in tracks.lastObject) [self addSubview:part];
    }
    _tracks = tracks;
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    if (MIN(w, h) < 180) return;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    BOOL wide = w > h && w >= 500;
    CGFloat pad = MIN(32, round(w * .056)), top = wide ? 32 : MAX(42, round(h * .075));
    _back.center = CGPointMake(rtl ? w - pad - 19 : pad + 19, top);
    _more.center = CGPointMake(rtl ? pad + 19 : w - pad - 19, top);
    CGFloat column = wide ? floor(w * .44) : w, mid = rtl ? column / 2 : w - column / 2;
    CGFloat info = wide ? MAX(54, (h - 294) / 2) : MIN(w * 1.03, h * .50);
    CGFloat side = MAX(1, wide ? MIN(h - 86, w - column - 2 * pad) : info - top - 48);
    CGFloat width = wide ? w - column : w;
    CGFloat left = wide && rtl ? column : 0;
    _wash.frame = CGRectMake(0, 0, w, h * .68);
    if (_full) {
        _cover.frame = CGRectMake(left, 0, width, wide ? h : info + 56);
        _fade.frame = _cover.frame;
        CAGradientLayer *fade = (CAGradientLayer *)_fade.layer;
        fade.startPoint = wide ? CGPointMake(rtl ? .32 : .68, .5) : CGPointMake(.5, .52);
        fade.endPoint = wide ? CGPointMake(rtl ? 0 : 1, .5) : CGPointMake(.5, 1);
    } else {
        _cover.frame = CGRectMake(left + (width - side) / 2, wide ? (h - side) / 2 : top + 28, side, side);
    }
    CGFloat span = column - pad * 2;
    _title.frame = CGRectMake(mid - span / 2, info, span, 35);
    _detail.frame = CGRectMake(mid - span / 2, info + 36, span, 22);
    CGFloat play = MIN(148, column - 2 * (SGRActionHeight + 28));
    CGFloat y = info + 76;
    _play.frame = CGRectMake(mid - play / 2, y, play, SGRActionHeight);
    CGFloat offset = play / 2 + 16 + SGRActionHeight / 2;
    _shuffle.center = CGPointMake(mid - offset, y + SGRActionHeight / 2);
    _add.center = CGPointMake(mid + offset, y + SGRActionHeight / 2);
    CGFloat row = MIN(76, MAX(32, (h - y - SGRActionHeight - 24) / _tracks.count));
    CGFloat lead = _playlist ? MIN(42, row - 6) : 22, gap = lead + 12;
    CGFloat x = mid - span / 2, end = x + span;
    y += SGRActionHeight + 12 + row / 2;
    for (NSArray<UIView *> *track in _tracks) {
        track[0].frame = CGRectMake(rtl ? end - lead : x, y - lead / 2, lead, lead);
        ((UILabel *)track[1]).textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
        track[1].frame = CGRectMake(x + (rtl ? 30 : gap), y - 14, span - gap - 30, 28);
        track[2].frame = CGRectMake(rtl ? x : end - 20, y - 10, 20, 20);
        y += row;
    }
}
@end

UIView *SGRCoverLayoutPreview(CGSize size, BOOL playlist, BOOL fullCover) {
    return [[SGRCoverLayoutSample alloc] initWithSize:size playlist:playlist fullCover:fullCover];
}

// Only the Liked Songs tile changes between pages. Keeping it in the library
// grid makes the border, scale and contrast against other covers visible.
@interface SGRLibraryArtworkSample : UIView
- (instancetype)initWithSize:(CGSize)size artwork:(UIImage *)artwork bordered:(BOOL)bordered;
@end

@implementation SGRLibraryArtworkSample {
    UILabel *_title;
    UIImageView *_avatar;
    NSArray<UILabel *> *_chips;
    NSArray<NSArray<UIView *> *> *_items;
}

- (instancetype)initWithSize:(CGSize)size artwork:(UIImage *)artwork bordered:(BOOL)bordered {
    if (!(self = [super initWithFrame:(CGRect){CGPointZero, size}])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = self.clipsToBounds = YES;
    self.backgroundColor = SGColorRGB(0x101013);
    _title = collectionLabel(SGL(@"settings.library.preview.title", @"Your Library"), 31, UIFontWeightBold, 1);
    _avatar = SGRPreviewSymbol(@"person.crop.circle.fill", SGRSecondary());
    [self addSubview:_title];
    [self addSubview:_avatar];
    _chips = @[collectionLabel(SGL(@"settings.playlist.title", @"Playlists"), 14, UIFontWeightMedium, 1),
               collectionLabel(SGL(@"settings.album.title", @"Albums"), 14, UIFontWeightMedium, 1),
               collectionLabel(SGL(@"settings.artist.title", @"Artists"), 14, UIFontWeightMedium, 1)];
    for (UILabel *chip in _chips) {
        chip.backgroundColor = [UIColor colorWithWhite:1 alpha:.11];
        chip.textAlignment = NSTextAlignmentCenter;
        chip.layer.cornerRadius = 17;
        chip.clipsToBounds = YES;
        [self addSubview:chip];
    }
    NSArray *names = [@[SGL(@"settings.tabbar.preset.liked_songs", @"Liked Songs")] arrayByAddingObjectsFromArray:collectionTitles()];
    NSBundle *bundle = SGResourceBundle();
    NSMutableArray *items = [NSMutableArray array];
    for (NSUInteger i = 0; i < names.count; i++) {
        UIImageView *tile = collectionCover(i ? collectionArtwork(bundle, i - 1) : artwork, SGRRadiusCover);
        if (i == 0) {
            tile.accessibilityIdentifier = @"spotifix.cover.sample.artwork";
            tile.layer.borderWidth = bordered ? 1 : 0;
            tile.layer.borderColor = [UIColor colorWithWhite:1 alpha:.54].CGColor;
        }
        UILabel *name = collectionLabel(names[i], 17, UIFontWeightSemibold, 1);
        UILabel *kind = collectionLabel(i % 2 ? SGL(@"settings.pixie.category.album", @"Album")
                                             : SGL(@"settings.pixie.category.playlist", @"Playlist"), 14, UIFontWeightMedium, .64);
        [items addObject:@[tile, name, kind]];
        for (UIView *part in items.lastObject) [self addSubview:part];
    }
    _items = items;
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    if (MIN(w, h) < 180) return;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    BOOL wide = w > h && w >= 500;
    CGFloat pad = MIN(36, round(w * .055)), top = wide ? 16 : round(h * .085);
    _title.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    _title.frame = CGRectMake(rtl ? pad + 48 : pad, top, w - 2 * pad - 48, 40);
    _avatar.frame = CGRectMake(rtl ? pad : w - pad - 34, top + 3, 34, 34);
    CGFloat gap = 14, span = w - 2 * pad, offset = pad;
    for (UILabel *chip in _chips) {
        CGFloat width = MIN((span - 16) / 3, ceil(chip.intrinsicContentSize.width) + 28);
        chip.frame = CGRectMake(rtl ? w - offset - width : offset, top + 54, width, 34);
        offset += width + 8;
    }
    NSUInteger columns = wide ? _items.count : 2;
    CGFloat start = top + (wide ? 104 : 116);
    CGFloat height = (h - start) / (_items.count / columns) - 64;
    CGFloat side = MAX(1, floor(MIN((span - (columns - 1) * gap) / columns, height)));
    CGFloat left = (w - columns * side - (columns - 1) * gap) / 2;
    for (NSUInteger i = 0; i < _items.count; i++) {
        NSArray<UIView *> *parts = _items[i];
        CGFloat x = left + (rtl ? columns - 1 - i % columns : i % columns) * (side + gap);
        CGFloat y = start + (i / columns) * (side + 64);
        ((UILabel *)parts[1]).textAlignment = ((UILabel *)parts[2]).textAlignment = _title.textAlignment;
        parts[0].frame = CGRectMake(x, y, side, side);
        parts[1].frame = CGRectMake(x, y + side + 7, side, 22);
        parts[2].frame = CGRectMake(x, y + side + 29, side, 19);
    }
}
@end

UIView *SGRLibraryArtworkPreview(CGSize size, UIImage *artwork, BOOL bordered) {
    return [[SGRLibraryArtworkSample alloc] initWithSize:size artwork:artwork bordered:bordered];
}
