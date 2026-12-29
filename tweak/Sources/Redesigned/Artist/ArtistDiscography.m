#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRModeFinish.h"
#import "Shared/Navigation/Links.h"
#import "Shared/LocalArtists/LocalArtists.h"
#import "Shared/SpotifyMetadata/SGSpotifyTrack.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Artist.h"
#import "ArtistArtwork.h"
#import "ArtistDiscography.h"
#import "ArtistHiddenReleases.h"

enum { ArtistV4 = 8, AlbumV4 = 9 };
typedef NS_ENUM(NSUInteger, ReleaseKind) { Albums = 5, Singles, Compilations, LocalAlbums };
static const NSUInteger shelfLimit = 12, albumBatchSize = 10;

@interface SGRDiscRecord : NSObject
@property (nonatomic, copy) NSString *uri, *title, *year;
@property (nonatomic, strong) NSURL *image;
@property (nonatomic, strong) SGLocalMusicGroup *localAlbum;
@property (nonatomic) ReleaseKind kind;
@end
@implementation SGRDiscRecord @end

static NSString *identifier(NSData *gid, NSString *kind) {
    if (gid.length != 16) return nil;
    const uint8_t *bytes = gid.bytes;
    __uint128_t value = 0;
    for (NSUInteger i = 0; i < gid.length; i++) value = (value << 8) | bytes[i];
    unichar digits[22];
    for (NSInteger i = 21; i >= 0; i--, value /= 62) digits[i] = [SGSpotifyBase62 characterAtIndex:value % 62];
    return [NSString stringWithFormat:@"spotify:%@:%@", kind, [NSString stringWithCharacters:digits length:22]];
}

static NSDictionary *entities(NSData *data, NSUInteger kind, NSSet *wanted) {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    NSString *type = kind == ArtistV4 ? @"type.googleapis.com/spotify.metadata.Artist" : @"type.googleapis.com/spotify.metadata.Album";
    for (SGPBField *field in SGTrackFields(SGPBParse(data), 2, 2)) {
        NSArray *array = SGPBParse(field.payload);
        SGPBField *status = SGPBFirst(SGTrackMessage(array, 1), 1);
        if ((status && status.varint != 200) || SGPBFirst(array, 2).varint != kind) continue;
        for (SGPBField *entry in SGTrackFields(array, 3, 2)) {
            NSArray *item = SGPBParse(entry.payload);
            NSString *uri = SGPBText(SGPBFirst(item, 2));
            if (!uri || ![wanted containsObject:uri] || SGPBFirst(SGTrackMessage(item, 1), 1).varint != 200) continue;
            NSArray *any = SGTrackMessage(item, 3);
            if (![SGPBText(SGPBFirst(any, 1)) isEqual:type]) continue;
            NSArray *fields = SGTrackMessage(any, 2);
            if ([identifier(SGPBFirst(fields, 1).payload, kind == ArtistV4 ? @"artist" : @"album") isEqual:uri])
                result[uri] = fields;
        }
    }
    return result;
}

static NSURL *cover(NSArray *fields) {
    NSArray *images = [SGTrackFields(fields, 9, 2) arrayByAddingObjectsFromArray:SGTrackFields(SGTrackMessage(fields, 17), 1, 2)];
    NSData *selected = nil;
    for (SGPBField *entry in images) {
        NSArray *image = SGPBParse(entry.payload);
        NSData *file = SGPBFirst(image, 1).payload;
        if (file.length != 20) continue;
        uint64_t size = SGPBFirst(image, 2).varint;
        if (!selected || size == 0 || size == 2) selected = file;
        if (size == 2) break;
    }
    if (!selected) return nil;
    NSMutableString *address = [@"https://i.scdn.co/image/" mutableCopy];
    const uint8_t *bytes = selected.bytes;
    for (NSUInteger i = 0; i < selected.length; i++) [address appendFormat:@"%02x", bytes[i]];
    return [NSURL URLWithString:address];
}

