// Settings and the player use the same paging, tap targets, motion and
// accessibility. This controller only owns the lifetime of a proposed change.
@interface SGVisualChoiceController : UIViewController <SGStandaloneSettingsPage>
@property (nonatomic, strong) SGModRow *row;
@property (nonatomic, copy) NSString *choiceKey;
@property (nonatomic, copy) NSArray<NSString *> *names;
@property (nonatomic) NSInteger savedIndex, initialIndex;
@property (nonatomic, copy) dispatch_block_t afterSet;
@end

@implementation SGVisualChoiceController {
    BOOL _finished;
}

- (void)loadView {
    SGVisualGallery<UIView *> *gallery = [[SGVisualGallery alloc] initWithFrame:CGRectZero title:self.title names:_names];
    gallery.accessibilityIdentifier = @"spotifix.settings.gallery";
    gallery.savedIndex = _savedIndex;
    gallery.notes = _row.choiceNotes;
    gallery.selectedIndex = _initialIndex;
    gallery.makePreview = _row.visualPreview;
    __weak typeof(self) weakSelf = self;
    gallery.onBack = ^{ [weakSelf finish:NSNotFound]; };
    gallery.onSet = ^(NSInteger index) { [weakSelf finish:index]; };
    self.view = gallery;
    [self updateMotion];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[UIAccessibilityReduceMotionStatusDidChangeNotification,
                             NSProcessInfoPowerStateDidChangeNotification, NSProcessInfoThermalStateDidChangeNotification])
        [center addObserver:self selector:@selector(motionChanged:) name:name object:nil];
}

- (void)motionChanged:(NSNotification *)note {
    if (NSThread.isMainThread) [self updateMotion];
    else dispatch_async(dispatch_get_main_queue(), ^{ [self updateMotion]; });
}

- (void)updateMotion {
    NSProcessInfo *info = NSProcessInfo.processInfo;
    SGVisualGallery *gallery = (id)self.viewIfLoaded;
    gallery.motionEnabled = !UIAccessibilityIsReduceMotionEnabled() && !info.lowPowerModeEnabled &&
        info.thermalState < NSProcessInfoThermalStateSerious && (!_row.previewMotion || _row.previewMotion());
}

- (void)finish:(NSInteger)index {
    if (_finished) return;
    _finished = YES;
    SGModRow *row = _row;
    dispatch_block_t completion = nil;
    if (index >= 0 && (NSUInteger)index < _names.count) {
        SGMarkFeatureSeen(row.markedNewAs);
        if (_choiceKey) {
            // List choices store the key before notifying the owner. Its
            // viewWillAppear must already see any new dependent rows.
            SGSetInt(_choiceKey, index);
            if (row.chosen) row.chosen(index);
        } else {
            // Menu callbacks can present their own UI (e.g. Choose Photo).
            // Release this presentation before handing back the choice.
            dispatch_block_t refresh = _afterSet;
            completion = ^{
                if (row.chosen) row.chosen(index);
                if (refresh) refresh();
            };
        }
    }
    if (self.presentingViewController) [self dismissViewControllerAnimated:YES completion:completion];
    else if (completion) completion();
}

- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }
@end

static SGVisualChoiceController *visualChoicePage(SGModRow *row, NSArray<NSString *> *names, NSString *key,
                                                   NSInteger saved, NSInteger initial) {
    if (!row.visualPreview || !names.count) return nil;
    SGVisualChoiceController *page = [SGVisualChoiceController new];
    page.title = row.title;
    page.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    page.modalPresentationStyle = UIModalPresentationFullScreen;
    if (UIAccessibilityIsReduceMotionEnabled()) page.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    page.row = row;
    page.names = names;
    page.choiceKey = key;
    page.savedIndex = saved;
    page.initialIndex = (NSUInteger)initial < names.count ? initial : (NSUInteger)saved < names.count ? saved : 0;
    return page;
}

UIViewController *SGVisualChoicePage(SGModRow *row, NSInteger initialIndex) {
    NSString *value = row.value ? row.value() : nil;
    NSInteger saved = value ? (NSInteger)[row.menu indexOfObject:value] : NSNotFound;
    return visualChoicePage(row, row.menu, nil, saved, initialIndex);
}
