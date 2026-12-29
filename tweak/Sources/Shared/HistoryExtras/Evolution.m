#import "HistoryPage.h"
#import "HistoryRules.h"

@interface SGEvolutionPeriod : NSObject
@property (nonatomic, strong) NSDate *start;
@property (nonatomic) SGHistoryRange range;
@property (nonatomic) NSUInteger plays, artists, peak;
@property (nonatomic) int64_t ms;
@property (nonatomic, copy) NSArray<SGChartEntry *> *top;
- (void)addPlay:(SGPlay *)play hour:(NSUInteger)hour;
- (void)rank;
@end

@implementation SGEvolutionPeriod {
    int64_t _hours[24];
    NSMutableDictionary<NSString *, SGChartEntry *> *_counts;
}

- (void)addPlay:(SGPlay *)play hour:(NSUInteger)hour {
    _plays++;
    _ms += play.ms;
    if (hour < 24) _hours[hour] += play.ms;
    NSString *key = SGChartKey(play, SGChartKindArtists);
    if (!key.length) return;
    if (!_counts) _counts = [NSMutableDictionary dictionary];
    SGChartEntry *artist = _counts[key];
    if (!artist) {
        artist = [SGChartEntry new];
        artist.key = key;
        artist.name = play.artist;
        _counts[key] = artist;
    }
    artist.plays++;
    artist.ms += play.ms;
}

- (void)rank {
    _peak = SGHistoryPeakHour(_hours);
    _artists = _counts.count;
    _top = SGChartRank(_counts, 5);
    _counts = nil;
}
@end

// Only periods with plays appear. Always name both sides of the comparison
// so an import with gaps never implies that the skipped months were silent.
static NSArray *timeline(NSArray<SGPlay *> *plays, NSCalendar *calendar, NSDate *now, SGStatsPeriod kind) {
    NSMutableDictionary<NSDate *, SGEvolutionPeriod *> *periods = [NSMutableDictionary dictionary];
    SGEvolutionPeriod *period = nil;
    for (NSUInteger i = 0; i < plays.count; i++) @autoreleasepool {
        SGPlay *play = plays[i];
        if (play.end < 0 || play.end > now.timeIntervalSince1970 || !SGPlayIsMusic(play)) continue;
        NSDate *date = [NSDate dateWithTimeIntervalSince1970:play.end];
        if (!period || !SGHistoryContains(period.range, play.end)) {
            NSDateInterval *span = SGPeriodInterval(kind, date, calendar);
            if (!span) continue;
            period = periods[span.startDate];
            if (!period) {
                period = [SGEvolutionPeriod new];
                period.start = span.startDate;
                period.range = (SGHistoryRange){span.startDate.timeIntervalSince1970, span.endDate.timeIntervalSince1970};
                periods[span.startDate] = period;
            }
        }
        [period addPlay:play hour:[calendar component:NSCalendarUnitHour fromDate:date]];
    }
    NSArray *ordered = [periods.allValues sortedArrayUsingComparator:^NSComparisonResult(SGEvolutionPeriod *a, SGEvolutionPeriod *b) {
        return [a.start compare:b.start];
    }];
    for (SGEvolutionPeriod *item in ordered) @autoreleasepool { [item rank]; }
    return ordered;
}

@interface SGEvolutionCell : UITableViewCell
- (instancetype)initWithPeriods:(NSArray<SGEvolutionPeriod *> *)periods labels:(NSArray<NSString *> *)labels
                         select:(void (^)(NSUInteger index))select;
- (void)mark:(NSUInteger)index;
@end

@implementation SGEvolutionCell {
    UIScrollView *_scroll;
    NSMutableArray<UIButton *> *_buttons;
    NSMutableArray<UIView *> *_bars;
    NSUInteger _selected;
    BOOL _positioned;
}

