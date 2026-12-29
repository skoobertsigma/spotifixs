#import "LocalMusicShelf.h"
#import "Core/SGLocalize.h"
#import "Settings/SGPageStyle.h"

@interface SGLocalAlbumButton : UIControl
@property (nonatomic, strong) SGLocalMusicGroup *album;
@property (nonatomic, strong) NSOperation *request;
- (void)loadArtwork;
@end

@implementation SGLocalAlbumButton {
    UIImageView *_artwork, *_placeholder;
    UILabel *_title, *_artist;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _artwork = [UIImageView new];
    _artwork.contentMode = UIViewContentModeScaleAspectFill;
    _artwork.clipsToBounds = YES;
    _artwork.layer.cornerRadius = 10;
    _artwork.layer.cornerCurve = kCACornerCurveContinuous;
    [_artwork.heightAnchor constraintEqualToAnchor:_artwork.widthAnchor].active = YES;
    _placeholder = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"opticaldisc"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:42 weight:UIImageSymbolWeightLight]]];
    _placeholder.translatesAutoresizingMaskIntoConstraints = NO;
    [_artwork addSubview:_placeholder];
    _title = [UILabel new];
    _title.numberOfLines = 2;
    _artist = [UILabel new];
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[_artwork, _title, _artist]];
    stack.userInteractionEnabled = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 2;
    [stack setCustomSpacing:7 afterView:_artwork];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [_placeholder.centerXAnchor constraintEqualToAnchor:_artwork.centerXAnchor],
        [_placeholder.centerYAnchor constraintEqualToAnchor:_artwork.centerYAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:self.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
    ]];
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    return self;
}
- (void)setAlbum:(SGLocalMusicGroup *)album {
    [self.request cancel];
    _album = album;
    _artwork.image = nil;
    _placeholder.hidden = NO;
    _artwork.backgroundColor = SGCardBackground();
    _placeholder.tintColor = SGGrey();
    _title.font = SGSectionHeaderFont();
    _title.textColor = SGPagePrimary();
    _title.text = album.name;
    _artist.font = SGTitleFont();
    _artist.textColor = SGGrey();
    _artist.text = album ? SGLocalAlbumArtist(album) : nil;
    self.accessibilityLabel = album ? [NSString stringWithFormat:@"%@, %@", _title.text, _artist.text] : nil;
    self.isAccessibilityElement = album != nil;
    self.alpha = album ? 1 : 0;
}
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = _album ? (highlighted ? 0.65 : 1) : 0;
}
- (void)loadArtwork {
    [self.request cancel];
    SGLocalMusicArtworkReference *reference = _album.artwork;
    if (!reference) return;
    NSUInteger pixels = ceil(MIN(360, self.bounds.size.width) * self.traitCollection.displayScale);
    __weak typeof(self) weakSelf = self;
    self.request = [SGLocalMusicArtworkCache.sharedCache load:reference pixelSize:pixels completion:^(UIImage *image) {
        SGLocalAlbumButton *button = weakSelf;
        if (!button || button.album.artwork != reference || !image) return;
        button->_artwork.image = image;
        button->_placeholder.hidden = YES;
    }];
}
@end

@implementation SGLocalMusicAlbumRow {
    UIStackView *_tiles;
    void (^_select)(SGLocalMusicGroup *);
}
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if (!(self = [super initWithStyle:style reuseIdentifier:identifier])) return nil;
    self.backgroundColor = UIColor.clearColor;
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    _tiles = [UIStackView new];
    _tiles.alignment = UIStackViewAlignmentTop;
    _tiles.distribution = UIStackViewDistributionFillEqually;
    _tiles.spacing = 14;
    _tiles.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:_tiles];
    [NSLayoutConstraint activateConstraints:@[
        [_tiles.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:18],
        [_tiles.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-18],
        [_tiles.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:6],
        [_tiles.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-14],
    ]];
    return self;
}
- (void)open:(SGLocalAlbumButton *)sender { if (sender.album) _select(sender.album); }
- (void)cancelArtwork {
    for (SGLocalAlbumButton *button in _tiles.arrangedSubviews) [button.request cancel];
}
- (void)loadArtwork {
    [self layoutIfNeeded];
    for (SGLocalAlbumButton *button in _tiles.arrangedSubviews) [button loadArtwork];
}
- (void)showAlbums:(NSArray<SGLocalMusicGroup *> *)albums from:(NSUInteger)start columns:(NSUInteger)columns
            select:(void (^)(SGLocalMusicGroup *))select {
    [self cancelArtwork];
    _select = [select copy];
    while (_tiles.arrangedSubviews.count > columns) [_tiles.arrangedSubviews.lastObject removeFromSuperview];
    while (_tiles.arrangedSubviews.count < columns) {
        SGLocalAlbumButton *button = [SGLocalAlbumButton new];
        [button addTarget:self action:@selector(open:) forControlEvents:UIControlEventTouchUpInside];
        [_tiles addArrangedSubview:button];
    }
    for (SGLocalAlbumButton *button in _tiles.arrangedSubviews) {
        button.album = start < albums.count ? albums[start] : nil;
        ++start;
    }
}
@end

