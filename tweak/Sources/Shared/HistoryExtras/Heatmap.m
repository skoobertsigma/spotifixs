#import "HistoryPage.h"
#import "HistoryRules.h"

@interface SGHeatYear : NSObject
@property (nonatomic, copy) NSArray<SGStatBucket *> *days;
@property (nonatomic, copy) NSArray<NSDate *> *years;
@property (nonatomic, strong) NSDate *start;
@property (nonatomic) NSUInteger active, plays;
@property (nonatomic) int64_t ms;
@end
@implementation SGHeatYear
@end

static SGHeatYear *heatYear(NSArray<SGPlay *> *plays, NSCalendar *cal, NSDate *now, NSDate *selected) {
    SGHeatYear *year = [SGHeatYear new];
    NSDateInterval *thisYear = SGPeriodInterval(SGStatsPeriodYear, now, cal);
    year.start = selected ? SGPeriodInterval(SGStatsPeriodYear, selected, cal).startDate : thisYear.startDate;
    NSMutableArray<SGStatBucket *> *days = [NSMutableArray array];
    // Reuse Listening stats' local day boundaries. Scan even an imported multi-year log only once.
    for (SGStatBucket *month in SGPeriodBuckets(nil, SGStatsPeriodYear, year.start, cal)) {
        NSDate *date = [NSDate dateWithTimeIntervalSince1970:month.start];
        for (SGStatBucket *day in SGPeriodBuckets(nil, SGStatsPeriodMonth, date, cal)) {
            if (day.start <= now.timeIntervalSince1970) [days addObject:day];
        }
    }
    year.days = days;
    int64_t earliest = year.start.timeIntervalSince1970;
    NSMutableData *data = [NSMutableData dataWithLength:days.count * sizeof(SGHistoryRange)];
    SGHistoryRange *ranges = data.mutableBytes;
    for (NSUInteger i = 0; i < days.count; i++) ranges[i] = (SGHistoryRange){days[i].start, days[i].end};
    for (NSUInteger i = 0; i < plays.count; i++) @autoreleasepool {
        SGPlay *play = plays[i];
        if (play.end < 0 || play.end > now.timeIntervalSince1970 || !SGPlayIsMusic(play)) continue;
        earliest = MIN(earliest, play.end);
        NSUInteger index = SGHistoryIndex(ranges, days.count, play.end);
        if (index == days.count) continue;
        SGStatBucket *day = days[index];
        if (!day.plays) year.active++;
        day.plays++;
        day.ms += play.ms;
        year.plays++;
        year.ms += play.ms;
    }
    NSMutableArray *years = [NSMutableArray array];
    for (NSDateInterval *span = thisYear; span && years.count < 100; span = SGPeriodStep(SGStatsPeriodYear, span.startDate, -1, cal)) {
        [years addObject:span.startDate];
        if (span.startDate.timeIntervalSince1970 <= earliest) break;
    }
    year.years = years;
    return year;
}

static UILabel *axisLabel(NSString *text, CGRect frame) {
    UILabel *label = [[UILabel alloc] initWithFrame:frame];
    label.font = SGStatsStrongFont(12, 16);
    label.textColor = SGGrey();
    label.text = text;
    label.adjustsFontSizeToFitWidth = YES;
    label.isAccessibilityElement = NO;
    return label;
}

@interface SGHeatCell : UITableViewCell
- (instancetype)initWithYear:(SGHeatYear *)year calendar:(NSCalendar *)cal;
@end

@implementation SGHeatCell {
    UIScrollView *_weeks;
    UILabel *_detail;
    UIButton *_selection;
    BOOL _positioned;
}

