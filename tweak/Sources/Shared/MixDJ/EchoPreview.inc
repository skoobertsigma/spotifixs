// Private to MixDJ.x. The queue owns a pick once submitted. In that case
// the editable window starts immediately after it, never on top of it.
static SGMixDJGathered *previewRanking(void) {
    if (setForThisVibe() && [sg_set containsObject:sg_pick[@"uri"]]) return sg_setG;
    return [sg_lastG.current isEqual:sg_for] ? sg_lastG : nil;
}

SGEchoPreview *SGEchoPreviewSnapshot(void) {
    BOOL queued = sg_stage == SGMixDJStageQueued;
    SPTPlayerState *state = SGPlayerState();
    SGAccountScope *account = SGAccountScope.current;
    NSString *pick = sg_pick[@"uri"];
    if (!account || !SGMixDJOn() || !sg_pickIdentity || !pick || (!queued && sg_stage != SGMixDJStageReady) ||
        passOver(state) || ![trackURIOf(state.track) isEqual:sg_for] || handQueuedAhead(state, nil)) return nil;
    if (queued && (![sg_queued[@"uri"] isEqual:pick] || sg_movedDown || placeOf(state, pick, NULL) != 0)) return nil;
    SGMixDJGathered *g = previewRanking();
    if (g.previewOwner != account || !g.info[pick] || !g.ranked.count) return nil;

    // Keep the existing set order before offering the remaining ranking.
    // No model requests, queue changes or taste updates occur while editing.
    NSMutableOrderedSet<NSString *> *ordered = [NSMutableOrderedSet orderedSet];
    if (!queued) [ordered addObject:pick];
    if (g == sg_setG && [sg_set containsObject:pick]) {
        NSUInteger index = [sg_set indexOfObject:pick] + 1;
        [ordered addObjectsFromArray:[sg_set subarrayWithRange:NSMakeRange(index, sg_set.count - index)]];
    }
    [ordered addObjectsFromArray:g.ranked];
    NSMutableSet *skip = [NSMutableSet setWithArray:history()];
    [skip addObject:sg_for];
    if (queued) [skip addObject:pick];
    for (NSDictionary *entry in superseded()) if (entry[@"uri"]) [skip addObject:entry[@"uri"]];
    NSMutableArray *pool = [NSMutableArray array];
    for (NSString *uri in ordered) {
        if (![skip containsObject:uri] && g.scores[uri] && SGEchoPreviewAllowed(uri, g.info[uri])) [pool addObject:uri];
        if (pool.count >= kForSet) break;
    }
    if (!pool.count) return nil;
    SGEchoPreview *draft = [SGEchoPreview new];
    draft.identity = @[account, g, @(sg_generation), @(sg_stage), sg_pickIdentity, @(sg_steersApplied),
                       @(SGPlayerPublishedSourceEpoch()), sg_for, entryOf(state.track) ?: @"",
                       SGURIString(state.contextURI) ?: @"", SGMixDJVibeURI() ?: @"", sg_set ?: @[],
                       queued ? entryOf(nextOf(state)) ?: @"" : @""];
    draft.queuedTitle = queued ? sg_pick[@"title"] : nil;
    draft.pool = pool;
    draft.choices = [pool subarrayWithRange:NSMakeRange(0, MIN((NSUInteger)SGEchoPreviewSize, pool.count))];
    draft.info = g.info;
    return draft;
}

BOOL SGEchoPreviewCommit(SGEchoPreview *draft) {
    SGEchoPreview *now = SGEchoPreviewSnapshot();
    NSSet *chosen = [NSSet setWithArray:draft.choices ?: @[]];
    if (!now || ![draft.identity isEqual:now.identity] || !chosen.count || chosen.count > SGEchoPreviewSize ||
        chosen.count != draft.choices.count || ![chosen isSubsetOfSet:[NSSet setWithArray:now.pool]]) return NO;
    BOOL queued = sg_stage == SGMixDJStageQueued;
    SGMixDJGathered *g = previewRanking();
    NSArray *set = queued ? [@[sg_pick[@"uri"]] arrayByAddingObjectsFromArray:draft.choices] : draft.choices.copy;
    NSMutableDictionary *lines = [NSMutableDictionary dictionary], *segues = [NSMutableDictionary dictionary];
    NSMutableDictionary *whys = [NSMutableDictionary dictionary], *info = [NSMutableDictionary dictionary];
    for (NSString *uri in set) info[uri] = g.info[uri];
    writeSetLines(g, set, nil, lines, segues, whys, 0, sg_for);
    if (g != previewRanking() || g.previewOwner != SGAccountScope.current) return NO;
    sg_set = set;
    sg_reviewedSet = set;
    sg_setG = g;
    sg_setVibe = SGMixDJVibeURI() ?: @"";
    sg_setBrain = nil;
    sg_setOwn = nil;
    sg_setLines = lines;
    sg_setSegues = segues;
    sg_setWhy = whys;
    sg_setInfo = info;
    sg_setAt = 0;
    sg_setUsedAt = CFAbsoluteTimeGetCurrent();
    sg_setContext = SGURIString(SGPlayerState().contextURI) ?: @"";
    if (queued) changed();
    else {
        NSString *first = set.firstObject;
        finishPick(sg_generation, g, info[first], first, lines[first], segues[first], whys[first],
                   nil, @"reviewed Echo picks", SGL(@"echo.preview.ready", @"Your picks are ready."));
    }
    return YES;
}
