// A page of sections of rows, the shape of every feature's settings page.
#import "SGPage.h"

@class SGModSection;

// A row is a switch when it has a key (or a readSwitch), a link to another page when it has a page and a slider when it has
// a number. A flag row
// switches one of Spotify's remote-config flags: on forces it (off for a forceOff row, which is how
// a flag Spotify ships on is turned off), the switch off leaves Spotify's own value. A row
// with a value reads one out on the right and is asked again while the page is open; a page row
// with a value reads it out too, next to the chevron, and is asked when the page appears. A row
// with an action runs it when tapped.
@interface SGModRow : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *subtitle;
// More words the search finds this row by, after its title, subtitle and the pages above it: the names a setting is
// looked for by and its title does not hold ("CarPlay" for the Activity card), one per line in this language.
@property (nonatomic, copy) NSString *searchKeywords;
// The localized task shown in the Guide and next to a search suggestion.
@property (nonatomic, copy) NSString *searchGoal;
// A control in this page's header has no row of its own. Searching for its full caption should lead to this page.
@property (nonatomic, copy) NSString *searchControlTitle;
// What the search remembers the row as, when it was opened from its results: a name that does not change with the
// language and is the same for the same setting every launch. A switch row's own key does that already; this is for
// a row without one (a page row, a menu or an action), and a look's own setting names its look in it
// ("spotifyglass.redesign.accent") while a setting both looks share does not ("page.vibrations"). A row with
// neither a key nor this is not remembered.
@property (nonatomic, copy) NSString *searchIdentifier;
// Index the entry without constructing a dynamic list of songs or account data.
@property (nonatomic) BOOL searchLeaf;
// Another entry already indexes this destination and its settings. Keep this route in the table only.
@property (nonatomic) BOOL searchShortcut;
// Offer this root or category destination while search is empty, without building its page.
@property (nonatomic) BOOL searchSuggested;
// Opt in only for a preference-dependent row on the same page. Search may
// explain how to reveal it and take the user to the prerequisite control.
// Keep compatibility, look and hardware gates out of the search results.
@property (nonatomic, weak) SGModRow *searchPrerequisite;
@property (nonatomic, copy) NSString *searchRequirement; // localized choice required, nil for a switch
// The rows behind a category can be indexed without instantiating a view controller.
@property (nonatomic, strong) SGModSection *categoryContents;
@property (nonatomic, copy) NSString *key;
@property (nonatomic) BOOL defaultOn;
@property (nonatomic) BOOL flag;
@property (nonatomic) BOOL forceOff;
@property (nonatomic, copy) UIViewController *(^page)(void);
// A page backed by asynchronous data can defer its search pass until its rows are available.
@property (nonatomic, copy) void (^whenPageReady)(dispatch_block_t ready);
@property (nonatomic, copy) NSString *(^value)(void);
@property (nonatomic, copy) void (^action)(void);
@property (nonatomic, copy) NSString *warning;
@property (nonatomic, copy) void (^changed)(BOOL on);   // after the switch is stored; the page reloads
@property (nonatomic, strong) UIColor *color;   // title, subtitle and symbol, for a warning row
@property (nonatomic, copy) NSString *symbol;
@property (nonatomic, strong) UIImage *tileImage;
@property (nonatomic, strong) UIColor *tint;   // the square under the symbol, gray when nil (SGWithTile)
// Optional artwork for this tile and its search results. Keep a symbol as the fallback.
@property (nonatomic, strong) UIImage *tileGlyph;
// A switch row that changes the whole app draws SGGlowSwitch instead of a UISwitch. No row sets it now (SGGlowSwitch.h).
@property (nonatomic) BOOL glows;
// The switch shows the opposite of what is stored under its key (SGShownRow).
@property (nonatomic) BOOL inverted;
// A switch row whose value lives somewhere other than a key of its own (SGBlockSwitchRow): read and stored through
// these instead of the key.
@property (nonatomic, copy) BOOL (^readSwitch)(void);
@property (nonatomic, copy) void (^storeSwitch)(BOOL on);
// An ⓘ button beside the row's switch, whose tap reads this out under the row's title.
@property (nonatomic, copy) NSString *info;
// The row shows only while this answers YES, asked again whenever a switch on the page is flipped, the
// page comes back from a choice's list or it is told to (-refreshVisibility): the row fades in or out where
// it sits. Nil shows it always. A row that only waits on a switch takes `waitsOn` instead.
@property (nonatomic, copy) BOOL (^visible)(void);
// The key of a switch row on the same page this row works under: while that switch is off the row stays
// where it is, grayed out, and a tap on it nudges the switch.
@property (nonatomic, copy) NSString *waitsOn;
// A choice row (SGChoiceRow): its page is the list of its choices, not a page of rows of its own.
@property (nonatomic) BOOL choice;
// A choice row's: a line under each name in its list, in the same order, and what runs once one is stored.
@property (nonatomic, copy) NSArray<NSString *> *choiceNotes;
// Optional thumbnails are prepared off the main thread only while the list is open.
@property (nonatomic, copy) UIImage *(^choiceThumbnail)(NSUInteger index);
@property (nonatomic, copy) NSString *choiceFooter;   // under a choice row's list
@property (nonatomic, copy) void (^chosen)(NSInteger index);
// A slider row's (SGSliderRow): its range and step, and the blocks that read its number, store one and
// write one out.
@property (nonatomic) double minimum, maximum, step;
@property (nonatomic, copy) double (^number)(void);
@property (nonatomic, copy) void (^setNumber)(double value);
@property (nonatomic, copy) NSString *(^format)(double value);
// A menu row's (SGMenuRow): the names its pull-down menu offers, the current one being whichever `value` reads.
@property (nonatomic, copy) NSArray<NSString *> *menu;
// Opt a menu or choice into the swipeable gallery. Called only for visible
// candidates with full-size bounds. Building a preview never commits a choice.
@property (nonatomic, copy) UIView *(^visualPreview)(NSInteger index, CGSize size);
@property (nonatomic, copy) BOOL (^previewMotion)(void);
// A small rounded square of this color before the row's value.
@property (nonatomic, copy) UIColor *(^swatch)(void);
// One of a few rows picked from on the page itself (an action row each): a checkmark against it while this answers
// YES, read as the row is drawn, so its action reloads the table.
@property (nonatomic, copy) BOOL (^checked)(void);
// What the row's New mark is remembered under once it has been seen (SGWithNew); nil, the default, shows none.
@property (nonatomic, copy) NSString *markedNewAs;
@end