static const CGFloat kAlbumArtworkSidePoints = 140;

@interface SGLocalMusicAlbumTile : UICollectionViewCell
@property (nonatomic, strong) UIImageView *artwork;
@property (nonatomic, strong) UILabel *title;
@property (nonatomic, strong) NSOperation *request;
@end
@implementation SGLocalMusicAlbumTile
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _artwork = [UIImageView new];
    _artwork.contentMode = UIViewContentModeScaleAspectFit;
    _artwork.clipsToBounds = YES;
    [_artwork.heightAnchor constraintEqualToConstant:kAlbumArtworkSidePoints].active = YES;
    _title = [UILabel new];
    _title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
    _title.adjustsFontForContentSizeCategory = YES;
    _title.numberOfLines = 2;
    _title.textColor = UIColor.whiteColor;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[_artwork, _title]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 8;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:self.contentView.topAnchor],
        [stack.bottomAnchor constraintLessThanOrEqualToAnchor:self.contentView.bottomAnchor],
    ]];
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    return self;
}
- (void)prepareForReuse {
    [super prepareForReuse];
    [self.request cancel];
    self.request = nil;
    self.artwork.image = nil;
}
@end

@interface SGLocalMusicShelf () <UICollectionViewDataSource, UICollectionViewDelegate>
@end
@implementation SGLocalMusicShelf {
    UICollectionView *_collection;
    NSArray<SGLocalMusicGroup *> *_albums;
    void (^_select)(SGLocalMusicGroup *);
    NSLayoutConstraint *_height;
}
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if (!(self = [super initWithStyle:style reuseIdentifier:identifier])) return nil;
    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
    layout.scrollDirection = UICollectionViewScrollDirectionHorizontal;
    layout.minimumLineSpacing = 12;
    _collection = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    _collection.backgroundColor = UIColor.clearColor;
    _collection.dataSource = self;
    _collection.delegate = self;
    _collection.prefetchingEnabled = NO;
    [_collection registerClass:SGLocalMusicAlbumTile.class forCellWithReuseIdentifier:@"album"];
    _collection.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:_collection];
    _height = [_collection.heightAnchor constraintEqualToConstant:200];
    [NSLayoutConstraint activateConstraints:@[
        [_collection.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [_collection.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
        [_collection.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:12],
        [_collection.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-12], _height,
    ]];
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    return self;
}
- (void)showAlbums:(NSArray<SGLocalMusicGroup *> *)albums select:(void (^)(SGLocalMusicGroup *))select {
    _albums = albums;
    _select = [select copy];
    CGFloat height = kAlbumArtworkSidePoints + 8 + ceil([UIFont preferredFontForTextStyle:UIFontTextStyleCaption1].lineHeight * 2);
    ((UICollectionViewFlowLayout *)_collection.collectionViewLayout).itemSize = CGSizeMake(kAlbumArtworkSidePoints, height);
    _height.constant = height;
    [_collection reloadData];
}
- (NSInteger)collectionView:(UICollectionView *)collection numberOfItemsInSection:(NSInteger)section { return _albums.count; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)collection cellForItemAtIndexPath:(NSIndexPath *)path {
    SGLocalMusicAlbumTile *cell = [collection dequeueReusableCellWithReuseIdentifier:@"album" forIndexPath:path];
    SGLocalMusicGroup *album = _albums[path.item];
    cell.title.text = album.name.length ? album.name : SGL(@"settings.localmusic.unknown", @"Unknown");
    cell.accessibilityLabel = cell.title.text;
    cell.artwork.image = [UIImage systemImageNamed:@"opticaldisc"];
    return cell;
}
- (void)collectionView:(UICollectionView *)collection willDisplayCell:(UICollectionViewCell *)item forItemAtIndexPath:(NSIndexPath *)path {
    SGLocalMusicAlbumTile *cell = (id)item;
    [cell.request cancel];
    __weak SGLocalMusicAlbumTile *weakCell = cell;
    cell.request = [SGLocalMusicArtworkCache.sharedCache load:_albums[path.item].artwork
        pixelSize:(NSUInteger)ceil(kAlbumArtworkSidePoints * self.traitCollection.displayScale) completion:^(UIImage *image) {
            if (image) weakCell.artwork.image = image;
        }];
}
- (void)collectionView:(UICollectionView *)collection didEndDisplayingCell:(UICollectionViewCell *)item forItemAtIndexPath:(NSIndexPath *)path {
    SGLocalMusicAlbumTile *cell = (id)item;
    [cell.request cancel];
    cell.request = nil;
    cell.artwork.image = nil;
}
- (void)collectionView:(UICollectionView *)collection didSelectItemAtIndexPath:(NSIndexPath *)path { _select(_albums[path.item]); }
@end
