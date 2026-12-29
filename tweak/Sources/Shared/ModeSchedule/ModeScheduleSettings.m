#import "ModeSchedule.h"
#import "Core/SGPrefs.h"
#import "Core/SGVisualMode.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"

static NSInteger minutes(BOOL day) {
    NSInteger fallback = day ? 420 : 1140;
    NSInteger value = SGInt(day ? SGKeyScheduleDayStart : SGKeyScheduleNightStart, fallback);
    return value >= 0 && value < 1440 ? value : fallback;
}

// A fixed reference day and zone let the picker represent every wall-clock
// minute, even on the day local clocks skip an hour.
static NSDate *pickerDate(BOOL day) {
    return [NSDate dateWithTimeIntervalSinceReferenceDate:minutes(day) * 60];
}

static SGModPage *timePicker(NSString *title, BOOL day) {
    SGModPage *page = [[SGModPage alloc] initWithTitle:title intro:nil sections:@[] footer:nil];
    UIDatePicker *picker = [UIDatePicker new];
    picker.datePickerMode = UIDatePickerModeTime;
    picker.preferredDatePickerStyle = UIDatePickerStyleWheels;
    picker.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
    picker.date = pickerDate(day);
    page.banner = picker;
    __weak SGModPage *weakPage = page;
    SGModRow *save = SGActionRow(SGL(@"common.save", @"Save"), nil, ^{
        NSCalendar *calendar = [NSCalendar.currentCalendar copy];
        calendar.timeZone = picker.timeZone;
        NSDateComponents *clock = [calendar components:NSCalendarUnitHour | NSCalendarUnitMinute fromDate:picker.date];
        NSInteger start = clock.hour * 60 + clock.minute;
        if (start == minutes(!day)) {
            SGPresentInformation(weakPage, title, SGL(@"settings.schedule.conflict", @"Choose different start times for day and night."));
            return;
        }
        SGSetInt(day ? SGKeyScheduleDayStart : SGKeyScheduleNightStart, start);
        SGRefreshAutomaticMode();
        [weakPage.navigationController popViewControllerAnimated:YES];
    });
    [page updateIntro:nil sections:@[SGSection(nil, @[SGWithSymbol(save, @"checkmark")])]];
    return page;
}

static SGModSection *interval(BOOL day, NSArray<NSString *> *titles) {
    NSString *title = day ? SGL(@"settings.schedule.day", @"Day") : SGL(@"settings.schedule.night", @"Night");
    SGModRow *start = SGPageRow(SGL(@"settings.schedule.start", @"Starts at"), ^UIViewController *{
        return timePicker(title, day);
    });
    start.value = ^NSString *{
        NSDateFormatter *formatter = [NSDateFormatter new];
        formatter.timeStyle = NSDateFormatterShortStyle;
        formatter.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
        return [formatter stringFromDate:pickerDate(day)];
    };
    SGModRow *mode = SGChoiceRow(SGL(@"settings.visual_mode.title", @"Mode"), nil,
        day ? SGKeyScheduleDayMode : SGKeyScheduleNightMode, titles, day ? SGModeAeroDay : SGModeAeroNight);
    mode.chosen = ^(NSInteger index) { SGRefreshAutomaticMode(); };
    mode.choiceThumbnail = ^UIImage *(NSUInteger index) {
        return index ? SGModePhotoPreview(SGResourceBundle(), (SGVisualMode)index) : nil;
    };
    return SGSection(title, @[SGWithSymbol(start, @"clock"),
        SGWithTile(mode, day ? @"sun.max.fill" : @"moon.fill", day ? UIColor.systemOrangeColor : UIColor.systemIndigoColor)]);
}

UIViewController *SGModeSchedulePage(void) {
    NSArray *titles = SGAllVisualModeTitles();
    SGModRow *enable = SGOptionRow(SGL(@"settings.schedule.enable", @"Use schedule"), nil, SGKeyModeSchedule);
    enable.changed = ^(BOOL on) { SGRefreshAutomaticMode(); };
    SGModRow *current = SGStatRow(SGL(@"settings.schedule.current", @"Current mode"), ^NSString *{
        return titles[SGCurrentVisualMode()];
    });
    NSString *hint = SGL(@"settings.schedule.hint", @"Modes change at local time. Album themes take priority. Turn off the schedule to return to your manual mode.");
    return [[SGModPage alloc] initWithTitle:SGL(@"settings.schedule.title", @"Scheduled modes") intro:nil sections:@[
        SGNotedSection(nil, @[SGWithSymbol(enable, @"clock.fill"), current], hint),
        interval(YES, titles), interval(NO, titles)
    ] footer:nil];
}