- (instancetype)initWithPeriods:(NSArray<SGEvolutionPeriod *> *)periods labels:(NSArray<NSString *> *)labels
                         select:(void (^)(NSUInteger))select {
    if (!(self = [super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil])) return nil;
    SGStatsPrepareCard(self);
    _scroll = [UIScrollView new];
    _scroll.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;
    [_scroll.heightAnchor constraintEqualToConstant:138].active = YES;
    SGStatsPinToCard(_scroll, self, 10);
    _buttons = [NSMutableArray array];
    _bars = [NSMutableArray array];
    NSUInteger maximum = 1;
    for (SGEvolutionPeriod *period in periods) maximum = MAX(maximum, period.plays);
    const CGFloat width = 68;
    [periods enumerateObjectsUsingBlock:^(SGEvolutionPeriod *period, NSUInteger index, BOOL *stop) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.frame = CGRectMake(width * index, 0, width, 132);
        CGFloat height = MAX(4, round(80.0 * period.plays / maximum));
        UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(20, 84 - height, width - 40, height)];
        bar.userInteractionEnabled = NO;
        bar.layer.cornerRadius = MIN(6, height / 2);
        UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(2, 88, width - 4, 44)];
        label.font = SGStatsStrongFont(12, 16);
        label.textColor = SGGrey();
        label.textAlignment = NSTextAlignmentCenter;
        label.numberOfLines = 2;
        label.adjustsFontSizeToFitWidth = YES;
        label.text = labels[index];
        [button addSubview:bar];
        [button addSubview:label];
        button.accessibilityLabel = labels[index];
        button.accessibilityValue = SGHistorySummary(period.plays, period.ms);
        [button addAction:[UIAction actionWithHandler:^(UIAction *action) { select(index); }] forControlEvents:UIControlEventTouchUpInside];
        [self->_buttons addObject:button];
        [self->_bars addObject:bar];
        [self->_scroll addSubview:button];
    }];
    _scroll.contentSize = CGSizeMake(width * periods.count, 138);
    return self;
}

- (void)mark:(NSUInteger)index {
    _selected = index;
    for (NSUInteger i = 0; i < _bars.count; i++) {
        _bars[i].backgroundColor = i == index ? SGGreen() : [SGGreen() colorWithAlphaComponent:.28];
        _buttons[i].selected = i == index;
    }
    if (_positioned) [_scroll scrollRectToVisible:_buttons[index].frame animated:NO];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (!_positioned && _scroll.bounds.size.width > 0) {
        _positioned = YES;
        [_scroll scrollRectToVisible:_buttons[_selected].frame animated:NO];
    }
}
@end

static NSString *hourText(NSUInteger hour) {
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
    [formatter setLocalizedDateFormatFromTemplate:@"j"];
    return [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:hour * 3600]];
}

static SGModRow *comparison(NSString *title, NSString *before, NSString *now) {
    NSString *detail = before ? [NSString stringWithFormat:@"%@ → %@", before, now] : now;
    return SGActionRow(title, detail, nil);
}

@interface SGEvolutionController : SGHistoryPage
@end
@implementation SGEvolutionController {
    BOOL _byYear;
    NSDate *_selected;
    SGModRow *_plot;
    SGEvolutionCell *_chart;
    NSArray<SGEvolutionPeriod *> *_periods;
    NSArray<NSString *> *_labels;
}

- (SGHistoryCalculation)calculation {
    SGStatsPeriod kind = _byYear ? SGStatsPeriodYear : SGStatsPeriodMonth;
    return ^id(NSArray *plays, NSCalendar *calendar, NSDate *now) { return timeline(plays, calendar, now, kind); };
}

- (void)showResult:(NSArray<SGEvolutionPeriod *> *)periods {
    if (!periods.count) {
        [self display:@[SGSection(nil, @[SGStatRow(SGL(@"settings.stats.empty", @"Nothing yet"), nil)]), self.historyLink]];
        return;
    }
    _periods = periods;
    NSDateFormatter *format = SGStatsDateFormatter(self.calendar, _byYear ? @"y" : @"MMMy");
    NSMutableArray *labels = [NSMutableArray array];
    NSUInteger index = periods.count - 1;
    for (SGEvolutionPeriod *period in periods) {
        if (_selected && SGHistoryContains(period.range, _selected.timeIntervalSince1970)) index = labels.count;
        [labels addObject:[format stringFromDate:period.start]];
    }
    _labels = labels;
    _plot = [SGModRow new];
    __weak typeof(self) weakSelf = self;
    _chart = [[SGEvolutionCell alloc] initWithPeriods:periods labels:labels select:^(NSUInteger selected) {
        [weakSelf selectPeriod:selected];
    }];
    [self selectPeriod:index];
}

