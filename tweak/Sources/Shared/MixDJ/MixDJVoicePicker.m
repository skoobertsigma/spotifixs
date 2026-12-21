// MixDJVoicePicker.h says what the list is.
#import "Core/SGCore.h"
#import "Core/SGGlass.h"
#import "Core/SGBrand.h"
#import "Settings/SGPageStyle.h"
#import "MixDJVoicePicker.h"
#import "MixDJVoice.h"
#import <objc/message.h>

// How long a tapped row waits for its sample to start before it lets go (an ElevenLabs sample comes over the network).
static const NSTimeInterval kSampleWait = 12;

@interface SGMixDJVoicePicker : UITableViewController
@property (nonatomic, copy) NSString *note, *current;
@property (nonatomic, copy) NSArray<NSDictionary *> *sections;
@property (nonatomic, copy) void (^chose)(NSString *identifier);
// The row whose sample was asked for, and whether the DJ has started saying it; nil once it is over.
@property (nonatomic, copy) NSString *sampling;
@property (nonatomic) BOOL sampleHeard;
@property (nonatomic) NSUInteger sampleGeneration;
@end

@implementation SGMixDJVoicePicker

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SGL(@"settings.mixdj.voice", @"Voice");
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self
                                                                                           action:@selector(done)];
    // The check against the voice chosen is the listener's choice, so in their accent.
    self.tableView.tintColor = SGAccentMark() ?: SGBrandLilac();
    [self.tableView registerClass:UITableViewCell.class forCellReuseIdentifier:@"voice"];
    // Posted on main (MixDJVoice.h).
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(speakingChanged) name:SGMixDJSpeakingNotification object:nil];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)done {
    [self dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - loading

// In place of the rows: a spinner over `text` while the list loads, or `text` alone once it could not.
- (void)showPlaceholder:(NSString *)text spinning:(BOOL)spinning {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [UIFont systemFontOfSize:15];
    label.textColor = UIColor.secondaryLabelColor;
    label.textAlignment = NSTextAlignmentCenter;
    label.numberOfLines = 0;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[label]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 12;
    if (spinning) {
        UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        [spinner startAnimating];
        [stack insertArrangedSubview:spinner atIndex:0];
    }
    UIView *holder = [UIView new];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [holder addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.centerXAnchor constraintEqualToAnchor:holder.centerXAnchor],
        [stack.topAnchor constraintEqualToAnchor:holder.safeAreaLayoutGuide.topAnchor constant:72],
        [stack.widthAnchor constraintLessThanOrEqualToAnchor:holder.widthAnchor constant:-64],
    ]];
    self.tableView.backgroundView = holder;
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, label);
}

- (void)fillWithNote:(NSString *)note sections:(NSArray<NSDictionary *> *)sections current:(NSString *)current chose:(void (^)(NSString *))chose {
    self.note = note;
    self.sections = sections;
    self.current = current;
    self.chose = chose;
    self.tableView.backgroundView = nil;
    if (!self.isViewLoaded || !self.tableView.window) {
        [self.tableView reloadData];
        return;
    }
    [UIView transitionWithView:self.tableView duration:0.2 options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction
                    animations:^{ [self.tableView reloadData]; } completion:nil];
}

#pragma mark - the list

- (NSArray<NSDictionary *> *)itemsIn:(NSInteger)section {
    id items = self.sections[section][@"items"];
    return [items isKindOfClass:NSArray.class] ? items : @[];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.sections.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return [self itemsIn:section].count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    NSString *title = self.sections[section][@"title"];
    return title.length ? title : nil;
}

// A section's title as it is written ("On this iPhone"), not in the capitals a grouped list sets its headers in.
- (void)tableView:(UITableView *)tableView willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section {
    if (![view isKindOfClass:UITableViewHeaderFooterView.class]) return;
    UITableViewHeaderFooterView *header = (UITableViewHeaderFooterView *)view;
    UIListContentConfiguration *content = [header defaultContentConfiguration];
    content.text = [self tableView:tableView titleForHeaderInSection:section];
    content.textProperties.transform = UIListContentTextTransformNone;
    header.contentConfiguration = content;
}

// The note goes under the first section, which is Automatic's.
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return section == 0 ? self.note : nil;
}

static BOOL sameID(NSString *a, NSString *b) {
    return (!a.length && !b.length) || [a isEqualToString:b];
}

// A sound wave that ripples (iOS 17 and later; still before) while the row's sample plays.
static UIImageView *playingMark(UIColor *tint) {
    UIImageView *wave = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"speaker.wave.2.fill"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold]]];
    wave.tintColor = tint;
    [wave sizeToFit];
    if (@available(iOS 17.0, *)) {
        // Asked for by name, so this builds against SDKs from before 17.
        Class variable = NSClassFromString(@"NSSymbolVariableColorEffect");
        SEL effect = NSSelectorFromString(@"effect"), iterative = NSSelectorFromString(@"effectWithIterative"),
            add = NSSelectorFromString(@"addSymbolEffect:");
        if ([variable respondsToSelector:effect] && [wave respondsToSelector:add]) {
            id made = ((id (*)(id, SEL))objc_msgSend)(variable, effect);
            if ([made respondsToSelector:iterative]) made = ((id (*)(id, SEL))objc_msgSend)(made, iterative);
            if (made) ((void (*)(id, SEL, id))objc_msgSend)(wave, add, made);
        }
    }
    return wave;
}