// Open a menu directly in the gallery, optionally starting on a different
// page from the saved one. NSNotFound starts on the saved choice.
UIViewController *SGVisualChoicePage(SGModRow *row, NSInteger initialIndex);

@interface SGModSection : NSObject
// An optional directory entry. The page wraps the final rows after other modules have added theirs.
@property (nonatomic, strong) SGModRow *category;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSArray<SGModRow *> *rows;
@property (nonatomic, copy) NSString *footer;
@end

// A control may depend on a switch outside this page. When waiting, blocker
// names the first switch to enable here, or nil when none is reachable.
BOOL SGWaitingOnSwitch(NSArray<SGModSection *> *sections, SGModRow *row, SGModRow **blocker);

@interface SGModPage : SGPage
- (instancetype)initWithTitle:(NSString *)title intro:(NSString *)intro sections:(NSArray<SGModSection *> *)sections footer:(NSString *)footer;
- (void)updateIntro:(NSString *)intro sections:(NSArray<SGModSection *> *)sections;
// Asks every row's `visible` again, after something other than a switch on the page changed what it reads.
- (void)refreshVisibility;
// Refresh dynamic rows and their displayed values without reloading the table.
- (void)tick;
// Rows draw their symbol on a colored tile; off, the default, they show none. Mod Settings' main page has them.
@property (nonatomic) BOOL tiles;
// The sections as the page was given them, every row whether it shows now or not (SGSettingsSearch reads them).
@property (nonatomic, readonly) NSArray<SGModSection *> *sections;
// A search field heads the page and finds rows on it and on the pages its rows open (SGSettingsSearch.m).
// Set before the page loads; the page's intro, if any, gives way to the field.
@property (nonatomic) BOOL searchable;
// The field starts scrolled up out of sight, the first row at the top, and pulling the rows down brings it out. This
// is done once, as the page first shows, and only if nothing put the page elsewhere first. Set before the page shows.
@property (nonatomic) BOOL searchStartsHidden;
// The first row showing with this title is scrolled to the middle and lit for a moment: at once when the page is
// on screen, else as it appears.
- (void)revealRowTitled:(NSString *)title;
// A view of the page's owner over its rows, scrolling with them, under the search field when there is one: Mod
// Settings' main page heads itself with one. It spans the table at the height its -sizeThatFits: answers for that
// width, asked again at every layout, so it sets its own side margins; the page's intro, if any, gives way to it,
// and it is hidden while the search field is up. Set before the page loads.
@property (nonatomic, strong) UIView *banner;
// Runs after each -tick, once a second while the page shows: what the page's owner draws beside the rows (its
// banner) is read again where the rows' values are.
@property (nonatomic, copy) void (^ticked)(void);
@end

@interface SGModPage (SGVisualMenus)
// A banner can open the same gallery as its row, including on an adjacent page.
- (void)showVisualMenu:(SGModRow *)row startingAt:(NSInteger)index;
@end

// The intro of every page whose switches the hooks read at launch. It is a function so localization
// happens after the bundle and language preference are available, not in a file-scope initializer.
NSString *SGRestartNoteText(void);
#define SGRestartNote SGRestartNoteText()

