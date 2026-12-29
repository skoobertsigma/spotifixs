// Included inside SGAutoMixEditor. A template changes only the live draft.
// The pair is still committed by the editor's usual Hold to save action.

#define SGKeyTransitionTemplates @"spotifyglass.automix.templates"

- (void)templateAccountChanged:(NSNotification *)note {
    if (!self.templateOwner) self.templateOwner = SGAccountScope.current;
    if (self.templateOwner != SGAccountScope.current && self.presentingViewController) {
        [self.presentingViewController dismissViewControllerAnimated:YES completion:nil];
        return;
    }
    [self updateTemplateMenu];
}

- (SGTransitionTemplate)currentTemplate {
    SGAutoMixTimeline *old = self.oldCard.timeline, *fresh = self.freshCard.timeline;
    SGAutoMixSongMap a = old.map, b = fresh.map;
    return (SGTransitionTemplate){
        self.volume, self.eq, self.effect,
        SGTransitionBarIndex(&a, old.value) - SGTransitionBarIndex(&a, old.automatic),
        SGTransitionBarIndex(&b, fresh.value) - SGTransitionBarIndex(&b, fresh.automatic)
    };
}

- (void)applyTemplate:(SGTransitionTemplate)style {
    if (!self.ready || !SGTransitionTemplateValid(style) || self.templateOwner != SGAccountScope.current) return;
    self.volume = style.volume;
    self.eq = style.eq;
    self.effect = style.effect;
    SGAutoMixTimeline *old = self.oldCard.timeline, *fresh = self.freshCard.timeline;
    SGAutoMixSongMap a = old.map, b = fresh.map;
    old.value = [old snap:SGTransitionOffsetCue(&a, old.automatic, style.exitBars)];
    fresh.value = [fresh snap:SGTransitionOffsetCue(&b, fresh.automatic, style.entryBars)];
    [self showPickers];
    [self changed];
    [[UISelectionFeedbackGenerator new] selectionChanged];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, self.link.accessibilityLabel);
}

- (NSDictionary *)templateList {
    if (!self.templateOwner.key.length || self.templateOwner != SGAccountScope.current) return @{};
    id list = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyTransitionTemplates][self.templateOwner.key];
    return [list isKindOfClass:NSDictionary.class] ? list : @{};
}

- (void)writeTemplate:(NSString *)name remove:(BOOL)remove {
    if (!self.ready || !name.length || name.length > 80 ||
        !self.templateOwner.key.length || self.templateOwner != SGAccountScope.current) return;
    NSMutableDictionary *list = [self.templateList mutableCopy];
    if (remove) [list removeObjectForKey:name];
    else {
        SGTransitionTemplate style = self.currentTemplate;
        if (!SGTransitionTemplateValid(style)) return;
        list[name] = @[@(style.volume), @(style.eq), @(style.effect), @(style.exitBars), @(style.entryBars)];
    }
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *all = [[prefs dictionaryForKey:SGKeyTransitionTemplates] mutableCopy] ?: [NSMutableDictionary dictionary];
    if (list.count) all[self.templateOwner.key] = list;
    else [all removeObjectForKey:self.templateOwner.key];
    if (all.count) [prefs setObject:all forKey:SGKeyTransitionTemplates];
    else [prefs removeObjectForKey:SGKeyTransitionTemplates];
    [self updateTemplateMenu];
    [[UINotificationFeedbackGenerator new] notificationOccurred:UINotificationFeedbackTypeSuccess];
}

- (void)confirmTemplate:(NSString *)name remove:(BOOL)remove {
    NSString *question = remove ? SGL(@"settings.mixtemplate.delete", @"Delete this template?")
                                : SGL(@"settings.mixtemplate.replace", @"Replace this template with the current transition?");
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:question message:name preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    NSString *action = remove ? SGL(@"common.delete", @"Delete") : SGL(@"settings.audioeffects.presets.action.replace", @"Replace");
    __weak typeof(self) weak = self;
    [alert addAction:[UIAlertAction actionWithTitle:action style:UIAlertActionStyleDestructive handler:^(UIAlertAction *item) {
        [weak writeTemplate:name remove:remove];
    }]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)nameTemplate {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.mixtemplate.save", @"Save as template")
        message:SGL(@"settings.mixtemplate.detail", @"Save volume, EQ, effect and marker shifts in bars. Applying a template changes the draft until you hold to save.")
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = SGL(@"settings.audioeffects.presets.name.placeholder", @"Name");
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    __weak typeof(self) weak = self;
    __weak UITextField *input = alert.textFields.firstObject;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.save", @"Save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *item) {
        NSString *name = [input.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!name.length || name.length > 80 || weak.templateList[name]) {
            SGPresentInformation(weak, SGL(@"settings.mixtemplate.title", @"Transition templates"),
                SGL(@"settings.mixtemplate.invalid", @"Choose a new name with 1–80 characters. To update a template, choose Replace in its menu."));
            return;
        }
        [weak writeTemplate:name remove:NO];
    }]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)updateTemplateMenu {
    self.templates.enabled = self.templateOwner.key.length && self.templateOwner == SGAccountScope.current;
    if (!self.templates.enabled) { self.templates.menu = nil; return; }
    __weak typeof(self) weak = self;
    UIAction *save = [UIAction actionWithTitle:SGL(@"settings.mixtemplate.save", @"Save as template")
        image:[UIImage systemImageNamed:@"plus"] identifier:nil handler:^(UIAction *item) { [weak nameTemplate]; }];
    NSMutableArray *items = [NSMutableArray arrayWithObject:save];
    NSDictionary *list = self.templateList;
    for (NSString *name in [list.allKeys sortedArrayUsingSelector:@selector(localizedStandardCompare:)]) {
        NSArray *values = list[name];
        if (!name.length || name.length > 80 || ![values isKindOfClass:NSArray.class] || values.count != 5) continue;
        BOOL valid = YES;
        for (NSNumber *number in values) {
            if (![number isKindOfClass:NSNumber.class] || !isfinite(number.doubleValue) ||
                fabs(number.doubleValue) > 100000 || number.doubleValue != number.intValue) { valid = NO; break; }
        }
        if (!valid) continue;
        SGTransitionTemplate style = {[values[0] intValue], [values[1] intValue], [values[2] intValue],
                                      [values[3] intValue], [values[4] intValue]};
        if (!SGTransitionTemplateValid(style)) continue;
        UIAction *use = [UIAction actionWithTitle:SGL(@"settings.automix.apply", @"Use this")
            image:[UIImage systemImageNamed:@"checkmark"] identifier:nil handler:^(UIAction *item) { [weak applyTemplate:style]; }];
        use.subtitle = [NSString stringWithFormat:@"%@ · %@ · %@", volumeChoices()[style.volume][0],
                        eqChoices()[style.eq][0], effectChoices()[style.effect][0]];
        UIAction *replace = [UIAction actionWithTitle:SGL(@"settings.audioeffects.presets.action.replace", @"Replace")
            image:[UIImage systemImageNamed:@"arrow.triangle.2.circlepath"] identifier:nil
            handler:^(UIAction *item) { [weak confirmTemplate:name remove:NO]; }];
        UIAction *remove = [UIAction actionWithTitle:SGL(@"common.delete", @"Delete")
            image:[UIImage systemImageNamed:@"trash"] identifier:nil handler:^(UIAction *item) { [weak confirmTemplate:name remove:YES]; }];
        remove.attributes = UIMenuElementAttributesDestructive;
        [items addObject:[UIMenu menuWithTitle:name children:@[use, replace, remove]]];
    }
    self.templates.menu = [UIMenu menuWithTitle:@"" children:items];
}