- (void)dressCell:(UITableViewCell *)cell item:(NSDictionary *)item {
    BOOL chosen = sameID(item[@"id"], self.current);
    BOOL sampling = self.sampling && sameID(item[@"id"], self.sampling);
    if (sampling && self.sampleHeard) {
        cell.accessoryView = playingMark(self.tableView.tintColor);
    } else if (sampling) {
        UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        [spinner startAnimating];
        cell.accessoryView = spinner;
    } else {
        cell.accessoryView = nil;
    }
    cell.accessoryType = chosen ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    cell.accessibilityTraits = chosen ? UIAccessibilityTraitSelected : UIAccessibilityTraitNone;
    cell.accessibilityValue = sampling ? (self.sampleHeard ? @"Playing sample" : @"Loading sample") : nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"voice" forIndexPath:path];
    NSDictionary *item = [self itemsIn:path.section][path.row];
    UIListContentConfiguration *content = UIListContentConfiguration.subtitleCellConfiguration;
    content.text = item[@"name"];
    content.textProperties.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    content.textProperties.numberOfLines = 0;
    content.secondaryText = [item[@"detail"] length] ? item[@"detail"] : nil;
    content.secondaryTextProperties.font = [UIFont systemFontOfSize:14];
    content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
    content.secondaryTextProperties.numberOfLines = 0;
    content.textToSecondaryTextVerticalPadding = 3;
    cell.contentConfiguration = content;
    [self dressCell:cell item:item];
    cell.accessibilityHint = SGL(@"settings.mixdj.preview", @"Chooses this voice and plays a sample.");
    return cell;
}

- (void)redressVisibleRows {
    for (UITableViewCell *cell in self.tableView.visibleCells) {
        NSIndexPath *at = [self.tableView indexPathForCell:cell];
        if (at) [self dressCell:cell item:[self itemsIn:at.section][at.row]];
    }
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    NSDictionary *item = [self itemsIn:path.section][path.row];
    self.current = item[@"id"];
    [[UISelectionFeedbackGenerator new] selectionChanged];
    // The sample is asked for by `chose`: the row waits for the DJ to start saying it, then shows it playing.
    self.sampling = item[@"id"] ?: @"";
    self.sampleHeard = NO;
    NSUInteger generation = ++self.sampleGeneration;
    [self redressVisibleRows];
    if (self.chose) self.chose(self.current);
    __weak typeof(self) weak = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kSampleWait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (weak.sampleGeneration != generation || weak.sampleHeard) return;
        weak.sampling = nil;
        [weak redressVisibleRows];
    });
}

// The DJ started a sentence or stopped talking: the sample asked for is playing, or is over. A tap stops what was being
// said before the sample starts, so the first sentence heard after it is the sample's.
- (void)speakingChanged {
    if (!self.sampling) return;
    BOOL speaking = SGMixDJSpeaking();
    if (speaking && !self.sampleHeard) self.sampleHeard = YES;
    else if (!speaking && self.sampleHeard) self.sampling = nil;
    else return;
    [self redressVisibleRows];
}

@end

static void presentPicker(SGMixDJVoicePicker *picker) {
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:picker];
    navigation.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;
    UISheetPresentationController *sheet = navigation.sheetPresentationController;
    sheet.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
    sheet.prefersGrabberVisible = YES;
    sheet.prefersScrollingExpandsWhenScrolledToEdge = YES;
    SGPresentDark(navigation);
    [SGTopController() presentViewController:navigation animated:YES completion:nil];
}

void SGMixDJShowVoicePicker(NSString *note, NSArray<NSDictionary *> *sections, NSString *current, void (^chose)(NSString *identifier)) {
    SGMixDJVoicePicker *picker = [[SGMixDJVoicePicker alloc] initWithStyle:UITableViewStyleInsetGrouped];
    picker.note = note;
    picker.sections = sections;
    picker.current = current;
    picker.chose = chose;
    presentPicker(picker);
}

UIViewController *SGMixDJShowVoicePickerLoading(NSString *loading) {
    SGMixDJVoicePicker *picker = [[SGMixDJVoicePicker alloc] initWithStyle:UITableViewStyleInsetGrouped];
    [picker loadViewIfNeeded];
    [picker showPlaceholder:loading spinning:YES];
    presentPicker(picker);
    return picker;
}

// Whether the picker is still up: one the listener closed while its list loaded is left alone.
static SGMixDJVoicePicker *livePicker(UIViewController *controller) {
    if (![controller isKindOfClass:SGMixDJVoicePicker.class]) return nil;
    UIViewController *shown = controller.navigationController ?: controller;
    return shown.presentingViewController && !shown.isBeingDismissed ? (SGMixDJVoicePicker *)controller : nil;
}

void SGMixDJVoicePickerFill(UIViewController *controller, NSString *note, NSArray<NSDictionary *> *sections, NSString *current,
                            void (^chose)(NSString *identifier)) {
    [livePicker(controller) fillWithNote:note sections:sections current:current chose:chose];
}

void SGMixDJVoicePickerFailed(UIViewController *controller, NSString *message) {
    [livePicker(controller) showPlaceholder:message spinning:NO];
}