SGModRow *SGSwitchRow(NSString *title, NSString *subtitle, NSString *key);   // on until switched off
SGModRow *SGHideRow(NSString *title, NSString *subtitle, NSString *key);     // off until switched on
// A part of Spotify the mod can take away, named for the part and shown on: turning it off stores YES under
// `hideKey`, the way SGHideRow does, so a reset (stock) shows the part again.
SGModRow *SGShownRow(NSString *title, NSString *subtitle, NSString *hideKey);
// A switch for something the mod adds rather than takes away: off until it is asked for.
SGModRow *SGOptionRow(NSString *title, NSString *subtitle, NSString *key);
// The same switch for a value kept elsewhere (an entry of a dictionary): `get` reads it as the row is drawn, `set`
// stores a flip, then `changed` runs and the page reloads as for any switch. Nothing is waited on it (`waitsOn` names
// a key) and the search remembers it only by a searchIdentifier.
SGModRow *SGBlockSwitchRow(NSString *title, NSString *subtitle, BOOL (^get)(void), void (^set)(BOOL on));
SGModRow *SGFlagRow(NSString *title, NSString *key);   // forces one of Spotify's flags on
SGModRow *SGKillRow(NSString *title, NSString *key);   // forces a flag Spotify ships on off
SGModRow *SGStatRow(NSString *title, NSString *(^value)(void));
SGModRow *SGActionRow(NSString *title, NSString *subtitle, void (^action)(void));
// Red, with a warning symbol: something is wrong and tapping the row says what to do about it.
SGModRow *SGWarningRow(NSString *title, NSString *subtitle, void (^action)(void));
SGModRow *SGPageRow(NSString *title, UIViewController *(^page)(void));
// A setting picked from a list of names, stored under `key` as the index into it: the row reads the
// name of the current one out and opens a list of them, a checkmark against that one.
SGModRow *SGChoiceRow(NSString *title, NSString *subtitle, NSString *key, NSArray<NSString *> *choices, NSInteger fallback);
// A number on a slider under the row's title, written out by `format` on the right: the thumb snaps to
// `step` and each step is stored through `set` as the thumb reaches it, so a setting applying as it
// changes applies while it is dragged. `subtitle` may be nil.
SGModRow *SGSliderRow(NSString *title, NSString *subtitle, double minimum, double maximum, double step,
                      double (^get)(void), void (^set)(double value), NSString *(^format)(double value));
// A setting picked from a short list without leaving the page: the value is a button whose pull-down menu
// lists `choices`, a checkmark against the one `value` reads, and picking one runs `chosen` with its index,
// after which the page reads every row again.
SGModRow *SGMenuRow(NSString *title, NSArray<NSString *> *choices, NSString *(^value)(void), void (^chosen)(NSInteger index));
// The system color picker in a page sheet, opaque colors only: the checkmark hands 0xRRGGBB to `picked`,
// closing or swiping the sheet away keeps what was there.
void SGPickColor(NSString *title, NSInteger initial, void (^picked)(NSInteger rgb));
UIColor *SGColorRGB(NSInteger rgb);   // 0xRRGGBB, opaque
SGModRow *SGLinkRow(NSString *title, NSString *subtitle, NSString *url);
SGModRow *SGStatActionRow(NSString *title, NSString *subtitle, NSString *(^value)(void), void (^action)(void));
SGModSection *SGSection(NSString *title, NSArray<SGModRow *> *rows);
SGModSection *SGNotedSection(NSString *title, NSArray<SGModRow *> *rows, NSString *footer);
// Gives a row its leading symbol, drawn on a gray tile unless the row has a color of its own.
SGModRow *SGWithSymbol(SGModRow *row, NSString *symbol);
// The same on a tile of `color`, the way Settings colors the icon of each of its rows.
SGModRow *SGWithTile(SGModRow *row, NSString *symbol, UIColor *color);
// Gives the row the words the search finds it by besides its title, subtitle and the pages above it: what the
// feature is called elsewhere, separated by spaces.
SGModRow *SGSearchKeywords(SGModRow *row, NSString *keywords);
// Gives the row the name the search remembers it as when its results lead to it, for a row that has no key of its
// own: a page row, a menu or an action. It does not change with the language, and a look's own setting names the
// look in it (SGModRow.searchIdentifier).
SGModRow *SGSearchIdentified(SGModRow *row, NSString *identifier);
// A small blue "New" capsule after the row's title until the row is first used: a page row's page opened, a
// switch flipped, a menu's item picked, any other row tapped. From then on `identifier` reads YES in the
// dictionary under SGKeySeenNew and the mark is gone for good. A slider row shows no mark.
SGModRow *SGWithNew(SGModRow *row, NSString *identifier);
void SGMarkVisitedPageSeen(UIViewController *page);
// A shortcut outside the settings hierarchy opened the same feature.
void SGMarkFeatureSeen(NSString *identifier);
#define SGKeySeenNew @"spotifyglass.settings.seenNew"
