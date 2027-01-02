#import "SGMarks.h"
#import "SGArtistMusicKit.h"
#import "SGFanart.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/LyricsBackground/LyricsBackgroundSettings.h"

// The same local wordmark on light and dark headers. Automatic follows
// each header's foreground, Original retains the ink, White tints both.
static UIView *markColorSample(NSInteger index, CGSize size) {
    UIStackView *sample = [[UIStackView alloc] initWithFrame:(CGRect){CGPointZero, size}];
    sample.userInteractionEnabled = NO;
    sample.axis = UILayoutConstraintAxisVertical;
    sample.distribution = UIStackViewDistributionFillEqually;
    for (NSInteger i = 0; i < 2; i++) {
        UIImageView *photo = [[UIImageView alloc] initWithImage:SGLyricsSampleCover()];
        photo.contentMode = UIViewContentModeScaleAspectFill;
        photo.clipsToBounds = YES;
        [sample addArrangedSubview:photo];
        UILabel *ink = [UILabel new];
        ink.translatesAutoresizingMaskIntoConstraints = NO;
        ink.backgroundColor = i ? [UIColor colorWithWhite:0 alpha:.54] : [UIColor colorWithWhite:1 alpha:.58];
        ink.textColor = index == 1 ? [UIColor colorWithRed:.85 green:.27 blue:.12 alpha:1] :
                        index == 0 && !i ? [UIColor colorWithWhite:.06 alpha:1] : UIColor.whiteColor;
        ink.text = @"Spotifix";
        ink.textAlignment = NSTextAlignmentCenter;
        ink.font = [UIFont fontWithName:@"Georgia-BoldItalic" size:66] ?: [UIFont boldSystemFontOfSize:66];
        ink.adjustsFontSizeToFitWidth = YES;
        ink.minimumScaleFactor = .4;
        ink.shadowColor = [UIColor colorWithWhite:0 alpha:.22];
        ink.shadowOffset = CGSizeMake(0, 1);
        [photo addSubview:ink];
        [NSLayoutConstraint activateConstraints:@[
            [ink.leadingAnchor constraintEqualToAnchor:photo.leadingAnchor],
            [ink.trailingAnchor constraintEqualToAnchor:photo.trailingAnchor],
            [ink.topAnchor constraintEqualToAnchor:photo.topAnchor],
            [ink.bottomAnchor constraintEqualToAnchor:photo.bottomAnchor],
        ]];
    }
    return sample;
}

static NSString *orderTitle(void) { return SGL(@"marks.order", @"Provider priority"); }

@interface SGMarkOrderPage : SGPage
@end
@implementation SGMarkOrderPage {
    NSMutableArray *_providers;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = orderTitle();
    _providers = SGMarkOrder().mutableCopy;
    self.tableView.editing = YES;
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return _providers.count; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)index {
    UITableViewCell *cell = SGDequeueCell(table,@"provider");
    SGFillCell(cell,SGMarkLabel(_providers[index.row]),nil,nil,nil);
    cell.showsReorderControl = YES;
    return cell;
}
- (UITableViewCellEditingStyle)tableView:(UITableView *)table editingStyleForRowAtIndexPath:(NSIndexPath *)path {
    return UITableViewCellEditingStyleNone;
}
- (void)tableView:(UITableView *)table moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    NSString *key = _providers[from.row];
    [_providers removeObjectAtIndex:from.row];
    [_providers insertObject:key atIndex:to.row];
    [NSUserDefaults.standardUserDefaults setObject:_providers forKey:SGMarkPriority];
    SGMarkSourcesChanged();
}
@end

