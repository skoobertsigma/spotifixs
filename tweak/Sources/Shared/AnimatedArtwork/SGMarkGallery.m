#import "SGMarks.h"
#import "Settings/SGPageStyle.h"
#import "SGArtistLogoMedia.h"
#import "Core/SGCore.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static NSString *cancelTitle(void) { return SGL(@"common.cancel", @"Cancel"); }
static NSString *approveTitle(void) { return SGL(@"marks.approve", @"Approve artwork"); }
static UILabel *hint(NSString *value) {
    UILabel *label = [UILabel new];
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    label.textColor = UIColor.secondaryLabelColor;
    label.numberOfLines = 0;
    label.text = value;
    return label;
}

@interface SGInkReview : UIViewController
@property (nonatomic, strong) UIImage *photo;
@property (nonatomic, copy) void (^approve)(UIImage *);
@end
@implementation SGInkReview {
    UIImageView *_input, *_output;
    UIView *_rect, *_dot;
    UISlider *_tolerance;
    CGPoint _sample, _start;
    CGRect _crop;
    NSUInteger _ticket;
    UILabel *_status;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SGL(@"marks.review", @"Review autograph");
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    _input = [[UIImageView alloc] initWithImage:_photo];
    _input.contentMode = UIViewContentModeScaleAspectFit;
    _input.userInteractionEnabled = YES;
    [_input addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(sample:)]];
    [_input addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(crop:)]];
    _output = [UIImageView new];
    _output.contentMode = UIViewContentModeScaleAspectFit;
    _output.backgroundColor = UIColor.blackColor;
    _tolerance = [UISlider new];
    _tolerance.minimumValue = 8; _tolerance.maximumValue = 140; _tolerance.value = 58;
    _tolerance.accessibilityLabel = SGL(@"marks.tolerance", @"Ink colour tolerance");
    [_tolerance addTarget:self action:@selector(process) forControlEvents:UIControlEventValueChanged];
    _rect = [UIView new]; _dot = [[UIView alloc] initWithFrame:CGRectMake(0,0,14,14)];
    _dot.layer.cornerRadius = 7;
    for (UIView *v in @[_rect,_dot]) {
        v.layer.borderWidth = 2; v.layer.borderColor = UIColor.systemYellowColor.CGColor;
        v.userInteractionEnabled = NO; v.hidden = YES; [_input addSubview:v];
    }
    _status = hint(SGL(@"marks.sample", @"Drag around the signature, then tap the ink. Adjust the slider to remove noise. Approve only if the strokes match the photograph."));
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[_input,_status,_tolerance,_output]];
    stack.axis = UILayoutConstraintAxisVertical; stack.spacing = 10;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [_input setContentCompressionResistancePriority:200 forAxis:UILayoutConstraintAxisVertical];
    [_output setContentCompressionResistancePriority:200 forAxis:UILayoutConstraintAxisVertical];
    [NSLayoutConstraint activateConstraints:@[[stack.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [stack.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [stack.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-12],
        [_output.heightAnchor constraintEqualToAnchor:stack.heightAnchor multiplier:.22]]];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:approveTitle()
        style:UIBarButtonItemStyleDone target:self action:@selector(approveResult)];
    self.navigationItem.rightBarButtonItem.enabled = NO;
    if (SGEnabled(SGMarkBackground)) {
        SGArtistLogoPerformMedia(^{
            CGRect area; CGPoint sample;
            if (!SGMarkSample(self.photo,&area,&sample)) return;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (self->_ticket || !self->_rect.hidden) return;
                self->_crop = area; self->_sample = sample;
                self->_rect.hidden = self->_dot.hidden = NO;
                [self.view setNeedsLayout];
                [self process];
            });
        });
    }
}
- (CGRect)photoBounds {
    CGSize bounds = _input.bounds.size, p = _photo.size;
    CGFloat fit = MIN(bounds.width/p.width,bounds.height/p.height);
    return CGRectMake((bounds.width-p.width*fit)/2,(bounds.height-p.height*fit)/2,p.width*fit,p.height*fit);
}
- (CGPoint)point:(UIGestureRecognizer *)gesture {
    CGPoint at = [gesture locationInView:_input];
    CGRect b = [self photoBounds];
    return CGPointMake(MAX(0,MIN(.9999,(at.x-b.origin.x)/b.size.width)), MAX(0,MIN(.9999,(at.y-b.origin.y)/b.size.height)));
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect b = [self photoBounds];
    _rect.frame = CGRectMake(b.origin.x+_crop.origin.x*b.size.width,b.origin.y+_crop.origin.y*b.size.height,
        _crop.size.width*b.size.width,_crop.size.height*b.size.height);
    _dot.center = CGPointMake(b.origin.x+_sample.x*b.size.width,b.origin.y+_sample.y*b.size.height);
}
- (void)crop:(UIPanGestureRecognizer *)g {
    CGPoint pt = [self point:g];
    if (g.state == UIGestureRecognizerStateBegan) {
        _start = pt; _dot.hidden = YES; _rect.hidden = NO;
        _ticket++; _output.image = nil; self.navigationItem.rightBarButtonItem.enabled = NO;
    }
    _crop = CGRectMake(MIN(pt.x,_start.x),MIN(pt.y,_start.y),fabs(pt.x-_start.x),fabs(pt.y-_start.y));
    [self.view setNeedsLayout];
}
- (void)sample:(UITapGestureRecognizer *)g {
    CGPoint pt = [self point:g];
    if (!CGRectContainsPoint(_crop,pt)) return;
    _sample = pt; _dot.hidden = NO;
    [self.view setNeedsLayout]; [self process];
}
- (void)process {
    if (_dot.hidden) return;
    self.navigationItem.rightBarButtonItem.enabled = NO;
    NSUInteger ticket = ++_ticket;
    CGFloat threshold = _tolerance.value;
    CGRect crop = _crop; CGPoint sample = _sample; UIImage *photo = _photo;
    __weak typeof(self) weak = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC),dispatch_get_main_queue(), ^{
        SGInkReview *page = weak;
        if (!page || ticket != page->_ticket) return;
        SGArtistLogoPerformMedia(^{
            UIImage *image = SGMarkExtract(photo,crop,sample,threshold);
            dispatch_async(dispatch_get_main_queue(), ^{
                SGInkReview *live = weak;
                if (!live || ticket != live->_ticket) return;
                live->_output.image = image;
                live.navigationItem.rightBarButtonItem.enabled = image != nil;
                live->_status.text = image ? SGL(@"marks.inspect", @"Check every stroke before approving. Tap another ink pixel or adjust the tolerance to refine.") :
                    SGL(@"marks.no_ink", @"No clear strokes. Narrow the selection or sample another point.");
            });
        });
    });
}
- (void)approveResult {
    UIImage *ink = _output.image;
    UINavigationController *nav = self.navigationController;
    [nav popViewControllerAnimated:NO];
    if (ink) self.approve(ink);
}
@end

