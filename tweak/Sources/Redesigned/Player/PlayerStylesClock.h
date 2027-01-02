#pragma once
#import "Shared/Lyrics/KaraokeTiming.h"

// Styles keep the last line through instrumental breaks. The shared timing
// model already resolves simultaneous voices and late arrivals, so the next
// visible boundary is the end of that interval or the next displayed word.
static inline SGKaraokeLeadInterval SGRStyleLead(NSArray<SGKaraokeLine *> *lines,
                                                  SGKaraokeLeadInterval lead, NSInteger ms) {
    if (ms >= lead.from && ms < lead.until) return lead;
    return SGKaraokePublishedInterval(lines, ms);
}

static inline NSInteger SGRStyleWord(NSArray<SGKaraokeWord *> *parts, NSInteger ms, NSInteger *until) {
    NSInteger word = -1;
    for (SGKaraokeWord *part in parts) {
        NSInteger start = part.start;
        if (start > ms) {
            if (start < *until) *until = start;
            break;
        }
        word++;
    }
    return word;
}

static inline NSInteger SGRStyleResponse(SGKaraokeLine *response, BOOL words, NSInteger ms, NSInteger *until) {
    if (!response) return -1;
    if (words) return SGRStyleWord(response.words, ms, until);
    NSInteger start = response.start;
    if (ms >= start) return 0;
    if (start < *until) *until = start;
    return -1;
}
