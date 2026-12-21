#import "../harness-fail.h"
#import "Shared/MixDJ/MixDJPlaybackIdentity.h"
#import "Shared/MixDJ/EchoPlaylist.h"
#import "Shared/MixDJ/MixDJOpenAI.h"

static NSDictionary *response(NSArray *content) {
    return @{@"status": @"completed", @"output": @[
        @{@"type": @"reasoning"},
        @{@"type": @"message", @"role": @"assistant", @"content": content}
    ]};
}

static void checkHistory(void) {
    NSString *one = @"spotify:track:0123456789abcdefghijkl";
    NSString *two = @"spotify:track:1123456789abcdefghijkl";
    NSString *three = @"spotify:track:2123456789abcdefghijkl";
    NSString *four = @"spotify:track:3123456789abcdefghijkl";
    NSArray *tracks = @[
        @{@"uri":@"spotify:episode:0123456789abcdefghijkl", @"artist":@"Sade", @"title":@"Talk"},
        @{@"uri":@"spotify:track:0123456789abc!efghijkl", @"artist":@"Sade", @"title":@"Bad ID"},
        @{@"uri":one, @"artist":@"Air", @"title":@"Alone", @"tempo":@77},
        @{@"uri":one, @"artist":@"Air", @"title":@"Duplicate"},
        @{@"uri":two, @"artist":@"Sade", @"title":@"King", @"tempo":@135},
        @{@"uri":three, @"artist":@"Rosalía", @"title":@"Candy", @"album":@"Motomami"},
        @{@"uri":four, @"artist":@"Someone", @"title":@"Stairway"}
    ];
    SGEchoRevision *first = SGEchoHistoryRevision(tracks, @[@"3 songs with ROSALIA"], nil, @"Mix", @"Recent");
    HARNESS_CHECK(first.uris.count == 3 && [first.uris.firstObject isEqual:three]);
    HARNESS_CHECK(first.selected.count == 3 && ![first.draft[@"reply"] length]);
    [first.selected removeIndex:0];
    SGEchoRevision *slow = SGEchoHistoryRevision(tracks, @[@"slow", @"without sade"], first, @"Mix", @"Recent");
    HARNESS_CHECK(slow.uris.count == 3 && [slow.uris.firstObject isEqual:one] && ![slow.uris containsObject:two]);
    HARNESS_CHECK(![slow.selected containsIndex:[slow.uris indexOfObject:three]]);
    NSURLComponents *picker = [NSURLComponents componentsWithURL:SGEchoPlaylistPicker(slow) resolvingAgainstBaseURL:NO];
    HARNESS_CHECK([picker.scheme isEqual:@"spotify"] && [picker.path isEqual:@"add-to-playlist"]);
    HARNESS_CHECK([picker.queryItems.firstObject.name isEqual:@"entities"]);
    NSString *picked = [@[one, four] componentsJoinedByString:@","];
    HARNESS_CHECK([picker.queryItems.firstObject.value isEqual:picked]);
    // A matched draft can leave out an unchecked song entirely. Its absence
    // must not be treated as permission to add it when the next edit returns it.
    SGEchoRevision *away = SGEchoHistoryRevision(tracks, @[@"without rosalia"], first, @"Mix", @"Recent");
    HARNESS_CHECK(![away.uris containsObject:three] && away.selected.count == 3);
    SGEchoRevision *back = SGEchoHistoryRevision(tracks, @[@"rosalia"], away, @"Mix", @"Recent");
    HARNESS_CHECK([back.uris.firstObject isEqual:three] && ![back.selected containsIndex:0]);
    HARNESS_CHECK(![SGEchoPlaylistPicker(back).absoluteString containsString:three]);
    [back.selected addIndex:0];
    SGEchoRevision *again = SGEchoHistoryRevision(tracks, @[@"rosalia"], back, @"Mix", @"Recent");
    HARNESS_CHECK([again.selected containsIndex:0] && ![first.selected containsIndex:0]);
    [slow.selected removeAllIndexes];
    HARNESS_CHECK(!SGEchoPlaylistPicker(slow) && !slow.shareText);
    SGEchoRevision *fast = SGEchoHistoryRevision(tracks, @[@"faster"], nil, @"Mix", @"Recent");
    HARNESS_CHECK([fast.uris.firstObject isEqual:two] && fast.uris.count == 4);
    SGEchoRevision *album = SGEchoHistoryRevision(tracks, @[@"Motomami"], nil, @"Mix", @"Recent");
    HARNESS_CHECK([album.uris.firstObject isEqual:three]);
    SGEchoRevision *noHit = SGEchoHistoryRevision(tracks, @[@"unfamiliar"], nil, @"Mix", @"Recent");
    HARNESS_CHECK([noHit.draft[@"reply"] isEqual:@"Recent"]);
    HARNESS_CHECK(!SGEchoHistoryRevision(@[], @[@"Sade"], nil, @"Mix", @"Recent"));
}