@interface SGMarkGallery : UITableViewController <UIDocumentPickerDelegate>
@property (nonatomic, strong) SGArtistLogoEdit *edit;
@property (nonatomic, copy) NSString *name;
@end
@implementation SGMarkGallery {
    NSArray *_remote, *_local, *_photos;
    NSDictionary *_pin;
    BOOL _busy, _photo, _partial;
    NSUInteger _request;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = _name;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh
        target:self action:@selector(refresh)];
    [self reload:NO];
}
- (void)refresh { [self reload:YES]; }
- (void)readLocal {
    dispatch_async(SGMarkQueue(), ^{
        NSDictionary *pin = SGMarkChoice(self.edit.artistURI,self.edit.revisionID);
        NSArray *local = SGMarkLocal(self.edit.artistURI);
        NSArray *photos = SGEnabled(SGMarkSignatures) ? SGMarkPhotoReferences(self.edit.artistURI) : @[];
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_pin = pin; self->_local = local; self->_photos = photos;
            [self.tableView reloadData];
        });
    });
}
- (void)reload:(BOOL)refresh {
    [self readLocal];
    _busy = YES;
    NSUInteger ticket = ++_request;
    [self.tableView reloadData];
    __weak typeof(self) weak = self;
    SGMarkLookup(_edit.artistURI,_name,YES,refresh,^(NSArray *rows, BOOL complete) {
        SGMarkGallery *page = weak;
        if (!page || ticket != page->_request) return;
        page->_remote = [rows filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *row, NSDictionary *bindings) {
            return !row[@"id"];
        }]];
        page->_partial = !complete; page->_busy = NO;
        [page.tableView reloadData];
        [page readLocal];
        if (refresh) SGMarkNotify(page.edit.artistURI);
    });
}
- (void)failed {
    SGPresentInformation(self,self.name,SGL(@"marks.failed", @"Couldn’t save this choice. Reopen the artist and check available storage."));
}
- (void)pin:(NSDictionary *)row {
    SGArtistLogoEdit *edit = self.edit;
    dispatch_async(SGMarkQueue(), ^{
        BOOL ok = !edit.superseded && SGMarkPin(edit.artistURI,edit.revisionID,row);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!ok) { [self failed]; return; }
            SGMarkNotify(edit.artistURI);
            self->_pin = row; [self.tableView reloadData];
        });
    });
}
- (void)update:(NSDictionary *)row remove:(BOOL)remove {
    dispatch_async(SGMarkQueue(), ^{
        BOOL ok = !self.edit.superseded && SGMarkUpdateLocal(self.edit.artistURI,row,remove);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!ok) { [self failed]; return; }
            [self readLocal]; SGMarkNotify(self.edit.artistURI);
        });
    });
}
- (void)reset {
    // A studio revision can be expensive to recreate. Suppress only this
    // revision, so a later edit or import still takes priority automatically.
    [self pin:_edit.revisionID ? @{@"automatic":@YES} : nil];
}
- (NSDictionary *)selected {
    if (!SGEnabled(SGMarkLogos)) return nil;
    if (_pin[@"provider"]) return _pin;
    if (_edit.revisionID && ![_pin[@"automatic"] boolValue]) return @{@"provider":@"custom"};
    NSArray *rows = [_remote arrayByAddingObjectsFromArray:_local ?: @[]] ?: _local;
    for (NSString *key in SGMarkOrder()) {
        if (([key isEqual:@"signature"] || [key isEqual:@"extract"]) && !SGEnabled(SGMarkSignatures)) continue;
        if ([key isEqual:@"community"] && !SGEnabled(SGMarkCommunity)) continue;
        NSDictionary *best = nil;
        for (NSDictionary *row in rows) {
            if (![row[@"provider"] isEqual:key] && !([key isEqual:@"community"] && [row[@"provider"] isEqual:@"bundle"])) continue;
            if (row[@"id"] && (![row[@"approved"] boolValue] || [row[@"reported"] boolValue])) continue;
            if (!best || ([best[@"provider"] isEqual:@"bundle"] && row[@"id"]) ||
                ([row[@"vote"] boolValue] && ![best[@"vote"] boolValue])) best = row;
        }
        if (best) return best;
    }
    return nil;
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 4; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? (_edit.revisionID ? 4 : 3) : section == 1 ? _remote.count : section == 2 ? _local.count : 2 + _photos.count;
}
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return SGMarkLabel([self selected][@"provider"] ?: @"name");
    if (section == 1) return _busy ? SGL(@"marks.checking", @"Finding artwork…") :
        _remote.count ? SGL(@"marks.available", @"Available artwork") : SGL(@"marks.empty", @"No verified artwork found");
    if (section == 2 && _local.count) return SGMarkLabel(@"community");
    return nil;
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (section == 1) return _partial ? SGL(@"marks.partial", @"Some providers were unavailable. Pull up the artist later or tap Refresh.") :
        SGL(@"marks.tune", @"Tap artwork to select it, change its size, position or colour, and see its source.");
    if (section == 3) return SGL(@"marks.rights", @"Use only files you have permission to use. Contributions, votes and reports stay on this device. Signed photos are processed locally and discarded.");
    return nil;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    UIListContentConfiguration *config = cell.defaultContentConfiguration;
    NSInteger i = path.row;
    NSDictionary *selected = [self selected];
    if (path.section == 0) {
        config.text = @[SGL(@"marks.auto", @"Reset to automatic selection"),SGL(@"marks.text", @"Restore artist name"),
            SGL(@"marks.use_signature", @"Use artist signature"),SGMarkLabel(@"custom")][i];
        if ((i==0 && !_pin[@"provider"] && (!_edit.revisionID || [_pin[@"automatic"] boolValue])) ||
            (i==1 && [selected[@"provider"] isEqual:@"name"]) || (i==3 && [selected[@"provider"] isEqual:@"custom"]))
            cell.accessoryType = UITableViewCellAccessoryCheckmark;
    } else if (path.section == 3) {
        if (i>=2) {
            config.text = SGL(@"marks.review", @"Review autograph");
            config.secondaryText = _photos[i-2][@"source"];
        } else config.text = i ? SGL(@"marks.photo", @"Extract from an authorised photograph") : SGL(@"marks.add", @"Add transparent PNG or SVG");
    } else {
        NSDictionary *row = path.section == 1 ? _remote[i] : _local[i];
        config.image = row[@"image"]; config.imageProperties.maximumSize = CGSizeMake(86,58);
        config.imageProperties.reservedLayoutSize = CGSizeMake(90,62);
        config.imageProperties.tintColor = UIColor.labelColor;
        if ([row[@"provider"] isEqual:@"signature"]) config.image = [config.image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        config.text = SGMarkLabel(row[@"provider"]);
        config.secondaryText = [row[@"reported"] boolValue] ? SGL(@"marks.reported", @"Reported · Hidden") :
            row[@"id"] && ![row[@"approved"] boolValue] ? SGL(@"marks.pending", @"Awaiting review") :
            [row[@"vote"] boolValue] ? SGL(@"marks.voted", @"Upvoted") : row[@"credit"] ?: row[@"source"];
        if ([row[@"id"] isEqual:selected[@"id"]] || [row[@"url"] isEqual:selected[@"url"]] ||
            ([row[@"provider"] isEqual:@"bundle"] && [selected[@"provider"] isEqual:@"bundle"])) cell.accessoryType = UITableViewCellAccessoryCheckmark;
    }
    cell.contentConfiguration = config;
    return cell;
}
- (void)options:(NSDictionary *)row cell:(UITableViewCell *)cell {
    NSMutableDictionary *choice = row.mutableCopy;
    if ([row[@"id"] isEqual:_pin[@"id"]] || [row[@"url"] isEqual:_pin[@"url"]] ||
        ([row[@"provider"] isEqual:@"bundle"] && [_pin[@"provider"] isEqual:@"bundle"])) [choice addEntriesFromDictionary:_pin];
    NSMutableArray *credits = [NSMutableArray array];
    for (NSString *k in @[@"credit",@"license",@"source",@"licenseURL"]) if ([row[k] length]) [credits addObject:row[k]];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:SGMarkLabel(row[@"provider"])
        message:[credits componentsJoinedByString:@"\n"] preferredStyle:UIAlertControllerStyleActionSheet];
    void (^action)(NSString *,dispatch_block_t) = ^(NSString *title, dispatch_block_t block) {
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){ block(); }]];
    };
    if (!row[@"id"] || ([row[@"approved"] boolValue] && ![row[@"reported"] boolValue])) {
        action(SGL(@"marks.use", @"Use this artwork"), ^{ [self pin:choice]; });
        if (![row[@"provider"] isEqual:@"audio"]) {
            NSArray *colors = @[SGL(@"marks.contrast", @"Automatic contrast"),SGL(@"marks.original", @"Show original colours"),SGL(@"marks.white", @"Force white artwork")];
            for (NSInteger i=0; i<3; i++) action(colors[i], ^{ choice[@"color"]=@(i); [self pin:choice]; });
        }
        NSArray *titles = @[SGL(@"marks.larger", @"Larger"), SGL(@"marks.smaller", @"Smaller"),
            SGL(@"marks.up", @"Move up"), SGL(@"marks.down", @"Move down")];
        for (NSInteger i=0; i<4; i++) action(titles[i], ^{
            NSInteger size = [choice[@"size"] ?: @(SGInt(SGMarkSize,100)) integerValue];
            NSInteger offset = [choice[@"offset"] integerValue];
            if (i<2) choice[@"size"]=@(MAX(50,MIN(140,size+(i ? -10 : 10))));
            else choice[@"offset"]=@(MAX(-24,MIN(24,offset+(i==2 ? -4 : 4))));
            [self pin:choice];
        });
    }
    if (row[@"id"]) {
        NSMutableDictionary *local = row.mutableCopy;
        if (![row[@"approved"] boolValue] || [row[@"reported"] boolValue]) {
            action(approveTitle(), ^{ local[@"approved"]=@YES; local[@"reported"]=@NO; [self update:local remove:NO]; });
        } else {
            action([row[@"vote"] boolValue] ? SGL(@"marks.unvote", @"Remove upvote") : SGL(@"marks.vote", @"Upvote"), ^{
                local[@"vote"]=@(![row[@"vote"] boolValue]); [self update:local remove:NO];
            });
            action(SGL(@"marks.report", @"Report and hide"), ^{ local[@"reported"]=@YES; [self update:local remove:NO]; });
        }
        [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"common.remove", @"Remove") style:UIAlertActionStyleDestructive
            handler:^(UIAlertAction *a){ [self update:row remove:YES]; }]];
    }
    if ([row[@"source"] hasPrefix:@"https://"]) {
        action(SGL(@"marks.source", @"Open source"), ^{ SGOpenURL(row[@"source"]); });
    }
    [sheet addAction:[UIAlertAction actionWithTitle:cancelTitle() style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = cell;
    sheet.popoverPresentationController.sourceRect = cell.bounds;
    SGPresentDark(sheet);
    [self presentViewController:sheet animated:YES completion:nil];
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (path.section == 0) {
        if (path.row == 0) { [self reset]; return; }
        if (path.row == 3) { [self pin:nil]; return; }
        if (path.row == 1) { [self pin:@{@"provider":@"name"}]; return; }
        for (NSDictionary *row in [_remote ?: @[] arrayByAddingObjectsFromArray:_local ?: @[]]) {
            if ([row[@"provider"] isEqual:@"signature"] || ([row[@"provider"] isEqual:@"extract"] &&
                [row[@"approved"] boolValue] && ![row[@"reported"] boolValue])) { [self pin:row]; return; }
        }
        SGPresentInformation(self,_name,_busy ? SGL(@"marks.checking", @"Finding artwork…") :
            SGL(@"marks.no_signature", @"No verified signature available. Check Artist Artwork settings or import an authorised file."));
    } else if (path.section == 3) {
        if (path.row>=2) {
            NSDictionary *ref = _photos[path.row-2];
            dispatch_async(SGMarkQueue(), ^{
                SGMarkGET([NSURL URLWithString:ref[@"photoURL"]],nil,^(NSData *data,NSInteger status){
                    UIImage *photo = SGMarkDecode(data,YES,NULL);
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (self.navigationController.topViewController != self || self.presentedViewController) return;
                        if (!photo) {
                            SGPresentInformation(self,self.name,SGL(@"settings.artist.logo.image_error", @"Couldn’t open this image. Try again or choose another image."));
                            return;
                        }
                        SGInkReview *page = [SGInkReview new]; page.photo = photo;
                        page.approve = ^(UIImage *ink) {
                            [self update:@{@"id":NSUUID.UUID.UUIDString, @"provider":@"extract", @"approved":@YES,
                                @"vote":@NO, @"source":ref[@"source"], @"license":ref[@"license"], @"image":ink} remove:NO];
                        };
                        [self.navigationController pushViewController:page animated:YES];
                    });
                });
            });
            return;
        }
        _photo = path.row == 1;
        NSArray *types = _photo ? @[UTTypeJPEG,UTTypePNG,UTTypeHEIC] : @[UTTypePNG,UTTypeSVG];
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:types asCopy:NO];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    } else [self options:path.section == 1 ? _remote[path.row] : _local[path.row] cell:[table cellForRowAtIndexPath:path]];
}
- (void)contribute:(UIImage *)image extracted:(BOOL)extracted {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"marks.credit", @"Source or credit (optional)")
        message:_name preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:nil];
    __weak UIAlertController *weak = alert;
    [alert addAction:[UIAlertAction actionWithTitle:cancelTitle() style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.save", @"Save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
        NSString *source = weak.textFields.firstObject.text ?: @"";
        [self update:@{@"provider":extracted ? @"extract" : @"community", @"image":image, @"id":NSUUID.UUID.UUIDString,
            @"approved":@(extracted), @"vote":@NO, @"source":[source substringToIndex:MIN(300,source.length)]} remove:NO];
    }]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    BOOL photo = _photo;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
        NSURL *copy = SGArtistLogoCopyScopedFile(urls.firstObject,[NSProgress progressWithTotalUnitCount:1],nil);
        NSData *data = copy ? [NSData dataWithContentsOfURL:copy] : nil;
        if (copy) [NSFileManager.defaultManager removeItemAtURL:copy error:nil];
        dispatch_async(SGMarkQueue(), ^{
            void (^ready)(UIImage *) = ^(UIImage *image) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (!self.viewIfLoaded.window) return;
                    if (!image) { SGPresentInformation(self,self.name,SGL(@"marks.invalid", @"Unsupported or empty image. Use a transparent PNG, a static SVG, or a clear signed photo.")); return; }
                    if (!photo) { [self contribute:image extracted:NO]; return; }
                    SGInkReview *page = [SGInkReview new]; page.photo = image;
                    page.approve = ^(UIImage *ink) { [self contribute:ink extracted:YES]; };
                    [self.navigationController pushViewController:page animated:YES];
                });
            };
            if (photo) ready(SGMarkDecode(data,YES,NULL));
            else SGMarkReadUpload(data,ready);
        });
    });
}
@end

void SGMarkShowGallery(UIViewController *owner, SGArtistLogoEdit *edit, NSString *name) {
    if (!edit || edit.superseded) return;
    SGMarkGallery *gallery = [[SGMarkGallery alloc] initWithStyle:UITableViewStyleInsetGrouped];
    gallery.edit = edit; gallery.name = name;
    if (owner.navigationController.topViewController == owner && owner.navigationController.presentingViewController)
        [owner.navigationController pushViewController:gallery animated:YES];
    else {
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:gallery];
        SGPresentDark(nav);
        [owner presentViewController:nav animated:YES completion:nil];
    }
}
