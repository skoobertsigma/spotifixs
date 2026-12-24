// Word timing first can keep the earlier source's line breaks even when the next
// source splits the same passage differently. Only use complete, timed words.
typedef struct {
    NSInteger start, end;
    NSUInteger offset, length;
} SGSyncWord;

// Work forwards through the song. Within the time window prefer the closest
// occurrence, and never consume a word twice or cut a syllable in half.
static NSRange syncSpan(const SGSyncWord *words, NSUInteger count, const unichar *letters,
                        NSUInteger *cursor, NSInteger start, const unichar *text, NSUInteger length) {
    const NSInteger window = 1250;
    while (*cursor < count && words[*cursor].start < start - window) (*cursor)++;
    NSRange best = NSMakeRange(NSNotFound, 0);
    NSInteger distance = window + 1;
    for (NSUInteger i = *cursor; i < count && i - *cursor < 64; i++) {
        if (words[i].start > start + window) break;
        NSInteger delta = labs(words[i].start - start);
        if (delta >= distance) continue;
        NSUInteger used = 0;
        for (NSUInteger j = i; j < count && used < length; j++) {
            SGSyncWord word = words[j];
            if ((j > i && word.start - words[j - 1].end > 2500) || word.length > length - used ||
                memcmp(letters + word.offset, text + used, word.length * sizeof(unichar))) break;
            used += word.length;
            if (used == length) {
                best = NSMakeRange(i, j - i + 1);
                distance = delta;
            }
        }
    }
    if (best.length) *cursor = NSMaxRange(best);
    return best;
}

static BOOL syncCoverage(NSUInteger rows, NSUInteger matched, NSUInteger letters,
                         NSUInteger preferred, NSUInteger timed) {
    return rows && matched * 4 >= rows * 3 && letters && letters * 4 >= MAX(preferred, timed) * 3;
}

// Keep annotated or overlapping word performances on the normal whole-sheet
// path. Put a hard ceiling on the temporary buffers and work on the main queue.
static NSArray<SGKaraokeLine *> *syncPreferredLines(NSArray<SGKaraokeLine *> *preferred,
                                                    NSArray<SGKaraokeLine *> *timed, BOOL *mismatch) {
    *mismatch = NO;
    if (!preferred.count || preferred.count > 1024 || !timed.count || timed.count > 1024) return nil;
    if (preferred.count == timed.count) {
        NSUInteger i = 0;
        while (i < timed.count && [SGKaraokeLineText(preferred[i]) isEqual:SGKaraokeLineText(timed[i])]) i++;
        if (i == timed.count) return nil; // The existing exact merge already handles this case.
    }
    NSMutableArray<SGKaraokeWord *> *beats = [NSMutableArray array];
    NSMutableData *index = [NSMutableData data], *buffer = [NSMutableData data];
    NSInteger lastEnd = 0;
    NSUInteger total = 0, wordCount = 0;
    for (SGKaraokeLine *line in timed) {
        if (line.fileOwned || line.backing || line.voice.length || line.groupNumber || line.voiceIndex ||
            line.align != SGKaraokeAlignLeading || line.pronunciation || line.translation || line.note) return nil;
        if (line.words.count > 8192 - wordCount) return nil;
        wordCount += line.words.count;
        NSString *said = SGKaraokeLineText(line);
        if (said.length > 4096) return nil;
        if (!sungLine(said)) continue;
        if (line.timing != SGKaraokeTimingWords || line.start < 0 || line.end > SGKaraokeMaxTimeMs ||
            !line.words.count) return nil;
        for (SGKaraokeWord *word in line.words) {
            if (word.start < MAX(lastEnd, line.start) || word.end <= word.start || word.end > line.end ||
                word.text.length > 1024) return nil;
            lastEnd = word.end;
            NSString *bare = SGLyricsBareText(word.text);
            if (!bare.length) continue;
            if (total + bare.length > 65536) return nil;
            SGSyncWord entry = {word.start, word.end, total, bare.length};
            [index appendBytes:&entry length:sizeof(entry)];
            [buffer increaseLengthBy:bare.length * sizeof(unichar)];
            [bare getCharacters:(unichar *)buffer.mutableBytes + total range:NSMakeRange(0, bare.length)];
            total += bare.length;
            [beats addObject:word];
        }
    }
    if (!total) return nil;

    NSMutableArray<SGKaraokeLine *> *rows = [preferred mutableCopy];
    NSUInteger cursor = 0, sung = 0, matched = 0, letters = 0, covered = 0;
    NSInteger previous = -1;
    unichar text[1024];
    for (NSUInteger i = 0; i < preferred.count; i++) {
        SGKaraokeLine *line = preferred[i];
        if (line.fileOwned || line.start <= previous || line.end <= line.start || line.end > SGKaraokeMaxTimeMs ||
            line.timing != SGKaraokeTimingLine) return nil;
        previous = line.start;
        NSString *said = SGKaraokeLineText(line);
        if (said.length > 4096) return nil;
        if (!sungLine(said)) continue;
        NSString *bare = SGLyricsBareText(said);
        if (!bare.length || bare.length > 1024 || letters + bare.length > 65536) return nil;
        [bare getCharacters:text range:NSMakeRange(0, bare.length)];
        sung++;
        letters += bare.length;
        NSRange span = syncSpan(index.bytes, beats.count, buffer.bytes, &cursor, line.start, text, bare.length);
        if (!span.length) continue;
        SGKaraokeLine *row = [line copy];
        row.words = [beats subarrayWithRange:span];
        row.start = row.words.firstObject.start;
        row.end = row.words.lastObject.end;
        row.timing = SGKaraokeTimingWords;
        row.pronunciation = nil; // Rebuild the reading against the new clocks in SGLyricsMergeTiming.
        rows[i] = row;
        matched++;
        covered += bare.length;
    }
    if (!syncCoverage(sung, matched, covered, letters, total)) {
        *mismatch = YES;
        return nil;
    }
    for (NSUInteger i = 1; i < rows.count; i++)
        if (rows[i].start < rows[i - 1].end) return nil;
    NSArray<SGKaraokeLine *> *result = SGLyricsMergeTiming(preferred, rows);
    for (NSUInteger i = 0; i < preferred.count; i++)
        if (![SGKaraokeLineText(result[i]) isEqual:SGKaraokeLineText(preferred[i])]) return nil;
    return result;
}