static void checkOpenAI(void) {
    // Local fixtures only. Never read an account key or send a request.
    NSString *key = [@"sk-proj-" stringByPaddingToLength:40 withString:@"x" startingAtIndex:0];
    NSString *other = [@"sk-ant-" stringByAppendingString:key];
    HARNESS_CHECK(SGMixDJValidOpenAIKey(key));
    HARNESS_CHECK(!SGMixDJValidOpenAIKey([key stringByAppendingString:@"\r\n"]));
    HARNESS_CHECK(!SGMixDJValidOpenAIKey([@"sk-admin-" stringByAppendingString:key]));
    HARNESS_CHECK(!SGMixDJValidOpenAIKey(other));
    HARNESS_CHECK(!SGMixDJValidOpenAIKey(@""));
    NSDictionary *schema = @{@"type": @"object", @"properties": @{@"pick": @{@"type": @"integer"}},
                             @"required": @[@"pick"], @"additionalProperties": @NO};
    HARNESS_CHECK(!SGMixDJOpenAIRequest(@"Choose", schema, @"Mix", other));
    NSURLRequest *request = SGMixDJOpenAIRequest(@"Choose", schema, @"Mix", key);
    HARNESS_CHECK([request.URL.absoluteString isEqual:@"https://api.openai.com/v1/responses"]);
    HARNESS_CHECK([request.HTTPMethod isEqual:@"POST"]);
    HARNESS_CHECK([[request valueForHTTPHeaderField:@"Authorization"] isEqual:[@"Bearer " stringByAppendingString:key]]);
    HARNESS_CHECK(![request valueForHTTPHeaderField:@"x-api-key"]);
    HARNESS_CHECK(![[[NSString alloc] initWithData:request.HTTPBody encoding:NSUTF8StringEncoding] containsString:key]);
    NSDictionary *body = [NSJSONSerialization JSONObjectWithData:request.HTTPBody options:0 error:nil];
    HARNESS_CHECK([body[@"store"] isEqual:@NO] && [body[@"model"] isEqual:SGMixDJOpenAIModelID]);
    HARNESS_CHECK([body[@"input"] isEqual:@"Mix"] && [body[@"instructions"] isEqual:@"Choose"]);
    NSDictionary *format = body[@"text"][@"format"];
    HARNESS_CHECK([format[@"type"] isEqual:@"json_schema"] && [format[@"strict"] boolValue]);
    HARNESS_CHECK([format[@"schema"] isEqual:schema]);

    NSString *error = nil;
    NSDictionary *valid = response(@[@{@"type": @"output_text", @"text": @"{\"pick\":"},
                                     @{@"type": @"output_text", @"text": @"2}"}]);
    HARNESS_CHECK([SGMixDJOpenAIAnswer(valid, &error)[@"pick"] isEqual:@2] && !error);
    NSMutableDictionary *partial = [valid mutableCopy];
    partial[@"status"] = @"incomplete";
    for (id invalid in @[partial, NSNull.null, @{}, response(@[]), response(@[NSNull.null]),
                         response(@[@{@"type": @"output_text", @"text": @"[]"}]),
                         response(@[@{@"type": @"output_text", @"text": @"{bad"}]),
                         response(@[@{@"type": @"refusal", @"refusal": key}])]) {
        HARNESS_CHECK(!SGMixDJOpenAIAnswer(invalid, &error) && error.length && ![error containsString:key]);
    }
}