static SGRDiscRecord *record(NSArray *fields, ReleaseKind group) {
    NSString *uri = identifier(SGPBFirst(fields, 1).payload, @"album");
    if (!uri) return nil;
    switch (SGPBFirst(fields, 4).varint) {
        case 0: break;
        case 1: group = Albums; break;
        case 2: case 4: group = Singles; break;
        case 3: group = Compilations; break;
        default: return nil;
    }
    SGRDiscRecord *release = [SGRDiscRecord new];
    release.uri = uri;
    release.kind = group;
    release.title = SGPBText(SGPBFirst(fields, 2));
    release.image = cover(fields);
    uint64_t year = SGPBFirst(SGTrackMessage(fields, 6), 1).varint;
    if (year && !(year & 1) && year / 2 <= 9999) release.year = @(year / 2).stringValue;
    return release;
}

static BOOL complete(SGRDiscRecord *item) {
    return item.kind && item.title.length && item.image;
}

static NSString *discError(NSError *error) {
    return error ? [NSString stringWithFormat:@"%@:%ld", error.domain, (long)error.code] : @"none";
}

@interface SGRDiscLoad : NSObject
@property (nonatomic, copy) NSString *artistName;
@property (nonatomic, strong) NSMutableDictionary<NSString *, SGRDiscRecord *> *records;
@property (nonatomic, strong) NSArray<NSString *> *order;
@property (nonatomic, strong) NSMutableArray<NSArray<NSString *> *> *batches;
@property (nonatomic) NSUInteger batch;
@property (nonatomic, copy) dispatch_block_t finished;
@end
@implementation SGRDiscLoad @end

// A group contains alternate editions of one release. Pick the displayed edition
// even when its group falls beyond the shelf's preview.
static void artistRecords(NSArray *artist, NSArray *rows, SGRDiscLoad *load, NSUInteger *groups) {
    load.artistName = SGPBText(SGPBFirst(artist, 2));
    NSMutableOrderedSet *order = [NSMutableOrderedSet orderedSetWithArray:rows];
    NSMutableDictionary *records = [NSMutableDictionary dictionary];
    NSMutableArray *optional[] = {[NSMutableArray array], [NSMutableArray array], [NSMutableArray array]};
    NSUInteger reserved[3] = {};
    for (SGPBField *group in artist) {
        if (group.wire != 2 || group.number < Albums || group.number > Compilations) continue;
        groups[group.number - Albums]++;
        SGRDiscRecord *chosen = nil;
        for (SGPBField *edition in SGTrackFields(SGPBParse(group.payload), 1, 2)) {
            SGRDiscRecord *item = record(SGPBParse(edition.payload), group.number);
            if (!item) continue;
            if ([order containsObject:item.uri]) { chosen = item; break; }
            if (!chosen || (!chosen.title.length && item.title.length)) chosen = item;
        }
        if (!chosen || records[chosen.uri]) continue;
        NSUInteger index = chosen.kind - Albums;
        if ([order containsObject:chosen.uri]) reserved[index]++;
        else if (optional[index].count < shelfLimit) [optional[index] addObject:chosen.uri];
        else continue;
        records[chosen.uri] = chosen;
    }
    for (NSUInteger position = 0; position < shelfLimit; position++)
        for (NSUInteger index = 0; index < 3; index++)
            if (position + reserved[index] < shelfLimit && position < optional[index].count)
                [order addObject:optional[index][position]];
    load.records = records;
    load.order = order.array;
    load.batches = [NSMutableArray array];
    NSMutableArray *batch = nil;
    for (NSString *uri in order) {
        if (complete(records[uri])) continue;
        if (!batch || batch.count == albumBatchSize) {
            batch = [NSMutableArray array];
            [load.batches addObject:batch];
        }
        [batch addObject:uri];
    }
}

static const CGFloat coverSide = 156, headingHeight = 48, captionHeight = 72;

// Only cards still displaying this cover retain its request. Leaving the
// shelf cancels the task when the last subscriber is reused or released.
@interface SGRDiscCoverRequest : NSObject
@property (nonatomic, strong) NSHashTable<UIImageView *> *targets;
@property (nonatomic, strong) NSURLSessionDataTask *task;
@end
@implementation SGRDiscCoverRequest
- (void)dealloc { [_task cancel]; }
@end

@interface SGRArtistDiscography () <UICollectionViewDataSource, UICollectionViewDelegate, SGRArtistReleaseTitles>
@property (nonatomic, strong) SGLocalArtistCatalog *imports;
- (SGRDiscCoverRequest *)loadCover:(NSURL *)url into:(UIImageView *)target;
@end

@interface SGRDiscCard : UICollectionViewCell
- (void)show:(SGRDiscRecord *)record shelf:(SGRArtistDiscography *)shelf;
@end