- (void)selectPeriod:(NSUInteger)index {
    if (!self.current || index >= _periods.count) return;
    SGEvolutionPeriod *period = _periods[index], *previous = index ? _periods[index - 1] : nil;
    _selected = period.start;
    [_chart mark:index];
    NSArray *choices = @[SGL(@"settings.stats.kind.month", @"Month"), SGL(@"settings.stats.kind.year", @"Year")];
    NSString *shown = choices[_byYear];
    __weak typeof(self) weakSelf = self;
    SGModRow *mode = SGMenuRow(SGL(@"settings.stats.a11y.period", @"Period"), choices, ^{ return shown; }, ^(NSInteger choice) {
        SGEvolutionController *page = weakSelf;
        if (!page.current || page->_byYear == (choice == 1)) return;
        page->_byYear = choice == 1;
        page->_selected = nil;
        [page reloadHistory];
    });
    NSString *caption = previous ? [NSString stringWithFormat:@"%@ → %@", _labels[index - 1], _labels[index]] : _labels[index];
    NSArray *changes = @[
        comparison(SGL(@"settings.stats.row.plays", @"Plays"), previous ? SGStatsCount(previous.plays) : nil, SGStatsCount(period.plays)),
        comparison(SGL(@"settings.stats.row.listening_time", @"Listening time"), previous ? SGStatsDuration(previous.ms) : nil, SGStatsDuration(period.ms)),
        comparison(SGL(@"settings.stats.chart.played.artists", @"Artists played"), previous ? SGStatsCount(previous.artists) : nil, SGStatsCount(period.artists)),
        comparison(SGL(@"history.evolution.peak", @"Peak listening hour"), previous ? hourText(previous.peak) : nil, hourText(period.peak))
    ];
    NSMutableArray *artists = [NSMutableArray array];
    for (SGChartEntry *entry in period.top) {
        NSString *name = [NSString stringWithFormat:SGL(@"settings.stats.rank_format", @"%lu. %@"), (unsigned long)entry.rank, entry.name];
        NSString *value = SGHistorySummary(entry.plays, entry.ms);
        if (previous) {
            NSString *move = SGL(@"history.evolution.new", @"Entered the top 5");
            for (SGChartEntry *last in previous.top) if ([entry.key isEqual:last.key]) {
                NSInteger difference = (NSInteger)last.rank - (NSInteger)entry.rank;
                move = difference > 0 ? [NSString stringWithFormat:SGL(@"settings.stats.chart.a11y.up", @"Up %lu"), (unsigned long)difference]
                     : difference < 0 ? [NSString stringWithFormat:SGL(@"settings.stats.chart.a11y.down", @"Down %lu"), (unsigned long)-difference]
                     : SGL(@"settings.stats.chart.a11y.same", @"No change");
                break;
            }
            value = [value stringByAppendingFormat:@" · %@", move];
        }
        [artists addObject:SGActionRow(name, value, nil)];
    }
    NSString *heading = [NSString stringWithFormat:@"%@ · %@", SGL(@"settings.stats.section.top_artists", @"Top artists"), _labels[index]];
    [self display:@[SGSection(nil, @[mode, _plot]), SGSection(caption, changes), SGSection(heading, artists)]];
}

- (void)display:(NSArray<SGModSection *> *)sections {
    if (_plot && ![sections.firstObject.rows containsObject:_plot]) {
        _periods = nil;
        _chart = nil;
        _plot = nil;
        _labels = nil;
    }
    [super display:sections];
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    if (_plot && self.sections[path.section].rows[path.row] == _plot) return _chart;
    return [super tableView:table cellForRowAtIndexPath:path];
}
@end

UIViewController *SGEvolutionPage(void) {
    return [[SGEvolutionController alloc] initWithTitle:SGL(@"history.evolution.title", @"Music Evolution")
        explanation:SGL(@"history.evolution.intro", @"Swipe through months or years with recorded plays. Tap a bar to compare your listening habits and top artists with the previous active period. Taller bars mean more plays.")];
}