int main(void) {
    @autoreleasepool {
        checkOpenAI();
        checkHistory();
        NSDictionary *draft = SGEchoDraft(@{@"name": @"Focus", @"reply": @"Here is a mix.", @"songs": @[
            @" PinkPantheress | Break It Off ", @"pinkpantheress|break it off", @"bad", NSNull.null,
            @"Sade | Kiss of Life", @"Björk | Jóga", @"https://example.org | URL"]});
        NSArray *songs = draft[@"songs"];
        HARNESS_CHECK(songs.count == 3);
        SGEchoRevision *first = [[SGEchoRevision alloc] initWithDraft:draft requests:@[@"focus"] previous:nil];
        HARNESS_CHECK([first.shareText componentsSeparatedByString:@"\n"].count == 4);
        [first reviewMatches:@[@"a", @"", @"b"]];
        HARNESS_CHECK(first.selected.count == 2 && ![first.selected containsIndex:1]);
        [first.selected removeIndex:0];
        first.customName = @"Quiet afternoon";
        NSString *shared = [@"Quiet afternoon\n" stringByAppendingString:[songs[2] componentsJoinedByString:@" — "]];
        HARNESS_CHECK([first.shareText isEqual:shared]);
        HARNESS_CHECK([first.draft[@"name"] isEqual:@"Focus"]);
        SGEchoRevision *revision = first;
        for (NSUInteger i = 1; i <= 5; i++) {
            NSMutableArray *requests = [revision.messages mutableCopy];
            [requests addObject:@(i).stringValue];
            if (requests.count > 4) [requests removeObjectAtIndex:0];
            NSDictionary *edit = @{@"name": @"Another title", @"songs": songs, @"reply": @(i).stringValue};
            revision = [[SGEchoRevision alloc] initWithDraft:edit requests:requests previous:revision];
        }
        HARNESS_CHECK([revision.name isEqual:@"Quiet afternoon"] && !revision.uris && !revision.selected);
        HARNESS_CHECK(revision.messages.count == 4 && [revision.replies isEqual:revision.messages]);
        [revision reviewMatches:@[@"b", @"a", @"c"]];
        HARNESS_CHECK(revision.selected.count == 2 && ![revision.selected containsIndex:1]);
        [revision reviewMatches:@[@"", @"a", @""]];
        HARNESS_CHECK(revision.uris.count == 3 && !revision.selected.count);
        [revision.selected addIndex:1];
        SGEchoRevision *restored = [[SGEchoRevision alloc] initWithDraft:draft requests:revision.messages previous:revision];
        [restored reviewMatches:@[@"a", @"", @""]];
        HARNESS_CHECK([restored.selected containsIndex:0]);
        [revision reviewMatches:@[@"c", @"d", @"e"]];
        HARNESS_CHECK(revision.selected.count == 3);
        [revision reviewMatches:@[@"a"]];
        HARNESS_CHECK(!revision.uris && !revision.selected.count);
        [revision reviewMatches:@[@"", @"", @""]];
        HARNESS_CHECK(!revision.uris && !revision.selected.count);
        // Undo can reuse the old version verbatim, including the manual exclusion.
        HARNESS_CHECK(first.messages.count == 1 && [first.replies.firstObject isEqual:draft[@"reply"]]);
        HARNESS_CHECK(first.selected.count == 1 && [first.selected containsIndex:2]);
        HARNESS_CHECK([first.uris.lastObject isEqual:@"b"]);
        HARNESS_CHECK([draft[@"reply"] isEqual:@"Here is a mix."]);
        HARNESS_CHECK([songs[0][1] isEqual:@"Break It Off"]);
        HARNESS_CHECK(!SGEchoDraft(@{@"name": NSNull.null}));
        HARNESS_CHECK(!SGEchoDraft(@{@"name": @"Oops", @"songs": @[@"A | B"]}));

        NSString *identifier = @"0123456789abcdefghijkl";
        NSDictionary *track = @{@"id": identifier, @"name": @"Joga", @"artists": @[@{@"name": @"Björk"}]};
        NSMutableDictionary *match = [track mutableCopy];
        NSDictionary *response = @{@"tracks": @{@"items": @[NSNull.null, match]}};
        HARNESS_CHECK([SGEchoMatchedURI(response, songs[2]) isEqual:@"spotify:track:0123456789abcdefghijkl"]);
        match[@"artists"] = @[@{@"name": @"Another artist"}];
        HARNESS_CHECK(!SGEchoMatchedURI(response, songs[2]));
        match[@"artists"] = track[@"artists"];
        match[@"id"] = @"bad/id";
        HARNESS_CHECK(!SGEchoMatchedURI(response, songs[2]));
        match[@"id"] = identifier;
        match[@"is_playable"] = @NO;
        HARNESS_CHECK(!SGEchoMatchedURI(response, songs[2]));

        NSString *song = @"spotify:track:0123456789abcdefghijkl";
        NSString *playlist = @"spotify:playlist:1234567890abcdefghijkl";
        SGMixDJPlaybackIdentity pick = {song, @"q1", playlist};
        SGMixDJPlaybackIdentity playing = {[song mutableCopy], @"q1", playlist};
        SGMixDJPlaybackIdentity none = {nil, nil, nil};

        HARNESS_CHECK(SGMixDJNeedsNewSeed(100, NO, NO, NO));
        HARNESS_CHECK(!SGMixDJNeedsNewSeed(100, YES, NO, NO));
        HARNESS_CHECK(!SGMixDJNeedsNewSeed(100, NO, YES, NO));
        HARNESS_CHECK(!SGMixDJNeedsNewSeed(9, NO, NO, NO));
        HARNESS_CHECK(!SGMixDJNeedsNewSeed(45, NO, NO, YES));
        HARNESS_CHECK(SGMixDJNeedsNewSeed(100, NO, NO, YES));
        HARNESS_CHECK(SGMixDJMatchesPlayingPick(YES, NO, pick, playing));
        HARNESS_CHECK(!SGMixDJMatchesPlayingPick(NO, NO, pick, playing));
        HARNESS_CHECK(!SGMixDJMatchesPlayingPick(YES, YES, pick, playing));
        HARNESS_CHECK(!SGMixDJMatchesPlayingPick(YES, NO, none, playing));
        HARNESS_CHECK(!SGMixDJMatchesPlayingPick(YES, NO, pick, none));

        // A listener queues another copy, then switches Echo back on while it plays.
        playing.entry = @"q2";
        HARNESS_CHECK(!SGMixDJMatchesPlayingPick(NO, NO, pick, playing));
        HARNESS_CHECK(!SGMixDJMatchesPlayingPick(YES, NO, pick, playing));
        playing.entry = @"q1";
        HARNESS_CHECK(SGMixDJMatchesPlayingPick(YES, NO, pick, playing));
        playing.context = @"spotify:playlist:abcdefghijkl1234567890";
        HARNESS_CHECK(!SGMixDJMatchesPlayingPick(YES, NO, pick, playing));

        // An absent UID or context alone is not evidence of a new copy.
        playing.entry = nil;
        playing.context = nil;
        HARNESS_CHECK(SGMixDJMatchesPlayingPick(YES, NO, pick, playing));
        playing.uri = @"spotify:track:abcdefghijkl0123456789";
        HARNESS_CHECK(!SGMixDJMatchesPlayingPick(YES, NO, pick, playing));
    }
    return 0;
}