static SGModRow *toggle(NSString *title, NSString *key) {
    SGModRow *row = SGSwitchRow(title,nil,key);
    row.changed = ^(BOOL on){ SGMarkSourcesChanged(); };
    return row;
}
static SGModRow *connectMusicKit(void) {
    NSString *title = SGL(@"marks.connect", @"Connect Apple Music");
    static BOOL connecting;
    return SGActionRow(title, SGL(@"marks.kit", @"Use MusicKit to look up logos without entering a token."), ^{
        if (connecting) return;
        __weak UIViewController *owner = SGTopController();
        void (^finish)(NSInteger) = ^(NSInteger status) {
            connecting = NO;
            NSString *message;
            if (status == 200) {
                message = SGL(@"marks.connected", @"MusicKit connected. Artist pages can now use available Apple Music logos.");
                SGSetEnabled(SGMarkAppleEnabled,YES);
                SGMarkRefresh(nil,NO);
            } else if (status == -2) {
                message = SGL(@"marks.denied", @"Allow Media & Apple Music access in iOS Settings, then try again.");
            } else if (status == -1 || status == 401 || status == 403) {
                message = SGL(@"marks.service", @"MusicKit is unavailable. This build needs an app ID with MusicKit enabled.");
            } else {
                message = SGL(@"marks.retry", @"Apple Music did not respond. Check your connection and try again.");
            }
            if (owner && owner == SGTopController()) SGPresentInformation(owner,title,message);
        };
        Class<SGArtistMusicKitBridge> kit = SGArtistKit();
        if (!kit) { finish(-1); return; }
        connecting = YES;
        [kit connect:finish];
    });
}
static SGModRow *secret(NSString *provider, BOOL (*has)(void), BOOL (*save)(NSString *)) {
    NSString *name = [provider isEqual:@"apple"] ? SGL(@"marks.manual", @"Manual Apple Music token") : SGMarkLabel(provider);
    NSString *description = [provider isEqual:@"apple"] ? SGL(@"marks.token", @"Optional developer token for builds without MusicKit.") :
        [provider isEqual:@"audio"] ? SGL(@"marks.audio", @"Optional premium key. Uses the development API by default.") :
        SGL(@"marks.fanart", @"Personal API key. Some builds also include a project key.");
    return SGStatActionRow(name,description,^NSString *{
        return has() ? SGL(@"common.on", @"On") : SGL(@"common.off", @"Off");
    }, ^{
        UIViewController *owner = SGTopController();
        UIAlertController *prompt = [UIAlertController alertControllerWithTitle:name message:description preferredStyle:UIAlertControllerStyleAlert];
        [prompt addTextFieldWithConfigurationHandler:^(UITextField *field) {
            field.secureTextEntry = YES; field.autocapitalizationType = UITextAutocapitalizationTypeNone;
            field.autocorrectionType = UITextAutocorrectionTypeNo;
        }];
        void (^store)(NSString *) = ^(NSString *value) {
            if (save(value)) SGMarkRefresh(nil,NO);
            else SGPresentInformation(owner,name,SGL(@"marks.key_error", @"Check the credential and try saving it to Keychain again."));
        };
        __weak UIAlertController *weak = prompt;
        [prompt addAction:[UIAlertAction actionWithTitle:SGL(@"common.save", @"Save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            store([weak.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]);
        }]];
        if (has()) [prompt addAction:[UIAlertAction actionWithTitle:SGL(@"common.remove", @"Remove")
            style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { store(nil); }]];
        if ([provider isEqual:@"fanart"]) [prompt addAction:[UIAlertAction actionWithTitle:SGL(@"settings.artist.fanart.get", @"Get a personal key")
            style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { SGOpenURL(@"https://fanart.tv/get-an-api-key/"); }]];
        [prompt addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
        SGPresentDark(prompt);
        [owner presentViewController:prompt animated:YES completion:nil];
    });
}
SGModRow *SGMarkSettingsRow(void) {
    NSString *title = SGL(@"marks.title", @"Artist Artwork");
    return SGSearchIdentified(SGPageRow(title, ^UIViewController *{
        NSArray *colors = @[SGL(@"marks.contrast", @"Automatic contrast"), SGL(@"settings.artist.logo.original", @"Original"),
            SGL(@"settings.artist.logo.white", @"White")];
        SGModRow *color = SGMenuRow(SGL(@"marks.color", @"Preferred artwork colour"), colors,
            ^NSString *{ return colors[MAX(0,MIN(2,SGInt(SGMarkColor,0)))]; },
            ^(NSInteger i){ SGSetInt(SGMarkColor,i); SGMarkNotify(nil); });
        color.visualPreview = ^UIView *(NSInteger index, CGSize size) { return markColorSample(index, size); };
        SGModRow *size = SGSliderRow(SGL(@"marks.size", @"Global logo size"),nil,50,140,5,
            ^double{ return SGInt(SGMarkSize,100); }, ^(double v){ SGSetInt(SGMarkSize,lround(v)); SGMarkNotify(nil); },
            ^NSString *(double v){ return [NSString stringWithFormat:@"%.0f%%",v]; });
        NSArray *sections = @[
            SGNotedSection(title,@[
                toggle(SGL(@"marks.enable", @"Enable artist logos"), SGMarkLogos),
                toggle(SGL(@"marks.signatures", @"Enable artist signatures"), SGMarkSignatures),
                toggle(SGL(@"marks.community", @"Enable community artwork"), SGMarkCommunity),
                toggle(SGL(@"marks.background", @"Automatic background processing"), SGMarkBackground),
                color, size, SGPageRow(orderTitle(), ^UIViewController *{ return [[SGMarkOrderPage alloc] initWithStyle:UITableViewStyleInsetGrouped]; })
            ], SGL(@"marks.help", @"Touch and hold an artist’s name or logo to choose artwork. Background processing refreshes older matches while you browse. TheAudioDB artwork keeps its original colours.")),
            SGNotedSection(SGL(@"marks.providers", @"Sources"),@[
                toggle(SGL(@"settings.artist.fanart.title", @"Fanart.tv logos"), SGKeyFanartLogos),
                toggle(SGL(@"settings.artist.logos.title", @"Use Apple Music logos"), SGMarkAppleEnabled),
                connectMusicKit(),
                secret(@"apple",SGMarkHasAppleToken,SGMarkSaveAppleToken),
                secret(@"fanart",SGFanartHasPersonalKey,SGFanartSaveKey),
                secret(@"audio",SGMarkHasAudioKey,SGMarkSaveAudioKey)
            ], SGL(@"marks.privacy", @"Lookups use public artist IDs, names and linked releases with MusicBrainz, Wikidata and artwork providers. Personal keys stay in Keychain. Local submissions are never uploaded.")),
            SGSection(SGL(@"marks.storage", @"Artwork cache"),@[
                SGActionRow(SGL(@"marks.refresh", @"Refresh artwork"),nil,^{ SGMarkRefresh(nil,NO); }),
                SGActionRow(SGL(@"marks.clear", @"Clear artwork cache"),SGL(@"marks.keep", @"Keeps your selections and submissions."),^{ SGMarkRefresh(nil,YES); })
            ])
        ];
        return [[SGModPage alloc] initWithTitle:title intro:nil sections:sections footer:nil];
    }), @"page.artistMarks");
}