- (instancetype)initWithYear:(SGHeatYear *)year calendar:(NSCalendar *)cal {
    if (!(self = [super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil])) return nil;
    SGStatsPrepareCard(self);
    const CGFloat pitch = 26, top = 26, height = top + 7 * pitch + 6;
    _weeks = [UIScrollView new];
    _weeks.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;
    [_weeks.heightAnchor constraintEqualToConstant:height].active = YES;
    UIView *axis = [UIView new];
    [axis.widthAnchor constraintEqualToConstant:26].active = YES;
    NSDateFormatter *weekday = SGStatsDateFormatter(cal, @"EEEEE");
    NSDateFormatter *month = SGStatsDateFormatter(cal, @"MMM");
    NSDateFormatter *date = SGStatsDateFormatter(cal, @"yMMMEd");
    CGFloat opacity[] = {0, .25, .46, .7, 1};
    NSInteger lastRow = -1, column = 0, lastMonth = -1;
    UIButton *latest, *last;
    for (SGStatBucket *day in year.days) {
        NSDate *start = [NSDate dateWithTimeIntervalSince1970:day.start];
        NSInteger row = ([cal component:NSCalendarUnitWeekday fromDate:start] + 7 - cal.firstWeekday) % 7;
        if (row <= lastRow) column++;
        lastRow = row;
        CGFloat x = pitch * column, y = top + pitch * row;
        if (axis.subviews.count < 7) [axis addSubview:axisLabel([weekday stringFromDate:start], CGRectMake(0, y, 24, pitch))];
        NSInteger m = [cal component:NSCalendarUnitMonth fromDate:start];
        if (m != lastMonth) {
            [_weeks addSubview:axisLabel([month stringFromDate:start], CGRectMake(x, 0, 3 * pitch, top))];
            lastMonth = m;
        }
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.frame = CGRectMake(x + 1, y + 1, pitch - 3, pitch - 3);
        button.backgroundColor = day.plays ? [SGGreen() colorWithAlphaComponent:opacity[SGHeatLevel(day.plays)]]
                                           : [SGPagePrimary() colorWithAlphaComponent:.075];
        button.layer.cornerRadius = 5;
        button.layer.borderColor = SGPagePrimary().CGColor;
        button.accessibilityLabel = [date stringFromDate:start];
        button.accessibilityValue = SGHistorySummary(day.plays, day.ms);
        [button addTarget:self action:@selector(choose:) forControlEvents:UIControlEventTouchUpInside];
        [_weeks addSubview:button];
        if (day.plays) latest = button;
        last = button;
    }
    _weeks.contentSize = CGSizeMake((column + 1) * pitch + 36, height);
    UIStackView *plot = [[UIStackView alloc] initWithArrangedSubviews:@[axis, _weeks]];
    plot.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;
    _detail = SGStatsLabel(SGPagePrimary());
    _detail.font = SGTitleFont();
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[plot, _detail]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 10;
    SGStatsPinToCard(stack, self, 14);
    if (last) [self choose:latest ?: last];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (!_positioned && _selection && _weeks.bounds.size.width > 0) {
        _positioned = YES;
        [_weeks scrollRectToVisible:CGRectInset(_selection.frame, -42, 0) animated:NO];
    }
}

- (void)choose:(UIButton *)sender {
    _selection.layer.borderWidth = 0;
    _selection.selected = NO;
    _selection = sender;
    sender.layer.borderWidth = 2;
    sender.selected = YES;
    _detail.text = [@[sender.accessibilityLabel, sender.accessibilityValue] componentsJoinedByString:@" · "];
    if (_positioned) UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, _detail.text);
}
@end

@interface SGHeatPage : SGHistoryPage
@end
@implementation SGHeatPage {
    NSDate *_selected;
    SGModRow *_grid;
    SGHeatCell *_cell;
}

- (SGHistoryCalculation)calculation {
    NSDate *selected = _selected;
    return ^id(NSArray *plays, NSCalendar *calendar, NSDate *now) { return heatYear(plays, calendar, now, selected); };
}

- (void)showResult:(SGHeatYear *)year {
    NSDateFormatter *format = SGStatsDateFormatter(self.calendar, @"y");
    NSMutableArray *labels = [NSMutableArray array];
    for (NSDate *start in year.years) [labels addObject:[format stringFromDate:start]];
    NSString *shown = [format stringFromDate:year.start];
    __weak typeof(self) weakSelf = self;
    SGModRow *choose = SGMenuRow(SGL(@"settings.stats.kind.year", @"Year"), labels, ^{ return shown; }, ^(NSInteger index) {
        SGHeatPage *page = weakSelf;
        if (!page.current || (NSUInteger)index >= year.years.count) return;
        page->_selected = year.years[index];
        [page reloadHistory];
    });
    _grid = [SGModRow new];
    _cell = [[SGHeatCell alloc] initWithYear:year calendar:self.calendar];
    SGModRow *summary = SGActionRow(SGHistorySummary(year.plays, year.ms),
        [@[SGL(@"settings.stats.recap.card.days", @"Active days"), SGStatsCount(year.active)] componentsJoinedByString:@" · "], nil);
    NSMutableArray *sections = [NSMutableArray arrayWithObjects:SGSection(nil, @[choose, summary]),
        SGNotedSection(nil, @[_grid], SGL(@"history.heat.scale", @"Daily plays from light to dark green · 1–4, 5–9, 10–19, 20+")), nil];
    if (!year.plays) [sections addObject:self.historyLink];
    [self display:sections];
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    if (_grid && self.sections[path.section].rows[path.row] == _grid) return _cell;
    return [super tableView:table cellForRowAtIndexPath:path];
}

- (void)display:(NSArray<SGModSection *> *)sections {
    if (_grid && ![sections.lastObject.rows containsObject:_grid] &&
        (sections.count < 2 || ![sections[1].rows containsObject:_grid])) {
        _grid = nil;
        _cell = nil;
        _selected = nil;
    }
    [super display:sections];
}
@end

UIViewController *SGHeatmapPage(void) {
    return [[SGHeatPage alloc] initWithTitle:SGL(@"history.heat.title", @"Listening Heatmap")
        explanation:SGL(@"history.heat.intro", @"Each column is a week. Swipe across the year and tap a square to see how much you listened that day. Gray means no plays were recorded.")];
}