@implementation SGRDiscCard {
    UIImageView *_art;
    UILabel *_title, *_year;
    SGRDiscCoverRequest *_request;
    NSOperation *_localRequest;
    SGRDiscRecord *_record;
    NSString *_artist;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _art = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, coverSide, coverSide)];
    _art.layer.cornerCurve = kCACornerCurveContinuous;
    _art.layer.cornerRadius = SGRRadiusArtwork;
    _art.clipsToBounds = YES;
    _art.contentMode = UIViewContentModeScaleAspectFill;
    _art.backgroundColor = [UIColor.whiteColor colorWithAlphaComponent:0.1];
    SGRModeFinishCover(_art);
    _title = [UILabel new];
    _title.numberOfLines = 2;
    _title.lineBreakMode = NSLineBreakByTruncatingTail;
    _title.textColor = SGRPrimary();
    _year = [UILabel new];
    _year.textColor = SGRSecondary();
    for (UIView *part in @[_art, _title, _year]) [self.contentView addSubview:part];
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    SGRArtistAddReleaseHold(self, ^NSString *(UICollectionViewCell *cell, NSString **artist, NSString **title, NSString **name) {
        SGRDiscCard *card = (id)cell;
        if (card->_record.localAlbum) return nil;
        if (![card->_artist isEqual:SGRArtistPageArtist(SGRArtistPageOf(card), name)]) return nil;
        *artist = card->_artist;
        if (title) *title = card->_record.title;
        return card->_record.uri;
    });
    return self;
}
- (void)layoutCaption {
    _title.font = SGCategoryCappedFont(UIFontTextStyleSubheadline, UIFontWeightSemibold, UIContentSizeCategoryExtraLarge);
    _year.font = SGCategoryCappedFont(UIFontTextStyleFootnote, UIFontWeightRegular, UIContentSizeCategoryExtraLarge);
    CGFloat year = _year.text.length ? ceil(_year.font.lineHeight) : 0;
    CGFloat room = captionHeight - SGRGrid - year;
    CGFloat title = ceil([_title sizeThatFits:CGSizeMake(coverSide, CGFLOAT_MAX)].height);
    _title.frame = CGRectMake(0, coverSide + SGRGrid, coverSide, MIN(title, room));
    _year.frame = CGRectMake(0, CGRectGetMaxY(_title.frame), coverSide, year);
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (_record && ![previous.preferredContentSizeCategory isEqual:self.traitCollection.preferredContentSizeCategory])
        [self layoutCaption];
}
- (void)detachCover {
    [_localRequest cancel];
    _localRequest = nil;
    [_request.targets removeObject:_art];
    _request = nil;
}
- (void)prepareForReuse {
    [super prepareForReuse];
    [self detachCover];
    _record = nil;
    _artist = nil;
    _art.image = nil;
}
- (void)show:(SGRDiscRecord *)item shelf:(SGRArtistDiscography *)shelf {
    [self detachCover];
    _artist = shelf.artist;
    _record = item;
    _title.text = item.title;
    _year.text = item.year;
    self.accessibilityLabel = item.title;
    self.accessibilityValue = item.year;
    [self layoutCaption];
    if (item.localAlbum) {
        _art.contentMode = UIViewContentModeCenter;
        _art.image = [UIImage systemImageNamed:@"music.note"];
        __weak SGRDiscCard *weakCard = self;
        _localRequest = [shelf.imports cover:item.localAlbum pixels:(NSUInteger)ceil(coverSide * self.traitCollection.displayScale)
                                  completion:^(UIImage *image) {
            SGRDiscCard *card = weakCard;
            if (!card || card->_record != item || !image) return;
            card->_art.contentMode = UIViewContentModeScaleAspectFill;
            card->_art.image = image;
        }];
        return;
    }
    _art.contentMode = UIViewContentModeScaleAspectFill;
    _request = [shelf loadCover:item.image into:_art];
}
@end

@interface SGRDiscFlow : UICollectionViewFlowLayout @end
@implementation SGRDiscFlow
- (BOOL)flipsHorizontallyInOppositeLayoutDirection { return YES; }
@end

