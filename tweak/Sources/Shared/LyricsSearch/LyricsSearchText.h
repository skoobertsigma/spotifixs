#pragma once
#import <Foundation/Foundation.h>

// Keep the range in the original NSString, even for decomposed accents and
// multi-code-unit characters. A folded copy can have different offsets.
static inline NSRange SGFindSavedLyric(NSString *text, NSString *query) {
    if (!query.length || !text.length) return NSMakeRange(NSNotFound, 0);
    return [text rangeOfString:query options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch];
}

// A saved plain-text sheet may be one very long line. Limit the work the
// table does laying it out, without splitting a grapheme or hiding the match.
static inline NSString *SGLyricExcerpt(NSString *text, NSRange *match) {
    NSUInteger start = match->location > 90 ? match->location - 90 : 0;
    NSUInteger end = MIN(text.length, NSMaxRange(*match) + 90);
    if (!start && end == text.length) return text;
    NSRange range = [text rangeOfComposedCharacterSequencesForRange:NSMakeRange(start, end - start)];
    NSString *prefix = range.location ? @"…" : @"";
    match->location = match->location - range.location + prefix.length;
    return [NSString stringWithFormat:@"%@%@%@", prefix, [text substringWithRange:range], NSMaxRange(range) < text.length ? @"…" : @""];
}