@implementation SGRArtistDiscography {
    dispatch_block_t _cancel;
    NSArray<SGRDiscRecord *> *_records;
    NSDictionary *_hidden;
    NSMutableDictionary<NSNumber *, NSArray<SGRDiscRecord *> *> *_sections;
    NSCache<NSURL *, UIImage *> *_covers;
    NSMapTable<NSURL *, SGRDiscCoverRequest *> *_pending;
    BOOL _linkOnly;
}
- (SGRDiscCoverRequest *)loadCover:(NSURL *)url into:(UIImageView *)target {
    target.image = [_covers objectForKey:url];
    if (target.image) return nil;
    SGRDiscCoverRequest *request = [_pending objectForKey:url];
    if (request) {
        [request.targets addObject:target];
        return request;
    }
    request = [SGRDiscCoverRequest new];
    request.targets = NSHashTable.weakObjectsHashTable;
    [request.targets addObject:target];
    [_pending setObject:request forKey:url];
    __weak SGRDiscCoverRequest *weakRequest = request;
    __weak SGRArtistDiscography *weakSelf = self;
    request.task = [NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (!weakRequest) return;
        UIImage *image = nil;
        if (!error && data.length && [response isKindOfClass:NSHTTPURLResponse.class] && ((NSHTTPURLResponse *)response).statusCode == 200) {
            UIImage *source = [UIImage imageWithData:data];
            // Keep the entire cover at up to 3x the displayed size. Small
            // sources stay at their native resolution and never upscale.
            CGFloat side = coverSide * 3;
            if (MIN(source.size.width, source.size.height) > side)
                image = [source imageByPreparingThumbnailOfSize:CGSizeMake(side, side)];
            if (!image) image = [source imageByPreparingForDisplay];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRArtistDiscography *shelf = weakSelf;
            SGRDiscCoverRequest *live = weakRequest;
            if (!shelf || !live || [shelf->_pending objectForKey:url] != live) return;
            [shelf->_pending removeObjectForKey:url];
            live.task = nil;
            if (!image) return;
            [shelf->_covers setObject:image forKey:url cost:CGImageGetBytesPerRow(image.CGImage) * CGImageGetHeight(image.CGImage)];
            for (UIImageView *view in live.targets.allObjects) {
                if ([live.targets containsObject:view]) view.image = image;
            }
        });
    }];
    [request.task resume];
    return request;
}
- (instancetype)initWithArtist:(NSString *)artist rows:(NSArray<NSString *> *)rows finished:(dispatch_block_t)finished {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _artist = [artist copy];
    _required = [NSSet setWithArray:rows];
    _sections = [NSMutableDictionary dictionary];
    _covers = [NSCache new];
    _covers.totalCostLimit = 12 * 1024 * 1024;
    _covers.countLimit = 24;
    _pending = NSMapTable.strongToWeakObjectsMapTable;
    SGRDiscLoad *load = [SGRDiscLoad new];
    load.finished = finished;
    __weak SGRArtistDiscography *weakSelf = self;
    NSData *ask = SGSpotifyExtensionRequest(@[artist], @[@(ArtistV4)]);
    _cancel = SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath, ask, ^(NSData *data, NSInteger status, NSError *error) {
        NSArray *fields = !error && status == 200 ? entities(data, ArtistV4, [NSSet setWithObject:artist])[artist] : nil;
        NSUInteger groups[3] = {}, missing = 0;
        if (fields.count) artistRecords(fields, rows, load, groups);
        for (NSArray *batch in load.batches) missing += batch.count;
        SGLog(@"artist disc: ArtistV4 status=%ld error=%@ bytes=%lu groups=%lu/%lu/%lu required=%lu selected=%lu missing=%lu",
            (long)status, discError(error), (unsigned long)data.length, (unsigned long)groups[0], (unsigned long)groups[1],
            (unsigned long)groups[2], (unsigned long)rows.count, (unsigned long)load.order.count, (unsigned long)missing);
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf hydrate:load]; });
    });
    return self;
}
- (void)hydrate:(SGRDiscLoad *)load {
    _cancel = nil;
    NSArray *batch = load.batches.firstObject;
    if (!batch) {
        NSMutableArray *items = [NSMutableArray array];
        NSMutableSet *available = [NSMutableSet set];
        NSUInteger counts[3] = {};
        for (NSString *uri in load.order) {
            SGRDiscRecord *item = load.records[uri];
            if (!complete(item)) continue;
            NSUInteger index = item.kind - Albums;
            if (counts[index] >= shelfLimit && ![_required containsObject:uri]) continue;
            counts[index]++;
            [items addObject:item];
            [available addObject:uri];
        }
        BOOL success = [_required isSubsetOfSet:available];
        _albums = success ? available : [NSSet set];
        if (success) {
            _records = items;
            __weak SGRArtistDiscography *weakShelf = self;
            dispatch_block_t finished = load.finished;
            _imports = SGLocalArtistReleases(_artist, load.artistName, [items valueForKey:@"title"], ^{
                SGRArtistDiscography *shelf = weakShelf;
                if (!shelf) return;
                NSDictionary *hidden = shelf->_hidden;
                shelf->_hidden = nil;
                if (hidden) [shelf filterHidden:hidden];
                finished();
            });
        }
        SGLog(@"artist disc: result=%@ reason=%@ required=%lu available=%lu shelves=%lu/%lu/%lu",
            success ? @"ready" : @"native", success ? @"complete" : load.order ? @"required-incomplete" : @"artist-unavailable",
            (unsigned long)_required.count, (unsigned long)available.count, (unsigned long)counts[0],
            (unsigned long)counts[1], (unsigned long)counts[2]);
        load.finished();
        return;
    }
    [load.batches removeObjectAtIndex:0];
    load.batch++;
    NSSet *required = _required;
    __weak SGRArtistDiscography *weakSelf = self;
    NSData *ask = SGSpotifyExtensionRequest(batch, @[@(AlbumV4)]);
    _cancel = SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath, ask, ^(NSData *data, NSInteger status, NSError *error) {
        NSDictionary *details = !error && status == 200 ? entities(data, AlbumV4, [NSSet setWithArray:batch]) : nil;
        NSUInteger usable = 0, missing = 0;
        for (NSString *uri in details) {
            SGRDiscRecord *item = record(details[uri], load.records[uri].kind);
            if (!complete(item)) continue;
            load.records[uri] = item;
            usable++;
        }
        for (NSString *uri in required) if (!complete(load.records[uri])) missing++;
        SGLog(@"artist disc: AlbumV4 batch=%lu requested=%lu status=%ld error=%@ bytes=%lu decoded=%lu usable=%lu requiredMissing=%lu",
            (unsigned long)load.batch, (unsigned long)batch.count, (long)status, discError(error), (unsigned long)data.length,
            (unsigned long)details.count, (unsigned long)usable, (unsigned long)missing);
        if ([error.domain isEqual:@"Retrine.SpotifyMetadata"] && error.code == 4 && batch.count > 1) {
            NSUInteger half = batch.count / 2;
            [load.batches insertObject:[batch subarrayWithRange:NSMakeRange(half, batch.count - half)] atIndex:0];
            [load.batches insertObject:[batch subarrayWithRange:NSMakeRange(0, half)] atIndex:0];
        }
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf hydrate:load]; });
    });
}
- (void)dealloc { if (_cancel) _cancel(); }
- (void)showAll {
    if (![_artist isEqual:SGRArtistPageArtist(SGRArtistPageOf(self), NULL)]) return;
    if (_activateNative && _activateNative()) return;
    SGOpenSpotifyURI([NSURL URLWithString:[_artist stringByAppendingString:@":releases"]]);
}
- (void)showImports {
    if ([_artist isEqual:SGRArtistPageArtist(SGRArtistPageOf(self), NULL)]) [_imports chooseArtist];
}
- (void)filterHidden:(NSDictionary *)hidden {
    if (!_records || [_hidden isEqual:hidden]) return;
    _hidden = [hidden copy];
    NSDictionary *titles = @{@(Albums):SGL(@"settings.pixie.category.albums", @"Albums"),
                             @(Singles):SGL(@"settings.pixie.category.singles_eps", @"Singles & EPs"),
                             @(Compilations):SGL(@"settings.pixie.category.compilations", @"Compilations")};
    for (UIView *view in self.subviews) [view removeFromSuperview];
    [_sections removeAllObjects];
    _linkOnly = NO;
    for (ReleaseKind kind = Albums; kind <= LocalAlbums; kind++) {
        NSMutableArray *items = [NSMutableArray array];
        NSString *label = titles[@(kind)];
        if (kind == LocalAlbums) {
            label = _imports.heading;
            if (!label.length) continue;
            for (SGLocalMusicGroup *album in _imports.albums) {
                SGRDiscRecord *item = [SGRDiscRecord new];
                item.kind = LocalAlbums;
                item.localAlbum = album;
                item.title = album.name;
                item.year = album.artist;
                [items addObject:item];
            }
            _linkOnly = !items.count;
        } else {
            for (SGRDiscRecord *item in _records) if (item.kind == kind && !hidden[item.uri]) [items addObject:item];
            if (!items.count) continue;
        }
        _sections[@(kind)] = items;
        UIButtonConfiguration *config = UIButtonConfiguration.plainButtonConfiguration;
        config.baseForegroundColor = SGRPrimary();
        config.image = [UIImage systemImageNamed:@"chevron.forward"];
        config.imagePlacement = NSDirectionalRectEdgeTrailing;
        config.imagePadding = SGRGrid / 2;
        config.contentInsets = NSDirectionalEdgeInsetsMake(0, SGRSideMargin, 0, SGRSideMargin);
        config.attributedTitle = [[NSAttributedString alloc] initWithString:label
            attributes:@{NSFontAttributeName:[UIFont boldSystemFontOfSize:20]}];
        UIButton *heading = [UIButton buttonWithConfiguration:config primaryAction:nil];
        heading.isAccessibilityElement = YES;
        heading.accessibilityLabel = label;
        heading.accessibilityTraits = UIAccessibilityTraitButton | UIAccessibilityTraitHeader;
        heading.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
        [heading addTarget:self action:kind == LocalAlbums ? @selector(showImports) : @selector(showAll)
          forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:heading];
        if (!items.count) continue;
        SGRDiscFlow *flow = [SGRDiscFlow new];
        flow.scrollDirection = UICollectionViewScrollDirectionHorizontal;
        flow.itemSize = CGSizeMake(coverSide, coverSide + captionHeight);
        flow.minimumLineSpacing = SGRGrid * 1.5;
        flow.sectionInset = UIEdgeInsetsMake(0, SGRSideMargin, 0, SGRSideMargin);
        UICollectionView *shelf = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:flow];
        shelf.tag = kind;
        shelf.backgroundColor = UIColor.clearColor;
        shelf.showsHorizontalScrollIndicator = NO;
        shelf.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        [shelf registerClass:SGRDiscCard.class forCellWithReuseIdentifier:@"release"];
        shelf.dataSource = self;
        shelf.delegate = self;
        [self addSubview:shelf];
    }
    [self setNeedsLayout];
}
- (NSArray *)sgr_releaseTitles { return [_records valueForKey:@"title"]; }
- (CGFloat)height {
    return _sections.count * (headingHeight + coverSide + captionHeight) - (_linkOnly ? coverSide + captionHeight : 0);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat y = 0;
    for (UIView *part in self.subviews) {
        if (part.semanticContentAttribute != self.semanticContentAttribute) part.semanticContentAttribute = self.semanticContentAttribute;
        CGFloat height = [part isKindOfClass:UIButton.class] ? headingHeight : coverSide + captionHeight;
        CGRect frame = CGRectMake(0, y, self.bounds.size.width, height);
        if (!CGRectEqualToRect(part.frame, frame)) part.frame = frame;
        y += height;
    }
}
- (NSInteger)collectionView:(UICollectionView *)list numberOfItemsInSection:(NSInteger)section {
    return _sections[@(list.tag)].count;
}
- (UICollectionViewCell *)collectionView:(UICollectionView *)list cellForItemAtIndexPath:(NSIndexPath *)path {
    SGRDiscCard *cell = [list dequeueReusableCellWithReuseIdentifier:@"release" forIndexPath:path];
    [cell show:_sections[@(list.tag)][path.item] shelf:self];
    return cell;
}
- (void)collectionView:(UICollectionView *)list didSelectItemAtIndexPath:(NSIndexPath *)path {
    [list deselectItemAtIndexPath:path animated:NO];
    if (![_artist isEqual:SGRArtistPageArtist(SGRArtistPageOf(self), NULL)]) return;
    if (list.superview != self || path.item >= _sections[@(list.tag)].count) return;
    SGRDiscRecord *item = _sections[@(list.tag)][path.item];
    if (item.localAlbum) [_imports openAlbum:item.localAlbum];
    else SGOpenSpotifyURI([NSURL URLWithString:item.uri]);
}
@end
