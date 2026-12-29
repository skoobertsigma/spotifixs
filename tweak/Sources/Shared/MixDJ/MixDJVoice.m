// MixDJVoice.h says what the voice is. The DJ of a vibe is kept in SGKeyMixDJPersonas once named, so a mix keeps its
// DJ between launches; Claude is asked again at each mood change only for the line, told the name it already has.
#import <AVFoundation/AVFoundation.h>
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/PlaybackLog.h"
#import "Shared/Player/SpeedPitch.h"
#import "Shared/Player/SleepTimer.h"
#import "Shared/AutoMix/AutoMix.h"
#import "Shared/AutoMix/SGAutoMixEngine.h"
#import "Shared/AutoMix/SGAutoMixStructure.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Headers/SPTPlayer.h"
#import "MixDJ.h"
#import "MixDJClaude.h"
#import "MixDJVoice.h"
#import "MixDJAnnouncement.h"
#import "EchoStage.h"
#import "EchoStageVoice.h"
#import "MixDJVibes.h"
#import "MixDJEleven.h"
#import "MixDJVoicePicker.h"
#import "MixDJLines.h"
#import "MixDJTaste.h"
#import "EchoControls.h"

// Spotify's sound while the DJ speaks (about 10 dB down), and how long a mood line waits for Claude before the
// DJ says one of its own.
static const float kDucked = 0.3f;
static const NSTimeInterval kCloudWait = 7;
static const NSTimeInterval kDeviceMoodWait = 15;
// The music's dip before the first word, its rise after the last and the breath between them: S-shaped moves
// (SGPlayerRampGain), never a step. The old half-second slew rushed back up and was heard as the music jumping in.
static const NSTimeInterval kDip = 0.5, kRise = 1.3, kBreath = 0.25;
// Transitions between two spoken ones under "Every few songs": one, so the DJ talks at every other one. A segue said
// again plays from its saved clip, so talking more often costs no credits.
static const NSUInteger kQuietPicks = 1;

float SGMixDJVoiceGain(void) {
    return SGMixDJGainForLevel(SGInt(SGKeyMixDJVoiceLevel, 100));
}

static BOOL announceBefore(void) { return SGFlag(SGKeyMixDJAnnounceBefore, NO); }
static BOOL voiceMuted(void) { return SGMixDJTalkMode() == SGMixDJTalkOff || SGMixDJVoiceGain() == 0; }

NSArray<NSString *> *SGMixDJTalkChoices(void) {
    return @[SGL(@"common.off", @"Off"), SGL(@"settings.mixdj.moods", @"Mood changes"),
             SGL(@"settings.mixdj.few", @"Every few songs"), SGL(@"settings.mixdj.every", @"Every song")];
}

SGMixDJTalk SGMixDJTalkMode(void) {
    NSInteger mode = SGInt(SGKeyMixDJTalk, SGMixDJTalkSometimes);
    return mode >= SGMixDJTalkOff && mode <= SGMixDJTalkEverySong ? (SGMixDJTalk)mode : SGMixDJTalkSometimes;
}

#pragma mark - the DJ of a vibe

static NSUInteger stableHash(NSString *text) {
    NSUInteger hash = 5381;
    for (NSUInteger i = 0; i < text.length; i++) hash = hash * 33 + [text characterAtIndex:i];
    return hash;
}

// A vibe's mood family, from a word of its name or of the mix's description that says a mood: it sets the DJ's name
// pool, its segues and mood tease (MixDJLines.h) and, on the iPhone's voice, how fast it talks.
static NSArray<NSArray *> *familyWords(void) {
    static NSArray<NSArray *> *table;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        table = @[
            @[@[@"night", @"nights", @"late", @"midnight", @"moon", @"nocturnal"], @"night"],
            @[@[@"chill", @"lofi", @"lo-fi", @"relax", @"calm", @"sleep", @"ambient", @"focus", @"study", @"peaceful"], @"chill"],
            @[@[@"sad", @"mellow", @"heartbreak", @"melancholy", @"rainy"], @"sad"],
            @[@[@"rock", @"punk", @"metal", @"grunge", @"hardcore"], @"rock"],
            @[@[@"hip hop", @"hip-hop", @"rap", @"drill", @"trap", @"grime"], @"hiphop"],
            @[@[@"house", @"techno", @"edm", @"electronic", @"dance", @"club", @"rave", @"garage"], @"dance"],
            @[@[@"workout", @"gym", @"energy", @"upbeat", @"party", @"running", @"hype"], @"workout"],
            @[@[@"pop", @"hits"], @"pop"],
            @[@[@"jazz", @"soul", @"r&b", @"rnb", @"funk", @"blues", @"neo soul"], @"soul"],
            @[@[@"indie", @"alternative", @"shoegaze", @"dream", @"bedroom", @"dreampop"], @"indie"],
            @[@[@"country", @"folk", @"acoustic", @"americana"], @"country"],
            @[@[@"throwback", @"retro", @"classic", @"70s", @"80s", @"90s", @"00s", @"oldies"], @"throwback"],
        ];
    });
    return table;
}

static NSString *familyOfText(NSString *text) {
    NSString *lower = text.lowercaseString;
    if (!lower.length) return nil;
    NSSet<NSString *> *words = [NSSet setWithArray:[lower componentsSeparatedByCharactersInSet:NSCharacterSet.alphanumericCharacterSet.invertedSet]];
    for (NSArray *row in familyWords()) {
        for (NSString *word in row[0]) {
            BOOL phrase = [word rangeOfCharacterFromSet:NSCharacterSet.alphanumericCharacterSet.invertedSet].location != NSNotFound;
            if (phrase ? [lower containsString:word] : [words containsObject:word]) return row[1];
        }
    }
    return nil;
}

// What the hub or Claude said of a mix or made vibe ("Sade, Erykah Badu and more").
static NSString *detailOf(NSString *uri) {
    if (!uri) return nil;
    for (NSDictionary *mix in [SGMixDJKnownMixes() arrayByAddingObjectsFromArray:SGMixDJMadeVibes()]) {
        if ([mix[@"uri"] isEqualToString:uri] && [mix[@"detail"] isKindOfClass:NSString.class]) return mix[@"detail"];
    }
    return nil;
}

// A mix's family once its sound decided it (a Daily Mix, Discover Weekly: names that say no mood), kept so it never flips.
static NSString *const kFamiliesKey = @"spotifyglass.mixdj.families";

// A made vibe's family as it was made (MixDJVibes.h: the phone's own vibes carry one from their songs' sound), nil for
// any other vibe or one made without it.
static NSString *madeFamily(NSString *uri) {
    if (!SGMixDJIsMadeVibe(uri)) return nil;
    static NSSet<NSString *> *known;
    if (!known) {
        NSMutableSet<NSString *> *families = [NSMutableSet setWithObject:@"generic"];
        for (NSArray *row in familyWords()) [families addObject:row[1]];
        known = families;
    }
    for (NSDictionary *vibe in SGMixDJMadeVibes()) {
        if (![vibe[@"uri"] isEqualToString:uri]) continue;
        id family = vibe[@"family"];
        return [family isKindOfClass:NSString.class] && [known containsObject:family] ? family : nil;
    }
    return nil;
}

// The family that names the DJ: the one the vibe was made with, else its name's or its description's, never the sound
// read later. A DJ the iPhone names is kept the first time it is used (personaFor), so the made family, which drifts as
// the phone's vibes are made again, names it once: the name it had before DJs were kept, so no DJ is renamed by keeping
// them. The sound shapes only its pace and segues (familyOf).
static NSString *namingFamily(NSString *uri, NSString *vibeName) {
    return madeFamily(uri) ?: familyOfText(vibeName) ?: familyOfText(detailOf(uri)) ?: @"generic";
}

// The vibe's family: as it was made, by its name, its description, then its sound (the median tempo and loudness of its songs read so
// far, SGMixDJVibeSound), kept once the sound decides; "generic" until something does.
static NSString *familyOf(NSString *uri, NSString *vibeName) {
    if (!uri) return @"generic";
    // Made with one (the phone's vibes, from their songs' sound): it is right from the first line and follows the songs
    // each time the vibe is made again.
    NSString *made = madeFamily(uri);
    if (made) return made;
    NSString *named = familyOfText(vibeName) ?: familyOfText(detailOf(uri));
    if (named) return named;
    // The phone's own vibes (From your listening) keep their URI while their songs change daily: their mood is decided
    // again each day, not kept from the first.
    NSString *key = [uri hasPrefix:@"spotifix:vibe:"] ? [uri stringByAppendingFormat:@"@%ld", (long)(NSDate.date.timeIntervalSince1970 / 86400)] : uri;
    NSDictionary *kept = [NSUserDefaults.standardUserDefaults dictionaryForKey:kFamiliesKey];
    if ([kept[key] isKindOfClass:NSString.class]) return kept[key];
    // The sound is looked at again a minute later at most while it does not decide.
    static NSString *lookedFor;
    static NSDate *lookedAt;
    if ([lookedFor isEqualToString:uri] && -lookedAt.timeIntervalSinceNow < 60) return @"generic";
    lookedFor = uri;
    lookedAt = NSDate.date;
    NSDictionary *sound = SGMixDJVibeSound(uri);
    if (!sound[@"tempo"] || !sound[@"loudness"]) return @"generic";
    double tempo = [sound[@"tempo"] doubleValue], loudness = [sound[@"loudness"] doubleValue];
    NSString *family = loudness < -11 || (tempo < 92 && loudness < -8) ? @"chill" : tempo > 122 && loudness > -7 ? @"dance" : @"generic";
    NSMutableDictionary *all = [kept mutableCopy] ?: [NSMutableDictionary dictionary];
    if (all.count > 200) [all removeAllObjects];
    all[key] = family;
    [NSUserDefaults.standardUserDefaults setObject:all forKey:kFamiliesKey];
    SGMixDJNote([NSString stringWithFormat:@"the mood of %@ by its sound (median %.0f BPM, %.1f dB): %@", vibeName ?: uri, tempo, loudness, family]);
    return family;
}

NSString *SGMixDJFamily(void) {
    return familyOf(SGMixDJVibeURI(), SGMixDJVibeName());
}

// Three DJs to each family, {name, voice}; the vibe's URI chooses among them, so two Daily Mixes get two DJs.
static NSDictionary<NSString *, NSArray<NSArray<NSString *> *> *> *namePools(void) {
    return @{
        @"night": @[@[@"Velvet", @"female"], @[@"Nyx", @"female"], @[@"Midnight", @"male"]],
        @"chill": @[@[@"Luna", @"female"], @[@"Drift", @"male"], @[@"Haze", @"female"]],
        @"sad": @[@[@"Grey", @"male"], @[@"Rain", @"female"], @[@"Ash", @"male"]],
        @"rock": @[@[@"Rex", @"male"], @[@"Jett", @"female"], @[@"Slate", @"male"]],
        @"hiphop": @[@[@"Blaze", @"male"], @[@"Kash", @"male"], @[@"Lyric", @"female"]],
        @"dance": @[@[@"Pulse", @"female"], @[@"Strobe", @"male"], @[@"Volt", @"male"]],
        @"workout": @[@[@"Nova", @"female"], @[@"Bolt", @"male"], @[@"Rush", @"female"]],
        @"pop": @[@[@"Sunny", @"female"], @[@"Kiki", @"female"], @[@"Leo", @"male"]],
        @"soul": @[@[@"Satin", @"male"], @[@"Honey", @"female"], @[@"Smoke", @"male"]],
        @"indie": @[@[@"Indigo", @"female"], @[@"Fern", @"female"], @[@"Milo", @"male"]],
        @"country": @[@[@"Willow", @"female"], @[@"Dusty", @"male"], @[@"Clay", @"male"]],
        @"throwback": @[@[@"Max", @"male"], @[@"Roxy", @"female"], @[@"Duke", @"male"]],
        @"generic": @[@[@"Juno", @"female"], @[@"Kit", @"male"], @[@"Sol", @"male"], @[@"Ivy", @"female"], @[@"Ace", @"male"], @[@"Skye", @"female"]],
    };
}

// The DJ of a vibe no brain named: one of its family's names, the same for the same vibe; Echo while following the song.
// `local` marks it as the DJ's own (its voice, pitch and pace are its own on the iPhone).
static NSDictionary *localPersona(NSString *uri, NSString *vibeName) {
    if (!uri) return @{@"name": @"Echo", @"voice": @"female", @"local": @YES, @"family": @"generic"};
    NSArray<NSArray<NSString *> *> *pool = namePools()[namingFamily(uri, vibeName)] ?: namePools()[@"generic"];
    NSArray<NSString *> *pick = pool[stableHash(uri) % pool.count];
    return @{@"name": pick[0], @"voice": pick[1], @"local": @YES, @"family": familyOf(uri, vibeName)};
}

static NSDictionary *storedPersona(NSString *uri) {
    NSDictionary *all = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyMixDJPersonas];
    NSDictionary *persona = all[uri ?: @""];
    if (![persona isKindOfClass:NSDictionary.class] || ![persona[@"name"] isKindOfClass:NSString.class] || ![persona[@"name"] length]) return nil;
    return persona;
}

static void storePersona(NSString *uri, NSString *name, NSString *voice) {
    NSMutableDictionary *all = [[NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyMixDJPersonas] mutableCopy] ?: [NSMutableDictionary dictionary];
    NSMutableDictionary *persona = [@{@"name": name, @"voice": [voice isEqualToString:@"male"] ? @"male" : @"female"} mutableCopy];
    // Its lines stay with the same DJ.
    NSDictionary *was = all[uri ?: @""];
    if ([was isKindOfClass:NSDictionary.class] && [was[@"name"] isEqual:name]) {
        if ([was[@"lines"] isKindOfClass:NSArray.class]) persona[@"lines"] = was[@"lines"];
        if ([was[@"segues"] isKindOfClass:NSArray.class]) persona[@"segues"] = was[@"segues"];
    }
    all[uri ?: @""] = persona;
    [NSUserDefaults.standardUserDefaults setObject:all forKey:SGKeyMixDJPersonas];
    SGPrefsChanged();
}

// A vibe's DJ keeps its last few mood lines (kMoodLines); once it has them it says one of those again, whose clip is
// saved, rather than asking Claude and ElevenLabs for a new one.
static const NSUInteger kMoodLines = 3;

static NSArray<NSString *> *moodLines(NSString *uri) {
    NSArray *lines = storedPersona(uri)[@"lines"];
    return [lines isKindOfClass:NSArray.class] ? lines : @[];
}

static void keepMoodLine(NSString *uri, NSString *line) {
    NSMutableDictionary *all = [[NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyMixDJPersonas] mutableCopy];
    NSMutableDictionary *persona = [all[uri ?: @""] mutableCopy];
    if (!persona) return;
    NSMutableArray<NSString *> *lines = [moodLines(uri) mutableCopy];
    if ([lines containsObject:line]) return;
    [lines addObject:line];
    while (lines.count > kMoodLines) [lines removeObjectAtIndex:0];
    persona[@"lines"] = lines;
    all[uri ?: @""] = persona;
    [NSUserDefaults.standardUserDefaults setObject:all forKey:SGKeyMixDJPersonas];
    SGPrefsChanged();
}

// What a vibe's DJ says between songs (Claude writes eight with the DJ's name): no song in them, so each is recorded once
// and said again with any song, at no cost.
static NSArray<NSString *> *seguesOf(NSString *uri) {
    NSArray *segues = storedPersona(uri)[@"segues"];
    NSMutableArray<NSString *> *kept = [NSMutableArray array];
    for (id segue in [segues isKindOfClass:NSArray.class] ? segues : @[]) if ([segue isKindOfClass:NSString.class] && [segue length]) [kept addObject:segue];
    return kept;
}

static void keepSegues(NSString *uri, id said) {
    NSMutableArray<NSString *> *segues = [NSMutableArray array];
    for (id segue in [said isKindOfClass:NSArray.class] ? said : @[]) {
        if (![segue isKindOfClass:NSString.class] || segues.count >= 8) continue;
        NSString *line = [segue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        // A digit is most likely a year or a song's number, which would not fit every song.
        if (line.length < 4 || line.length > 90 || [line rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet].location != NSNotFound) continue;
        if (![segues containsObject:line]) [segues addObject:line];
    }
    if (segues.count < 3) return;
    NSMutableDictionary *all = [[NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyMixDJPersonas] mutableCopy];
    NSMutableDictionary *persona = [all[uri ?: @""] mutableCopy];
    if (!persona) return;
    persona[@"segues"] = segues;
    all[uri ?: @""] = persona;
    [NSUserDefaults.standardUserDefaults setObject:all forKey:SGKeyMixDJPersonas];
    SGPrefsChanged();
}

// Keeps the iPhone's DJ `local` for the vibe, so it is the same DJ, voice and all, ever after (a brain told its name keeps it).
static void keepLocalPersona(NSString *uri, NSString *vibeName, NSDictionary *local, NSString *why) {
    if (!uri || !local[@"name"] || !local[@"voice"]) return;
    NSMutableDictionary *all = [[NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyMixDJPersonas] mutableCopy] ?: [NSMutableDictionary dictionary];
    all[uri] = @{@"name": local[@"name"], @"voice": local[@"voice"], @"local": @YES};
    [NSUserDefaults.standardUserDefaults setObject:all forKey:SGKeyMixDJPersonas];
    SGPrefsChanged();
    SGMixDJNote([NSString stringWithFormat:@"the DJ of %@ is %@ (%@ voice), named on the iPhone and kept%@", vibeName ?: uri, local[@"name"],
                 local[@"voice"], why ?: @""]);
}

// The vibe's DJ: the one stored for it (named by a brain, or by the iPhone the first time it was used without one or
// while Claude was on hold), else the iPhone's own. A DJ the iPhone named is kept the first time, so it is the same DJ,
// voice and all, ever after; its pace still follows the vibe's family as it is now.
static NSDictionary *personaFor(NSString *uri, NSString *vibeName) {
    NSDictionary *stored = storedPersona(uri);
    if (stored && ![stored[@"local"] boolValue]) return stored;
    NSDictionary *local = localPersona(uri, vibeName);
    if (stored) {
        NSMutableDictionary *kept = [stored mutableCopy];
        kept[@"family"] = local[@"family"];
        return kept;
    }
    // With a brain, the brain names it at the first mood change (SGMixDJMoodChanged); until then the iPhone's stands in.
    if (uri && !SGMixDJHasBrain()) keepLocalPersona(uri, vibeName, local, nil);
    return local;
}

NSString *SGMixDJPersonaName(void) {
    return personaFor(SGMixDJVibeURI(), SGMixDJVibeName())[@"name"];
}

// A name Claude gave, held to a DJ name: one or two words of letters, without "DJ" in front.
static NSString *cleanName(id said) {
    if (![said isKindOfClass:NSString.class]) return nil;
    NSString *name = [said stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([name.lowercaseString hasPrefix:@"dj "]) name = [name substringFromIndex:3];
    name = [name stringByTrimmingCharactersInSet:[NSCharacterSet.letterCharacterSet invertedSet]];
    NSMutableCharacterSet *allowed = [NSMutableCharacterSet letterCharacterSet];
    [allowed addCharactersInString:@" -'"];
    if (!name.length || name.length > 18 || [name rangeOfCharacterFromSet:allowed.invertedSet].location != NSNotFound) return nil;
    if ([name componentsSeparatedByString:@" "].count > 2) return nil;
    return name;
}

#pragma mark - what is said

// Titles and vibes as they are said: SGMixDJSpokenTitle and SGMixDJSpokenVibe (MixDJLines.h).
#define spokenTitle SGMixDJSpokenTitle
#define spokenVibe SGMixDJSpokenVibe

// A line as it is said: the symbols Claude might still use read as words or left out.
static NSString *speakable(NSString *text) {
    NSString *said = [text stringByReplacingOccurrencesOfString:@"&" withString:@" and "];
    for (NSString *symbol in @[@"→", @"—", @"–", @"·", @"\"", @"“", @"”", @"*", @"#", @"_"])
        said = [said stringByReplacingOccurrencesOfString:symbol withString:[symbol isEqualToString:@"—"] || [symbol isEqualToString:@"–"] ? @", " : @" "];
    said = [said stringByReplacingOccurrencesOfString:@"\\s+" withString:@" " options:NSRegularExpressionSearch range:NSMakeRange(0, said.length)];
    return [said stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static NSString *anyOf(NSArray<NSString *> *lines) {
    return lines[arc4random_uniform((uint32_t)lines.count)];
}

// The DJ's own mood line, without Claude: now and then the time of day, an opener, the DJ and the vibe, and the
// family's tease. Each its own sentence, so all but the one naming the vibe are recorded once on ElevenLabs.
static NSString *localMoodLine(NSString *djName, NSString *vibeName, NSString *uri) {
    NSMutableArray<NSString *> *sentences = [NSMutableArray array];
    NSInteger hour = [NSCalendar.currentCalendar component:NSCalendarUnitHour fromDate:NSDate.date];
    if (arc4random_uniform(10) < 3) {
        NSString *time = hour >= 22 || hour < 4 ? @"Late one, huh." : hour >= 5 && hour < 11 ? @"Morning." : hour >= 17 ? @"Evening." : nil;
        if (time) [sentences addObject:time];
    }
    [sentences addObject:anyOf(@[@"Alright, time to mix it up.", @"Okay, let's switch it up.", @"New mood, coming right up.",
                                 @"Alright, changing gears.", @"Let's shake things up."])];
    if (!uri) {
        [sentences addObject:[NSString stringWithFormat:@"%@ here. I'll follow the songs wherever they take us.", djName]];
        return [sentences componentsJoinedByString:@" "];
    }
    [sentences addObject:[NSString stringWithFormat:@"%@ here, taking you into %@.", djName, spokenVibe(vibeName)]];
    NSString *tease = SGMixDJFamilyTease(familyOf(uri, vibeName));
    if (tease) [sentences addObject:tease];
    return [sentences componentsJoinedByString:@" "];
}

#pragma mark - the voice

// The list is read again after a few minutes, for a voice downloaded meanwhile; reading it takes a moment.
static NSArray<AVSpeechSynthesisVoice *> *englishVoices(void) {
    static NSArray<AVSpeechSynthesisVoice *> *kept;
    static NSDate *keptAt;
    if (kept && -keptAt.timeIntervalSinceNow < 300) return kept;
    NSString *here = AVSpeechSynthesisVoice.currentLanguageCode ?: @"en-US";
    NSMutableArray<AVSpeechSynthesisVoice *> *voices = [NSMutableArray array];
    for (AVSpeechSynthesisVoice *voice in AVSpeechSynthesisVoice.speechVoices) {
        // The novelty voices (Bubbles, Zarvox…) and the robotic Eloquence ones are no DJ's.
        if (![voice.language hasPrefix:@"en"] || [voice.identifier containsString:@"speech.synthesis"] ||
            [voice.identifier containsString:@"eloquence"]) continue;
        [voices addObject:voice];
    }
    [voices sortUsingComparator:^NSComparisonResult(AVSpeechSynthesisVoice *a, AVSpeechSynthesisVoice *b) {
        if (a.quality != b.quality) return a.quality > b.quality ? NSOrderedAscending : NSOrderedDescending;
        BOOL ah = [a.language isEqualToString:here], bh = [b.language isEqualToString:here];
        if (ah != bh) return ah ? NSOrderedAscending : NSOrderedDescending;
        return [a.name compare:b.name];
    }];
    kept = voices;
    keptAt = NSDate.date;
    return voices;
}

static AVSpeechSynthesisVoice *chosenVoice(void) {
    NSString *identifier = [NSUserDefaults.standardUserDefaults stringForKey:SGKeyMixDJVoice];
    return identifier.length ? [AVSpeechSynthesisVoice voiceWithIdentifier:identifier] : nil;
}

// The chosen voice, else, for the DJ's own (`persona[local]`), one of the best quality installed of its kind, the same
// for the same name, so each vibe's DJ sounds its own; else the best installed English voice of the DJ's kind: quality
// first, then the kind, then the phone's own English.
static AVSpeechSynthesisVoice *voiceFor(NSDictionary *persona) {
    AVSpeechSynthesisVoice *chosen = chosenVoice();
    if (chosen) return chosen;
    NSString *kind = persona[@"voice"];
    AVSpeechSynthesisVoiceGender want = [kind isEqualToString:@"male"] ? AVSpeechSynthesisVoiceGenderMale : AVSpeechSynthesisVoiceGenderFemale;
    NSArray<AVSpeechSynthesisVoice *> *voices = englishVoices();
    if ([persona[@"local"] boolValue] && voices.count) {
        AVSpeechSynthesisVoiceQuality best = voices.firstObject.quality;   // sorted best first
        NSMutableArray<AVSpeechSynthesisVoice *> *pool = [NSMutableArray array], *kindPool = [NSMutableArray array];
        for (AVSpeechSynthesisVoice *voice in voices) {
            if (voice.quality != best) continue;
            [pool addObject:voice];
            if (voice.gender == want) [kindPool addObject:voice];
        }
        NSArray<AVSpeechSynthesisVoice *> *from = kindPool.count ? kindPool : pool;
        return from[stableHash(persona[@"name"] ?: @"") % from.count];
    }
    NSString *here = AVSpeechSynthesisVoice.currentLanguageCode ?: @"en-US";
    AVSpeechSynthesisVoice *best;
    NSInteger bestScore = NSIntegerMin;
    for (AVSpeechSynthesisVoice *voice in englishVoices()) {
        NSInteger score = voice.quality * 10 + (voice.gender == want ? 5 : 0) + ([voice.language isEqualToString:here] ? 2 : 0);
        if (score > bestScore) {
            best = voice;
            bestScore = score;
        }
    }
    return best ?: [AVSpeechSynthesisVoice voiceWithLanguage:here];
}

static NSString *qualityName(AVSpeechSynthesisVoice *voice) {
    if (@available(iOS 16.0, *)) {
        if (voice.quality == AVSpeechSynthesisVoiceQualityPremium) return @"Premium";
    }
    return voice.quality == AVSpeechSynthesisVoiceQualityEnhanced ? @"Enhanced" : nil;
}

static NSString *describeVoice(AVSpeechSynthesisVoice *voice) {
    NSString *quality = qualityName(voice);
    return quality ? [NSString stringWithFormat:@"%@ (%@)", voice.name, quality] : voice.name;
}

NSString *SGMixDJVoiceName(void) {
    if (SGMixDJElevenHasKey()) return SGMixDJElevenVoiceName();
    AVSpeechSynthesisVoice *chosen = chosenVoice();
    return chosen ? describeVoice(chosen) : @"Automatic";
}

#pragma mark - speaking

// An aside is a steer's confirmation, the hello or a fixed line after skips: it gives way to a pick's line (dropAsides).
typedef NS_ENUM(NSInteger, SGMixDJSaid) { SGMixDJSaidMood, SGMixDJSaidPick, SGMixDJSaidAside };

// One voice at a time: the iPhone's speech, or ElevenLabs' clips played in turn. Spotify's sound dips while either
// sounds and comes back a moment after the last.
@interface SGMixDJSpeaker : NSObject <AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate>
@property (nonatomic, strong) AVSpeechSynthesizer *synthesizer;
@property (nonatomic, strong) AVAudioPlayer *player;
@property (nonatomic, strong) SGEchoStageVoice *stageVoice;
@property (nonatomic) BOOL clipOn;                               // a clip is playing, or about to (it starts late)
@property (nonatomic) SGMixDJSaid playing;                       // what the clip playing is
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *clips;   // {data, what}, to play after it
@property (nonatomic) NSUInteger epoch;                          // moved by a stop: lines on their way are dropped
@property (nonatomic) BOOL ducked;
@property (nonatomic) SGMixDJSaid saying;                        // what the iPhone's voice is saying
@property (nonatomic) NSUInteger utterances;
@property (nonatomic) NSUInteger settles;                        // moved by each wait to bring the music back
@property (nonatomic) NSUInteger holds;                          // lines waiting to start once an aside has gone quiet: the
                                                                 // music stays down for them (speakLine; each lets go itself)
@property (nonatomic, copy) NSString *line;                      // the sentence sounding now, for the screen
@property (nonatomic) CFAbsoluteTime speechEnds;                 // about when the iPhone's voice is done with what it has
- (BOOL)sounding;
@end

static SGMixDJSpeaker *speaker(void);
static void speakNormally(AVSpeechUtterance *utterance, SGMixDJSaid what);
static NSString *withoutTags(NSString *text);

NSNotificationName const SGMixDJSpeakingNotification = @"SGMixDJSpeakingNotification";
static BOOL sg_onAir;
static NSString *sg_onAirLine;
// Moved as each sentence starts sounding, so a sentence said again (a sample tried twice) is still news.
static NSUInteger sg_sentences, sg_sentencesPosted;

BOOL SGMixDJSpeaking(void) {
    return sg_onAir;
}

NSString *SGMixDJSpokenLine(void) {
    return sg_onAir ? sg_onAirLine : nil;
}

// Called after anything that can start or stop the voice (all on main): the screens hear only of a change or a new
// sentence, so a sentence following another keeps the meter going without a flicker between them.
static void onAir(void) {
    SGMixDJSpeaker *s = speaker();
    BOOL speaking = s.sounding;
    NSString *line = speaking ? s.line : nil;
    if (speaking == sg_onAir && (line == sg_onAirLine || [line isEqualToString:sg_onAirLine]) && sg_sentencesPosted == sg_sentences) return;
    sg_sentencesPosted = sg_sentences;
    sg_onAir = speaking;
    sg_onAirLine = [line copy];
    [NSNotificationCenter.defaultCenter postNotificationName:SGMixDJSpeakingNotification object:nil];
}

// Moved by a new pick, a stop or a pause: a line waiting for its moment (AutoMix's blend) is dropped.
static NSUInteger sg_cue;
// A pick's line waiting for its moment (AutoMix's blend, or the old song's end), under the sg_cue it was set for.
static BOOL sg_waiting;
static NSUInteger sg_waitingCue;
// The pick whose line began over the old song's end (talkUpPick): it goes on as the pick starts. Let go by any stop.
static NSString *sg_saidEarly;

BOOL SGMixDJPickTalkWaiting(void) {
    return sg_waiting && sg_waitingCue == sg_cue;
}

// Spotify's sound dips under the voice, unless a sleep timer has the gain (the mod's or Spotify's own fading).
static void duckDown(void) {
    SGMixDJSpeaker *s = speaker();
    if (s.ducked) return;
    if (SGSleepTimerHoldsGain()) {
        static NSDate *noted;
        if (!noted || -noted.timeIntervalSinceNow > 60) SGMixDJNote(@"a sleep timer has the music's volume; the DJ talks without the dip");
        noted = NSDate.date;
        return;
    }
    s.ducked = YES;
    SGPlayerRampGain(kDucked, kDip);
}

static void comeBack(NSTimeInterval rise) {
    SGMixDJSpeaker *s = speaker();
    if (!s.ducked) return;
    s.ducked = NO;
    if (!SGSleepTimerHoldsGain()) SGPlayerRampGain(1, rise);
}

// The first of `times` (a song's bars or beats, seconds into it) between `earliest` and `latest` seconds from now, as
// seconds from now; -1 when none is there.
static NSTimeInterval firstBetween(const double *times, int count, double at, NSTimeInterval earliest, NSTimeInterval latest) {
    for (int i = 0; i < count; i++) {
        double until = times[i] - at;
        if (until > latest) break;
        if (until >= earliest) return until;
    }
    return -1;
}

// When the music's rise should end, in seconds from now, so it lands on the song's downbeat (a bar's start by Spotify's
// analysis, SGAutoMixStructure.h), else on a beat; -1 without the song's map, at another speed, or with neither in
// reach. The position is the one heard: AutoMix answers it during a blend.
static NSTimeInterval landingFromNow(void) {
    SPTPlayerState *state = SGPlayerState();
    if (!state || state.isPaused || fabs(SGPlayerSpeed() - 1) > 0.01) return -1;
    SGAutoMixSongMap map;
    if (!SGAutoMixStructureMap(SGAutoMixTrackID(SGURIString(state.track.URI)), &map)) return -1;
    if (state.duration > 0 && fabs(map.duration - state.duration) >= 2) return -1;
    double at = state.positionAsOfTimestamp;
    if (state.timestamp) at += MAX(0, -state.timestamp.timeIntervalSinceNow);
    NSTimeInterval bar = firstBetween(map.bar, map.bars, at, kBreath + 0.9, kBreath + 2.4);
    return bar > 0 ? bar : firstBetween(map.beat, map.beats, at, kBreath + 1.0, kBreath + 1.8);
}

@implementation SGMixDJSpeaker

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _synthesizer = [AVSpeechSynthesizer new];
    // Spotify's own session, as it is: a separate one would interrupt the music.
    _synthesizer.usesApplicationAudioSession = YES;
    _synthesizer.delegate = self;
    _clips = [NSMutableArray array];
    return self;
}

- (BOOL)sounding {
    return self.synthesizer.isSpeaking || self.clipOn || self.clips.count;
}

// The music comes back a breath after the last sentence, unless another one starts by then, rising over kRise; with
// the song's map the rise is stretched or shortened to end on a downbeat, so the music lands back on the one the way a
// radio DJ lets it in, not somewhere mid-bar.
- (void)settled {
    NSUInteger settle = ++self.settles;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kBreath * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (settle != self.settles || self.sounding || !self.ducked || self.holds) return;
        NSTimeInterval landing = landingFromNow();
        NSTimeInterval rise = landing > 0 ? landing : kRise;
        SGMixDJNote(landing > 0 ? [NSString stringWithFormat:@"music back up over %.1f s, onto the song's downbeat", rise]
                                : [NSString stringWithFormat:@"music back up over %.1f s", rise]);
        comeBack(rise);
    });
}

- (void)playNext {
    if (self.clipOn || self.synthesizer.isSpeaking) return;
    self.player = nil;
    while (self.clips.count) {
        NSDictionary *clip = self.clips.firstObject;
        [self.clips removeObjectAtIndex:0];
        SGMixDJSaid kind = [clip[@"what"] integerValue];
        AVSpeechUtterance *speech = clip[@"speech"];
        if (SGEchoVoiceVenue() && ![clip[@"plain"] boolValue]) {
            SGEchoStageVoice *stage = [SGEchoStageVoice new];
            self.stageVoice = stage;
            self.playing = kind;
            self.clipOn = YES;
            __weak typeof(self) weak = self;
            [stage prepare:speech recording:clip[@"data"] ready:^NSTimeInterval {
                NSTimeInterval wait = weak.ducked ? 0.05 : kDip;
                duckDown();
                weak.line = clip[@"text"];
                sg_sentences++;
                onAir();
                return wait;
            } done:^(BOOL played) {
                typeof(self) current = weak;
                if (!current) return;
                current.clipOn = NO;
                current.stageVoice = nil;
                if (!played) {
                    NSMutableDictionary *retry = [clip mutableCopy];
                    retry[@"plain"] = @YES;
                    [current.clips insertObject:retry atIndex:0];
                }
                [current playNext];
            }];
            return;
        }
        if (speech) { speakNormally(speech, kind); return; }
        NSError *error;
        AVAudioPlayer *player = [[AVAudioPlayer alloc] initWithData:clip[@"data"] error:&error];
        if (!player) {
            SGMixDJNote([NSString stringWithFormat:@"the DJ's clip would not play: %@", error.localizedDescription]);
            continue;
        }
        player.delegate = self;
        player.volume = SGMixDJVoiceGain();
        [player prepareToPlay];
        self.player = player;
        self.playing = [clip[@"what"] integerValue];
        self.line = clip[@"text"];
        // The music dips first (half a second), then the DJ speaks; a sentence after another follows at once.
        NSTimeInterval wait = self.ducked ? 0.05 : kDip;
        duckDown();
        if (![player playAtTime:player.deviceCurrentTime + wait] && ![player play]) {
            SGMixDJNote(@"the DJ's clip would not start");
            continue;
        }
        self.clipOn = YES;
        sg_sentences++;
        // Should the player never report the end, the next clip and the music still come.
        NSTimeInterval most = player.duration + 3;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(most * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (self.player == player && self.clipOn) {
                self.clipOn = NO;
                [self playNext];
            }
        });
        onAir();
        return;
    }
    [self settled];
    onAir();
}

- (void)clipEnded:(AVAudioPlayer *)player {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (player != self.player) return;
        self.clipOn = NO;
        [self playNext];
    });
}

- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)flag {
    [self clipEnded:player];
}

- (void)audioPlayerDecodeErrorDidOccur:(AVAudioPlayer *)player error:(NSError *)error {
    [self clipEnded:player];
}

- (void)speechSynthesizer:(AVSpeechSynthesizer *)synthesizer didStartSpeechUtterance:(AVSpeechUtterance *)utterance {
    NSString *said = utterance.speechString;
    dispatch_async(dispatch_get_main_queue(), ^{
        duckDown();
        self.line = said;
        sg_sentences++;
        onAir();
    });
}

- (void)speechSynthesizer:(AVSpeechSynthesizer *)synthesizer didFinishSpeechUtterance:(AVSpeechUtterance *)utterance {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.clips.count) [self playNext];
        else [self settled];
        onAir();
    });
}

- (void)speechSynthesizer:(AVSpeechSynthesizer *)synthesizer didCancelSpeechUtterance:(AVSpeechUtterance *)utterance {
    dispatch_async(dispatch_get_main_queue(), ^{
        // An aside stopped for a pick's line whose clips are lined up: they play now.
        if (self.clips.count) [self playNext];
        else [self settled];
        onAir();
    });
}

@end

static SGMixDJSpeaker *speaker(void) {
    static SGMixDJSpeaker *shared;
    if (!shared) {
        shared = [SGMixDJSpeaker new];
        [NSNotificationCenter.defaultCenter addObserverForName:SGSleepTimerFadeBeganNotification object:nil queue:nil
            usingBlock:^(NSNotification *note) { SGMixDJHush(); }];
    }
    return shared;
}

static void stopSpeaking(void) {
    SGMixDJSpeaker *s = speaker();
    s.epoch++;
    sg_cue++;
    sg_saidEarly = nil;
    [s.clips removeAllObjects];
    [s.stageVoice stop];
    s.stageVoice = nil;
    [s.player stop];
    s.player = nil;
    s.clipOn = NO;
    if (s.synthesizer.isSpeaking) [s.synthesizer stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
    [s settled];
    onAir();
}

// Talk about a song stops: the song it was about has gone. A mood line goes on.
static void stopPickTalk(void) {
    SGMixDJSpeaker *s = speaker();
    sg_cue++;
    NSMutableArray<NSDictionary *> *kept = [NSMutableArray array];
    for (NSDictionary *clip in s.clips) if ([clip[@"what"] integerValue] != SGMixDJSaidPick) [kept addObject:clip];
    s.clips = kept;
    if (s.clipOn && s.playing == SGMixDJSaidPick) {
        [s.stageVoice stop];
        s.stageVoice = nil;
        [s.player stop];
        s.player = nil;
        s.clipOn = NO;
        [s playNext];
    }
    if (s.synthesizer.isSpeaking && s.saying == SGMixDJSaidPick) {
        [s.synthesizer stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
        [s settled];
    }
    onAir();
}

// An aside giving way to a pick's line is never cut mid-word: the sentence sounding finishes when this little of it is
// left, else ElevenLabs' clip fades out over kAsideFade and the iPhone's voice stops at the end of its word.
static const NSTimeInterval kAsideFinish = 1.2, kAsideFade = 0.3;

// What is left of the aside sounding now, in seconds (0 when none sounds), and whether it is ElevenLabs' clip.
static NSTimeInterval asideLeft(BOOL *clip) {
    SGMixDJSpeaker *s = speaker();
    if (clip) *clip = NO;
    if (s.clipOn && (s.player || s.stageVoice) && s.playing == SGMixDJSaidAside) {
        if (s.stageVoice) {
            if (clip) *clip = YES;
            return s.stageVoice.remaining;
        }
        if (clip) *clip = YES;
        return MAX(0.01, s.player.duration - s.player.currentTime);
    }
    if (s.synthesizer.isSpeaking && s.saying == SGMixDJSaidAside) return MAX(0.01, s.speechEnds - CFAbsoluteTimeGetCurrent());
    return 0;
}

// How long the aside sounding now takes to go quiet once it gives way: the rest of its sentence when that is short,
// else its fade (or the end of the word the iPhone's voice is on).
static NSTimeInterval asideTail(void) {
    NSTimeInterval left = asideLeft(NULL);
    return left <= 0 ? 0 : left <= kAsideFinish ? left : kAsideFade + 0.1;
}

// How long what the DJ is saying, or has lined up, still runs; of an aside only what it takes to give way (dropAsides):
// a pick's line set off now starts after it.
static NSTimeInterval busyFor(void) {
    SGMixDJSpeaker *s = speaker();
    NSTimeInterval left = asideTail();
    if (s.stageVoice && s.playing != SGMixDJSaidAside) left += s.stageVoice.remaining;
    if (s.clipOn && s.player && s.playing != SGMixDJSaidAside) left += MAX(0, s.player.duration - s.player.currentTime);
    for (NSDictionary *clip in s.clips) if ([clip[@"what"] integerValue] != SGMixDJSaidAside) left += [clip[@"length"] doubleValue];
    if (s.synthesizer.isSpeaking && s.saying != SGMixDJSaidAside) left += MAX(0, s.speechEnds - CFAbsoluteTimeGetCurrent());
    return left;
}

// An aside gives way to the pick's line, so that line starts where it was fitted, not after it: its sentences still to
// come are let go, and the one sounding finishes (little left of it) or fades out, never cut mid-word. One voice at a
// time throughout. How long until it is quiet (0 when nothing of it sounds); `queues` says whether a line handed to the
// same voice now waits behind it by itself (the clips always do; the iPhone's voice only behind a sentence it finishes).
static NSTimeInterval dropAsides(BOOL *queues) {
    SGMixDJSpeaker *s = speaker();
    if (queues) *queues = YES;
    NSMutableArray<NSDictionary *> *kept = [NSMutableArray array];
    for (NSDictionary *clip in s.clips) if ([clip[@"what"] integerValue] != SGMixDJSaidAside) [kept addObject:clip];
    BOOL dropped = kept.count != s.clips.count;
    s.clips = kept;
    BOOL clip = NO;
    NSTimeInterval left = asideLeft(&clip), quiet = 0;
    NSString *how = nil;
    if (left > 0 && left <= kAsideFinish) {
        quiet = left;
        how = [NSString stringWithFormat:@"finishes its sentence (%.1f s)", left];
    } else if (left > 0 && clip) {
        SGEchoStageVoice *stage = s.stageVoice;
        [stage fade:kAsideFade];
        AVAudioPlayer *fading = s.player;
        [fading setVolume:0 fadeDuration:kAsideFade];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kAsideFade * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (s.player != fading || s.stageVoice != stage || !s.clipOn) return;
            [stage stop];
            s.stageVoice = nil;
            [fading stop];
            s.player = nil;
            s.clipOn = NO;
            [s playNext];
            onAir();
        });
        quiet = kAsideFade;
        how = @"fades out";
    } else if (left > 0) {
        // The music stays down: the pick's line follows the word's end (didCancel brings it back if nothing does).
        [s.synthesizer stopSpeakingAtBoundary:AVSpeechBoundaryWord];
        if (queues) *queues = NO;
        quiet = kAsideFade + 0.1;
        how = @"stops at the end of its word";
    }
    if (!dropped && !how) return 0;
    SGMixDJNote([NSString stringWithFormat:@"an aside gave way to the pick's line%@", how ? [@": it " stringByAppendingString:how] : @""]);
    onAir();
    return quiet;
}

static NSString *withoutTags(NSString *text) {
    NSString *plain = [text stringByReplacingOccurrencesOfString:@"\\s*\\[[^\\]]{1,30}\\]\\s*" withString:@" "
                                                         options:NSRegularExpressionSearch range:NSMakeRange(0, text.length)];
    return [plain stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

// The iPhone's own voice, as `persona` speaks: the DJ's own (no brain named it) with a pitch of its own unless a voice is
// chosen, and a pace by its family: slower for a chill or late mood, quicker for a dance or workout one.
static void sayOnPhone(NSString *text, NSDictionary *persona, SGMixDJSaid what) {
    NSString *said = speakable(withoutTags(text));
    if (!said.length || !SGMixDJVoiceGain()) return;
    SGMixDJSpeaker *s = speaker();
    AVSpeechUtterance *utterance = [AVSpeechUtterance speechUtteranceWithString:said];
    AVSpeechSynthesisVoice *voice = voiceFor(persona);
    utterance.voice = voice;
    float pace = 1.04f;
    if ([persona[@"local"] boolValue]) {
        NSString *family = persona[@"family"];
        pace = [family isEqualToString:@"chill"] || [family isEqualToString:@"night"] || [family isEqualToString:@"sad"] ? 0.97f
             : [family isEqualToString:@"dance"] || [family isEqualToString:@"workout"] ? 1.07f : 1.04f;
        if (!chosenVoice()) utterance.pitchMultiplier = 0.94f + (float)(stableHash(persona[@"name"] ?: @"") % 5) * 0.03f;
    }
    utterance.rate = AVSpeechUtteranceDefaultSpeechRate * pace;
    // Spatial speech is scaled on its player node. Keep its PCM at unity.
    if (s.stageVoice || SGEchoVoiceVenue()) {
        [s.clips addObject:@{@"speech":utterance, @"what":@(what), @"text":said, @"length":@(said.length / 14.0 + .25)}];
        [s playNext];
        return;
    }
    speakNormally(utterance, what);
}

static void speakNormally(AVSpeechUtterance *utterance, SGMixDJSaid what) {
    SGMixDJSpeaker *s = speaker();
    utterance.volume = SGMixDJVoiceGain();
    s.saying = what;
    NSString *said = utterance.speechString;
    AVSpeechSynthesisVoice *voice = utterance.voice;
    // The first words wait for the music's dip; a sentence after another follows at once.
    utterance.preUtteranceDelay = s.ducked || s.synthesizer.isSpeaking ? 0.05 : kDip;
    utterance.postUtteranceDelay = 0.1;
    NSUInteger number = ++s.utterances;
    BOOL quiet = !s.sounding;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    s.speechEnds = MAX(now, s.synthesizer.isSpeaking ? s.speechEnds : now) + utterance.preUtteranceDelay + said.length / 14.0 + 0.25;
    duckDown();
    [s.synthesizer speakUtterance:utterance];
    // On air from the moment the line is handed over; a sentence after another is shown as it starts.
    if (quiet) s.line = said;
    onAir();
    SGMixDJNote([NSString stringWithFormat:@"said (%@): %@", voice.name ?: @"system voice", said]);
    // Should the synthesizer never report the end, the music still comes back.
    NSTimeInterval most = 6 + said.length / 8.0;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(most * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (number == s.utterances && !s.sounding) [s settled];
        onAir();
    });
}

void SGEchoStagePreview(void) {
    if (!SGEchoVoiceVenue() || speaker().sounding || SGMixDJPickTalkWaiting() || SGSleepTimerIsFading()) return;
    // Echo's existing iPhone voices read English. A preview never reaches a paid voice provider.
    sayOnPhone(@"You're listening to Echo. I'm right here, and the next track is yours.", @{}, SGMixDJSaidAside);
}

// Spent ElevenLabs credits send the DJ to the iPhone's voice for a few hours, not silence.
static NSDate *sg_elevenOutUntil;

static BOOL usesEleven(void) {
    return SGMixDJElevenHasKey() && (!sg_elevenOutUntil || sg_elevenOutUntil.timeIntervalSinceNow < 0);
}

static void play(NSData *data, NSString *text, SGMixDJSaid what) {
    SGMixDJSpeaker *s = speaker();
    // Its length, for how long the DJ is still busy (busyFor).
    AVAudioPlayer *measured = [[AVAudioPlayer alloc] initWithData:data error:nil];
    [s.clips addObject:@{@"data": data, @"what": @(what), @"text": withoutTags(text ?: @""), @"length": @(measured ? measured.duration : 0)}];
    [s playNext];
}

// The DJ's ElevenLabs voice for a line: `done` gets the clip, or nil once the iPhone's voice should say it instead.
#pragma mark - the phrasebook

// The sentences recorded in each ElevenLabs voice, newest first ({voice_id: [sentence]}), kPhrasesKept each: what
// Claude is offered to say again for free.
static NSString *const kPhrasesKey = @"spotifyglass.mixdj.phrases";
static const NSUInteger kPhrasesKept = 40, kPhrasesOffered = 15;
// The pace (SGMixDJElevenPace: credits left a day against an even share of the plan) under which Claude is asked for
// shorter lines, and under which it is asked for the shortest and a set's intro (new words) gives way to a recorded
// segue. A pace, not a count, so a plan of any size is on pace at 1 (10,000 a month spent evenly is ~330 a day). Segues
// cost nothing once recorded, so Talk's choice holds however low the credits run.
static const double kPaceLow = 0.8, kPaceTight = 0.4;

static void notePhrase(NSString *voiceID, NSString *sentence) {
    if (!voiceID.length || sentence.length < 8 || sentence.length > 110) return;
    NSMutableDictionary *all = [[NSUserDefaults.standardUserDefaults dictionaryForKey:kPhrasesKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    NSMutableArray<NSString *> *phrases = [all[voiceID] isKindOfClass:NSArray.class] ? [all[voiceID] mutableCopy] : [NSMutableArray array];
    [phrases removeObject:sentence];
    [phrases insertObject:sentence atIndex:0];
    while (phrases.count > kPhrasesKept) [phrases removeLastObject];
    all[voiceID] = phrases;
    // Twenty voices at most, the rest dropped.
    while (all.count > 20) [all removeObjectForKey:all.allKeys.firstObject];
    [NSUserDefaults.standardUserDefaults setObject:all forKey:kPhrasesKey];
}

// A song's own part names a song: offered again it would name the wrong one.
static BOOL namesASong(NSString *sentence) {
    for (NSString *start in @[@"Here's ", @"This is ", @"Right now, ", @"Next up, ", @"First up, ", @"Up next, ", @"Coming up, ",
                              @"Let's go with ", @"Try this one, ", @"Over to ", @"Here comes "])
        if ([sentence hasPrefix:start]) return YES;
    return NO;
}

NSString *SGMixDJPhrasebook(void) {
    if (!usesEleven()) return @"";
    NSDictionary *persona = personaFor(SGMixDJVibeURI(), SGMixDJVibeName());
    NSString *voiceID = SGMixDJElevenVoiceFor(persona[@"name"], persona[@"voice"]);
    NSArray *phrases = voiceID ? [NSUserDefaults.standardUserDefaults dictionaryForKey:kPhrasesKey][voiceID] : nil;
    NSMutableArray<NSString *> *offered = [NSMutableArray array];
    for (id phrase in [phrases isKindOfClass:NSArray.class] ? phrases : @[]) {
        if (offered.count >= kPhrasesOffered) break;
        if ([phrase isKindOfClass:NSString.class] && !namesASong(phrase)) [offered addObject:phrase];
    }
    // Credits running low for the days left, or most of today's limit used: Claude keeps what is new short. Today's
    // limit reached, a new sentence is said in the iPhone's voice, and so is the rest of its line, so only recorded
    // ones keep the DJ's own.
    double pace = SGMixDJElevenPace();
    NSInteger limit = SGMixDJElevenDailyLimit();
    BOOL limitReached = SGMixDJElevenDailyLimitReached();
    if (!limitReached && limit > 0 && SGMixDJElevenUsedToday() >= limit * 3 / 4) pace = kPaceTight / 2;
    NSString *thrift = limitReached ? @"\nToday's voice credits are spent: say only recorded sentences, word for word, whenever you can; any "
                                      @"new words are read in a plainer voice.\n"
        : pace < 0 || pace >= kPaceLow ? @""
        : pace < kPaceTight ? @"\nThe listener's voice credits are nearly spent: keep every new sentence under 50 characters, and say a "
                                  @"recorded sentence instead whenever one fits.\n"
                                : @"\nThe listener's voice credits are running low: keep new sentences short, under 80 characters.\n";
    if (!offered.count) return thrift;
    NSMutableString *book = [NSMutableString stringWithString:@"\nSentences the DJ has already recorded, free to say again (new ones cost the listener "
                             @"voice credits). When one fits what you mean, use it word for word as its own sentence, tags and "
                             @"punctuation included, and add new words only as separate sentences:\n"];
    for (NSString *phrase in offered) [book appendFormat:@"- %@\n", phrase];
    [book appendString:thrift];
    return book;
}

// A line in sentences, each its own clip, so each is saved and any said again costs nothing. A tag stays with its
// sentence; text with no end mark is one sentence.
static NSArray<NSString *> *sentencesOf(NSString *text) {
    NSMutableArray<NSString *> *sentences = [NSMutableArray array];
    static NSRegularExpression *pattern;
    if (!pattern) pattern = [NSRegularExpression regularExpressionWithPattern:@"[^.!?]+(?:[.!?]+[\"'’”)\\]]*|$)" options:0 error:nil];
    for (NSTextCheckingResult *match in [pattern matchesInString:text options:0 range:NSMakeRange(0, text.length)]) {
        NSString *sentence = [[text substringWithRange:match.range] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!sentence.length) continue;
        // A fragment ("Hey." or a lone tag) rides with the next sentence rather than costing a request of its own.
        if (sentences.count && sentences.lastObject.length < 6) {
            sentence = [NSString stringWithFormat:@"%@ %@", sentences.lastObject, sentence];
            [sentences removeLastObject];
        }
        [sentences addObject:sentence];
    }
    return sentences.count ? sentences : @[text];
}

static NSArray<NSString *> *sentencesOfParts(NSArray<NSString *> *parts) {
    NSMutableArray<NSString *> *sentences = [NSMutableArray array];
    for (NSString *part in parts) [sentences addObjectsFromArray:sentencesOf(part)];
    return sentences;
}

static void fetchClip(NSString *text, NSString *djName, NSString *kind, void (^done)(NSData *clip)) {
    NSString *voiceID = SGMixDJElevenVoiceFor(djName, kind);
    if (!voiceID) {
        SGMixDJNote(@"ElevenLabs: no voice to use yet; the iPhone's voice speaks");
        done(nil);
        return;
    }
    NSString *said = speakable(text);
    SGMixDJElevenSpeak(said, voiceID, ^(NSData *mp3, NSString *error, BOOL outOfCredits) {
        if (mp3) {
            SGMixDJNote([NSString stringWithFormat:@"said (ElevenLabs): %@", said]);
            notePhrase(voiceID, said);
            done(mp3);
            return;
        }
        if (outOfCredits) sg_elevenOutUntil = [NSDate dateWithTimeIntervalSinceNow:6 * 3600];
        SGMixDJNote([NSString stringWithFormat:@"ElevenLabs did not speak (%@)%@; the iPhone's voice speaks", error,
                     outOfCredits ? @", out of credits" : @""]);
        done(nil);
    });
}

// The clips of a line said in parts, in order: NSNull for a part ElevenLabs did not make. All asked at once.
static void fetchParts(NSArray<NSString *> *parts, NSString *djName, NSString *kind, void (^done)(NSArray *clips)) {
    NSMutableArray *clips = [NSMutableArray array];
    for (NSUInteger i = 0; i < parts.count; i++) [clips addObject:NSNull.null];
    __block NSUInteger left = parts.count;
    if (!left) {
        done(clips);
        return;
    }
    for (NSUInteger i = 0; i < parts.count; i++) {
        fetchClip(parts[i], djName, kind, ^(NSData *clip) {
            if (clip) clips[i] = clip;
            if (--left == 0) done(clips);
        });
    }
}

// Whether ElevenLabs made a clip for every part of a line.
static BOOL everyClip(NSArray<NSString *> *parts, NSArray *clips) {
    if (clips.count < parts.count) return NO;
    for (NSUInteger i = 0; i < parts.count; i++) if (![clips[i] isKindOfClass:NSData.class]) return NO;
    return YES;
}

// A line's parts, each its own clip, said one after another. A line is said in one voice: should ElevenLabs have left
// any part out (credits spent, the key refused partway), the iPhone's voice says all of it.
static void playParts(NSArray<NSString *> *parts, NSArray *clips, NSDictionary *persona, SGMixDJSaid what) {
    if (!everyClip(parts, clips)) {
        if (clips.count) SGMixDJNote(@"ElevenLabs made only part of the line; the iPhone's voice says all of it");
        sayOnPhone([parts componentsJoinedByString:@" "], persona, what);
        return;
    }
    for (NSUInteger i = 0; i < parts.count; i++) play(clips[i], parts[i], what);
}

static BOOL asideWouldClash(NSString *text);

// A line in parts: the parts that come back the same (a song's name) are clips of their own, so they are saved and
// said again for nothing.
static void sayParts(NSArray<NSString *> *parts, NSDictionary *persona, SGMixDJSaid what) {
    if (!parts.count || !SGMixDJVoiceGain() || SGSleepTimerIsFading()) return;
    if (!usesEleven()) {
        sayOnPhone([parts componentsJoinedByString:@" "], persona, what);
        return;
    }
    NSArray<NSString *> *sentences = sentencesOfParts(parts);
    NSUInteger epoch = speaker().epoch;
    fetchParts(sentences, persona[@"name"], persona[@"voice"], ^(NSArray *clips) {
        if (epoch != speaker().epoch) return;
        // An aside whose clip came while a pick's line waits for its moment, or too late to be done before it, would only
        // have to give way to it.
        if (what == SGMixDJSaidAside && (SGMixDJPickTalkWaiting() || asideWouldClash([sentences componentsJoinedByString:@" "]))) {
            SGMixDJNote(@"an aside was let go: the pick's line is about to start");
            return;
        }
        playParts(sentences, clips, persona, what);
    });
}

static void say(NSString *text, NSDictionary *persona, SGMixDJSaid what) {
    if (text.length) sayParts(@[text], persona, what);
}


#pragma mark - when it talks

static NSUInteger sg_moodGeneration, sg_quietPicks;
// When the last mood line started, so switching on with a vibe just chosen does not say hello over it.
static CFAbsoluteTime sg_moodAt;

// The ElevenLabs voice performs a few audio tags; Claude may use one where it fits.
static NSString *tagsHint(void) {
    return usesEleven() ? @"The DJ's voice can perform the tags [excited] and [laughs]: put one in the line where it fits, "
                          @"in square brackets, at most once.\n" : @"";
}

BOOL SGMixDJVoicePerformsTags(void) {
    return usesEleven();
}

BOOL SGMixDJSpeaksRecorded(void) {
    return usesEleven();
}

void SGMixDJMoodChanged(NSString *uri, NSString *vibeName) {
    // A vibe first chosen while Claude is on hold, with only Claude to name its DJ: the iPhone's DJ the card and notices
    // show now is kept as chosen, Talk on or off, playing or paused, so Claude does not rename it once it is back.
    SGMixDJBrain brain = SGMixDJBrainSetting();
    if (uri && !storedPersona(uri) && SGMixDJHasBrain() && SGMixDJCloudPaused() &&
        (SGMixDJCloudOnly() || (brain == SGMixDJBrainAutomatic && SGMixDJOnDeviceUnavailable())))
        keepLocalPersona(uri, vibeName, localPersona(uri, vibeName), @" while the cloud model is on hold");
    if (voiceMuted()) return;
    NSUInteger generation = ++sg_moodGeneration;
    sg_quietPicks = 0;
    // Paused, there is nothing to talk over; a pause would cut the line short anyway.
    if (SGPlayerState().isPaused) {
        SGMixDJNote(@"mood changed while paused; the DJ stays quiet");
        return;
    }
    NSDictionary *known = storedPersona(uri);
    // The DJ kept for the vibe, its pace by the vibe's family now; the iPhone's own, kept, when there is no brain.
    NSDictionary *persona = personaFor(uri, vibeName);
    sg_moodAt = CFAbsoluteTimeGetCurrent();
    // A line already about a song or the last mood is cut short for the new one.
    stopSpeaking();
    // Named by the brain (Claude, or Apple Intelligence on the iPhone; MixDJClaude.h), else by the mix's name.
    if (!SGMixDJHasBrain()) {
        say(localMoodLine(persona[@"name"], vibeName, uri), persona, SGMixDJSaidMood);
        return;
    }
    // A DJ with its lines kept says one again: saved, so no request and no credits.
    NSArray<NSString *> *kept = known ? moodLines(uri) : @[];
    // A DJ named before segues were asked for asks once more, for them.
    if (kept.count >= kMoodLines && (seguesOf(uri).count || !usesEleven())) {
        SGMixDJNote(@"mood line: one of the DJ's own again");
        say(anyOf(kept), persona, SGMixDJSaidMood);
        return;
    }
    NSString *detail;
    for (NSDictionary *mix in [SGMixDJKnownMixes() arrayByAddingObjectsFromArray:SGMixDJMadeVibes()]) {
        if ([mix[@"uri"] isEqualToString:uri] && [mix[@"detail"] isKindOfClass:NSString.class]) detail = mix[@"detail"];
    }
    NSMutableString *prompt = [NSMutableString string];
    if (uri) [prompt appendFormat:@"New mood: the listener's %@ \"%@\"%@.\n", SGMixDJIsMadeVibe(uri) ? @"vibe" : @"mix", vibeName ?: @"Your mix",
                                  detail.length ? [NSString stringWithFormat:@" (%@)", detail] : @""];
    else [prompt appendString:@"New mood: none. The DJ now follows each song's own mix wherever it goes.\n"];
    if (known) [prompt appendFormat:@"This mood's DJ is already called %@, with a %@ voice: keep that name and voice.\n", known[@"name"], known[@"voice"]];
    [prompt appendString:tagsHint()];
    [prompt appendString:SGMixDJPhrasebook()];
    __block BOOL spoken = NO;
    // The iPhone's model writes the DJ and its eight segues slower than Claude does: it is given longer before the DJ
    // says a line of its own.
    BOOL onPhone = !SGMixDJCloudOnly() && !SGMixDJOnDeviceUnavailable();
    NSTimeInterval wait = onPhone ? kDeviceMoodWait : kCloudWait;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (spoken || generation != sg_moodGeneration || voiceMuted()) return;
        spoken = YES;
        SGMixDJNote(@"fallback: the DJ's brain was slow with the mood line; the DJ said its own");
        say(localMoodLine(persona[@"name"], vibeName, uri), persona, SGMixDJSaidMood);
    });
    SGMixDJAskPersona(prompt, ^(NSDictionary *answer, NSString *brain, NSString *error) {
        NSString *name = known ? known[@"name"] : cleanName(answer[@"name"]);
        // A DJ kept from an older version may have no voice stored: female, as a new one without a choice is.
        NSString *voice = (known ? known[@"voice"] : nil) ?: ([answer[@"voice"] isEqual:@"male"] ? @"male" : @"female");
        if (![voice isKindOfClass:NSString.class]) voice = @"female";
        // Claude on hold: the iPhone's DJ speaks for the vibe now, and is kept, so Claude does not rename it once it is back
        // (told its name, it keeps it).
        if (!known && !name && SGMixDJCloudHeldError(error)) keepLocalPersona(uri, vibeName, persona, @" while the cloud model is on hold");
        if (!known && name) {
            storePersona(uri, name, voice);
            keepSegues(uri, answer[@"segues"]);
            SGMixDJNote([NSString stringWithFormat:@"the DJ of %@ is %@ (%@ voice), named by %@", vibeName ?: @"follow the song", name, voice, brain]);
            [NSNotificationCenter.defaultCenter postNotificationName:SGMixDJChangedNotification object:nil];
        } else if (known && !seguesOf(uri).count) keepSegues(uri, answer[@"segues"]);
        if (spoken || generation != sg_moodGeneration || voiceMuted()) return;
        spoken = YES;
        id line = answer[@"line"];
        if (!name || ![line isKindOfClass:NSString.class] || ![line length]) {
            // The DJ the brain just named, when it did, says the DJ's own line, so the name said is the one shown.
            NSDictionary *speaking = name ? @{@"name": name, @"voice": voice} : persona;
            SGMixDJNote([NSString stringWithFormat:@"fallback: %@ gave no mood line (%@); DJ %@ said its own", brain ?: @"no brain",
                         error ?: @"no name or line", speaking[@"name"]]);
            say(localMoodLine(speaking[@"name"], vibeName, uri), speaking, SGMixDJSaidMood);
            return;
        }
        keepMoodLine(uri, line);
        // A DJ kept from before speaks as it always has (the iPhone's own keeps its pitch and pace).
        say(line, known ? persona : @{@"name": name, @"voice": voice}, SGMixDJSaidMood);
    });
}

void SGMixDJGreet(void) {
    if (voiceMuted()) return;
    SPTPlayerState *state = SGPlayerState();
    if (!state || state.isPaused) return;
    if (CFAbsoluteTimeGetCurrent() - sg_moodAt < 3 || speaker().sounding) return;
    NSDictionary *persona = personaFor(SGMixDJVibeURI(), SGMixDJVibeName());
    NSString *name = persona[@"name"];
    NSString *vibe = SGMixDJVibeName();
    // ElevenLabs: the same two sentences for each DJ, so each is recorded once ("Hey, it's Velvet." once per DJ). The
    // iPhone's voice costs nothing, so it says the vibe too.
    NSString *line = usesEleven() ? [NSString stringWithFormat:@"Hey, it's %@. I've got the next few.", name]
        : vibe ? [NSString stringWithFormat:@"Hey, %@ here. I'll pick what plays next, leaning into %@.", name, spokenVibe(vibe)]
               : [NSString stringWithFormat:@"Hey, %@ here. I'll pick what plays next, wherever the songs take us.", name];
    if (asideWouldClash(line)) {
        SGMixDJNote([NSString stringWithFormat:@"no hello: it would not be done before the pick's line: %@", line]);
        return;
    }
    SGMixDJNote([NSString stringWithFormat:@"hello as the DJ was switched on: %@", line]);
    say(line, persona, SGMixDJSaidAside);
}

BOOL SGMixDJSayAside(NSString *line) {
    if (!line.length || voiceMuted() || SGSleepTimerIsFading()) return NO;
    SPTPlayerState *state = SGPlayerState();
    if (!state || state.isPaused) return NO;
    // A pick's line about to start comes first: the aside would be cut off by it, or push it into the vocals.
    if (SGMixDJPickTalkWaiting() || asideWouldClash(line)) {
        SGMixDJNote([NSString stringWithFormat:@"aside let go, a pick's line is about to start: %@", line]);
        return NO;
    }
    NSDictionary *persona = personaFor(SGMixDJVibeURI(), SGMixDJVibeName());
    SGMixDJNote([NSString stringWithFormat:@"aside: %@", line]);
    say(line, persona, SGMixDJSaidAside);
    return YES;
}

// What the DJ says at a transition into a pick, in parts, decided once per pick: nil to stay quiet (Talk's choice, and
// sg_decidedWhy says why either way, for the log). The song's own part ("Here's Pearls, by Sade.") is the same each
// time that song comes, so its saved clip says it again.
//
// Talk at transitions: Off never; Mood changes at the first transition after the mood changed (its line said at once
// as before) and into a new set; Every few songs at every other transition, and those two; Every song at each one.
static NSString *sg_decidedFor, *sg_decidedWhy;
static NSArray<NSString *> *sg_decidedParts;
// The mood of the last transition into a pick, so the first pick of a new one is known; and, for the pick decided last,
// whether it talks and the mood it was decided under, counted only once its transition comes (countTurn).
static NSUInteger sg_pickMood, sg_decidedMood;
static BOOL sg_decidedTalk;
// The pick decided last opens a new set or a new mood: its line is shortened to fit, never left out.
static BOOL sg_decidedEssential;
// The segues said lately, newest last: the next one is another, so the same line does not come round twice running.
static NSMutableArray<NSString *> *sg_recentSegues;

static NSString *pickSegue(NSArray<NSString *> *segues, BOOL shortest, NSString *notThis) {
    if (!segues.count) return nil;
    if (!sg_recentSegues) sg_recentSegues = [NSMutableArray array];
    NSUInteger avoid = MIN((NSUInteger)3, segues.count - 1);
    NSArray<NSString *> *recent = sg_recentSegues.count > avoid ? [sg_recentSegues subarrayWithRange:NSMakeRange(sg_recentSegues.count - avoid, avoid)]
                                                                : sg_recentSegues;
    NSMutableArray<NSString *> *fresh = [NSMutableArray array];
    for (NSString *segue in segues) if (![recent containsObject:segue] && ![segue isEqualToString:notThis]) [fresh addObject:segue];
    if (!fresh.count) for (NSString *segue in segues) if (![segue isEqualToString:notThis]) [fresh addObject:segue];
    if (!fresh.count) return nil;
    NSString *line = fresh[arc4random_uniform((uint32_t)fresh.count)];
    if (shortest) for (NSString *segue in fresh) if (segue.length < line.length) line = segue;
    [sg_recentSegues removeObject:line];
    [sg_recentSegues addObject:line];
    while (sg_recentSegues.count > 6) [sg_recentSegues removeObjectAtIndex:0];
    return line;
}

// The vibe's DJ's segues: the brain's, when it wrote them, else the DJ's own for the vibe's mood (MixDJLines.h).
static NSArray<NSString *> *vibeSegues(void) {
    NSArray<NSString *> *segues = seguesOf(SGMixDJVibeURI());
    return segues.count ? segues : SGMixDJFamilySegues(SGMixDJFamily());
}

// The sentences recorded in the vibe's DJ's ElevenLabs voice (the phrasebook's, kPhrasesKept newest).
static NSSet<NSString *> *recordedSentences(void) {
    NSDictionary *persona = personaFor(SGMixDJVibeURI(), SGMixDJVibeName());
    NSString *voiceID = SGMixDJElevenVoiceFor(persona[@"name"], persona[@"voice"]);
    NSArray *phrases = voiceID ? [NSUserDefaults.standardUserDefaults dictionaryForKey:kPhrasesKey][voiceID] : nil;
    return [NSSet setWithArray:[phrases isKindOfClass:NSArray.class] ? phrases : @[]];
}

// Today's limit reached or the month's credits nearly spent: a sentence not recorded yet would cost credits (or come out
// in the iPhone's voice), so a recorded one is said where there is one.
static BOOL creditsTight(void) {
    double pace = SGMixDJElevenPace();
    return SGMixDJElevenDailyLimitReached() || (pace >= 0 && pace < kPaceTight);
}

// A segue for ElevenLabs: the pick's own fixed sentence (its fact, MixDJLines.h) about half the time when it was not
// said lately, else one of the mood's. With credits tight, only recorded ones where any are.
static NSString *segueFor(NSDictionary *pick) {
    NSString *own = [pick[@"segue"] isKindOfClass:NSString.class] && [pick[@"segue"] length] ? pick[@"segue"] : nil;
    BOOL tight = creditsTight();
    NSSet<NSString *> *recorded = tight ? recordedSentences() : nil;
    if (own && (!tight || [recorded containsObject:own]) && ![sg_recentSegues containsObject:own] && arc4random_uniform(2)) {
        if (!sg_recentSegues) sg_recentSegues = [NSMutableArray array];
        [sg_recentSegues addObject:own];
        while (sg_recentSegues.count > 6) [sg_recentSegues removeObjectAtIndex:0];
        return own;
    }
    NSArray<NSString *> *segues = vibeSegues();
    if (tight) {
        NSMutableArray<NSString *> *saved = [NSMutableArray array];
        for (NSString *segue in segues) if ([recorded containsObject:segue]) [saved addObject:segue];
        if (saved.count) {
            SGMixDJNote([NSString stringWithFormat:@"credits are tight; one of the %lu segues recorded already", (unsigned long)saved.count]);
            segues = saved;
        }
    }
    return pickSegue(segues, NO, nil);
}

// The iPhone's openers for a song's name, taken in turn so none comes back within three songs.
static NSString *openerFor(NSString *song) {
    static NSArray<NSString *> *openers;
    static NSMutableArray<NSString *> *recent;
    if (!openers) {
        openers = @[@"Here's %@.", @"This is %@.", @"Up next, %@.", @"Coming up, %@.", @"Right now, %@.", @"Let's go with %@.",
                    @"Next up, %@.", @"Try this one, %@.", @"Over to %@.", @"Here comes %@."];
        recent = [NSMutableArray array];
    }
    NSMutableArray<NSString *> *fresh = [NSMutableArray array];
    for (NSString *opener in openers) if (![recent containsObject:opener]) [fresh addObject:opener];
    NSString *opener = fresh[arc4random_uniform((uint32_t)fresh.count)];
    [recent addObject:opener];
    while (recent.count > 3) [recent removeObjectAtIndex:0];
    return [NSString stringWithFormat:opener, song];
}

// The local DJ speaks English throughout. Keep non-default hosts brief and
// rotate the fixed phrases so paid voice clips can be reused across songs.
static NSString *hostLine(SGEchoHost host, NSString *title, NSString *song) {
    BOOL names = SGEchoNamesSong(announceBefore(), usesEleven());
    if (host == SGEchoMinimal) return names ? title : @"Next up.";
    NSArray *phrases = host == SGEchoCurator ?
        @[@"Listen for the rhythm.", @"Catch the little details.", @"Follow the melody."] :
        @[@"Here we go!", @"Turn it up!", @"Let’s move!"];
    static NSUInteger step;
    NSString *phrase = phrases[step++ % phrases.count];
    if (!names) return phrase;
    NSString *line = [phrase stringByAppendingFormat:@" %@", song];
    return line.length <= 58 ? line : [phrase stringByAppendingFormat:@" %@", title];
}

static NSArray<NSString *> *talkFor(NSDictionary *pick) {
    NSString *uri = pick[@"uri"];
    if (uri && [sg_decidedFor isEqualToString:uri]) return sg_decidedParts;
    SGMixDJTalk mode = voiceMuted() ? SGMixDJTalkOff : SGMixDJTalkMode();
    NSString *intro = [pick[@"intro"] isKindOfClass:NSString.class] && [pick[@"intro"] length] ? pick[@"intro"] : nil;
    BOOL newMood = sg_pickMood != sg_moodGeneration, newSet = intro != nil;
    BOOL talk = NO;
    NSString *why;
    switch (mode) {
        case SGMixDJTalkOff:
            why = @"Talk is Off";
            break;
        case SGMixDJTalkMoods:
            talk = intro || newMood;
            why = intro ? @"a new set" : newMood ? @"the first song of the new mood" : @"Talk is Mood changes and the mood is the same";
            break;
        case SGMixDJTalkSometimes:
            talk = intro || newMood || sg_quietPicks >= kQuietPicks;
            why = intro ? @"a new set" : newMood ? @"the first song of the new mood"
                : talk ? @"every other transition" : @"Every few songs: this transition is a quiet one";
            break;
        case SGMixDJTalkEverySong:
            talk = YES;
            why = intro ? @"a new set" : @"every transition";
            break;
    }
    NSArray<NSString *> *parts;
    if (talk) {
        NSString *title = spokenTitle(pick[@"title"]), *artist = [pick[@"artist"] length] ? spokenTitle(pick[@"artist"]) : nil;
        NSString *song = artist ? [NSString stringWithFormat:@"%@, by %@", title, artist] : title;
        SGEchoHost host = SGEchoHostFor((int)SGInt(SGKeyEchoPersonality, SGEchoPresenter));
        if (host != SGEchoPresenter && title.length) {
            parts = @[hostLine(host, title, song)];
        } else if (announceBefore()) {
            // A title is unique to a song. Never charge a voice credit or send
            // metadata to a voice service for these announcements.
            NSString *line = [NSString stringWithFormat:@"Up next, %@.", song];
            if (line.length > 58) line = [NSString stringWithFormat:@"Up next, %@.", title];
            parts = @[line];
        } else if (usesEleven()) {
            // ElevenLabs never says a song's name, which would make every clip new: a set's intro, or one of the DJ's
            // segues, each recorded once and said again for free. The song's name and Claude's line are on the screen.
            // With the credits nearly spent, an intro (new words) gives way to a segue too.
            double pace = SGMixDJElevenPace();
            if (intro && pace >= 0 && pace < kPaceTight) {
                SGMixDJNote([NSString stringWithFormat:@"about %ld credits a day left (%.0f%% of an even share); a recorded segue in place of "
                             @"the set's intro", (long)SGMixDJElevenDailyBudget(), pace * 100]);
                intro = nil;
            } else if (intro && SGMixDJElevenDailyLimitReached()) {
                // Today's limit reached: new words would be the iPhone's voice; a recorded segue is still the DJ's own.
                SGMixDJNote(@"today's ElevenLabs limit is reached; a recorded segue in place of the set's intro");
                intro = nil;
            }
            NSString *segue = intro ? nil : segueFor(pick);
            parts = intro ? @[intro] : segue ? @[segue] : nil;
        } else if (intro) {
            parts = @[intro, [NSString stringWithFormat:@"First up, %@.", song]];
        } else {
            // The iPhone's voice costs nothing, so its openers turn over rather than staying the same for a song.
            NSString *named = openerFor(song);
            parts = [pick[@"line"] length] ? @[named, pick[@"line"]] : @[named];
        }
    }
    sg_decidedFor = uri;
    sg_decidedWhy = why;
    sg_decidedParts = parts && !announceBefore() ? sentencesOfParts(parts) : parts;
    sg_decidedTalk = talk;
    sg_decidedEssential = talk && (newSet || newMood);
    sg_decidedMood = sg_moodGeneration;
    return sg_decidedParts;
}

// The transition into the pick came (SGMixDJTalkOverPick): its turn counts now, not when its line was prepared, so a
// pick queued and then skipped, replaced or never reached takes no turn of Every few songs.
static void countTurn(NSString *uri) {
    if (!uri || ![sg_decidedFor isEqualToString:uri]) return;
    sg_pickMood = sg_decidedMood;
    if (SGMixDJTalkMode() == SGMixDJTalkSometimes) sg_quietPicks = sg_decidedTalk ? 0 : sg_quietPicks + 1;
}

// The transition went by with the DJ quiet though it meant to talk (its line did not fit, or came too late): in Every
// few songs it counts as a quiet turn, so the next transition talks. Only while the line's cue is still the latest: a
// newer transition has counted its own turn.
static void quietTurn(NSUInteger generation) {
    if (generation != sg_cue) return;
    sg_waiting = NO;
    if (SGMixDJTalkMode() == SGMixDJTalkSometimes && sg_quietPicks < kQuietPicks) sg_quietPicks = kQuietPicks;
}

// The pick's clips, asked for as it goes in the queue so they are ready the moment its transition comes. Whoever wants
// them while they are on their way waits in sg_preparedWaiters, the list of that one ask: a newer pick prepared
// meanwhile starts a list of its own, and those waiting still get their clips when the ask they wait on comes back.
static NSDictionary *sg_preparedPick;
static NSString *sg_preparedFor;
static NSArray<NSString *> *sg_preparedParts;
// The artists of the pick prepared: one by an artist said not to play since is skipped or plays unsaid, never talked up.
static NSArray *sg_preparedIDs;
static NSArray *sg_preparedClips;
static BOOL sg_preparing;
static NSMutableArray *sg_preparedWaiters;

void SGMixDJPrepareTalk(NSDictionary *pick) {
    if (!pick[@"uri"] || !pick[@"title"] || SGSleepTimerIsFading()) return;
    sg_preparedPick = [pick copy];
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:SGAutoMixGatherTargetChanged object:nil queue:nil
            usingBlock:^(NSNotification *note) {
                if (announceBefore() && SGMixDJPickIsNext(sg_preparedFor)) SGMixDJTalkBeforePick(sg_preparedPick);
            }];
    });
    // Spotify's map of the pick (asked once a launch), for where its line has to end (a loud entry) and where the
    // music comes back (its downbeats); AutoMix asks for it too when it is on.
    NSString *trackID = SGAutoMixTrackID(pick[@"uri"]);
    if (trackID && !voiceMuted() && !announceBefore()) SGAutoMixAskStructure(trackID);
    NSArray<NSString *> *parts = talkFor(pick);
    if (sg_preparing && sg_preparedWaiters.count) {
        SGMixDJNote([NSString stringWithFormat:@"%lu waiting on the line for %@ keep waiting on its clips; the next pick's are asked for apart",
                     (unsigned long)sg_preparedWaiters.count, sg_preparedFor]);
    }
    sg_preparedFor = pick[@"uri"];
    sg_preparedParts = parts;
    sg_preparedIDs = [pick[@"artistIDs"] isKindOfClass:NSArray.class] ? pick[@"artistIDs"] : nil;
    sg_preparedClips = nil;
    sg_preparing = NO;
    NSMutableArray *waiters = [NSMutableArray array];
    sg_preparedWaiters = waiters;
    if (announceBefore()) {
        if (parts.count && SGMixDJPickIsNext(sg_preparedFor)) SGMixDJTalkBeforePick(sg_preparedPick);
        return;
    }
    if (!parts.count || !usesEleven()) return;
    NSDictionary *persona = personaFor(SGMixDJVibeURI(), SGMixDJVibeName());
    NSString *uri = pick[@"uri"];
    sg_preparing = YES;
    fetchParts(parts, persona[@"name"], persona[@"voice"], ^(NSArray *clips) {
        // Still the latest prepared: its clips are kept for whoever asks next.
        if (sg_preparedWaiters == waiters) {
            sg_preparing = NO;
            sg_preparedClips = clips;
        } else if (waiters.count) {
            SGMixDJNote([NSString stringWithFormat:@"the clips for %@ came after a newer pick was prepared; %lu waiting on them get them",
                         uri, (unsigned long)waiters.count]);
        }
        NSArray *waiting = [waiters copy];
        [waiters removeAllObjects];
        for (void (^waiter)(NSArray *) in waiting) waiter(clips);
    });
}

NSString *SGMixDJPreparedLine(void) {
    if (!sg_preparedParts.count || !sg_preparedFor || voiceMuted()) return nil;
    // Only while that pick is still to come: once it plays, its line is what is said (or was), and a newer pick not
    // queued yet has nothing prepared.
    if ([SGURIString(SGPlayerState().track.URI) isEqualToString:sg_preparedFor]) return nil;
    // By an artist said not to play since: the DJ skips it or lets it play without a word (SGMixDJPickIsNext).
    if (sg_preparedIDs.count && SGMixDJTasteBanned(sg_preparedIDs)) return nil;
    NSString *line = withoutTags([sg_preparedParts componentsJoinedByString:@" "]);
    return line.length ? line : nil;
}

// A line's clips for ElevenLabs (prepared, else asked now: a segue said before comes from its saved clip at once), or
// nil for the iPhone's voice. `done` on main.
static void clipsFor(NSString *uri, NSArray<NSString *> *parts, void (^done)(NSArray *clips)) {
    if (!usesEleven()) {
        done(nil);
        return;
    }
    if ([sg_preparedFor isEqualToString:uri] && [sg_preparedParts isEqualToArray:parts]) {
        if (sg_preparedClips) {
            done(sg_preparedClips);
            return;
        }
        if (sg_preparing) {
            [sg_preparedWaiters addObject:[done copy]];
            return;
        }
    }
    NSDictionary *persona = personaFor(SGMixDJVibeURI(), SGMixDJVibeName());
    fetchParts(parts, persona[@"name"], persona[@"voice"], done);
}

// How long a line takes to say: its clips' own lengths, else (a clip missing: playParts says it all on the iPhone) the
// iPhone's voice at about 14 characters a second.
static NSTimeInterval lengthOf(NSArray<NSString *> *parts, NSArray *clips) {
    NSTimeInterval total = 0;
    BOOL clipped = everyClip(parts, clips);
    for (NSUInteger i = 0; i < parts.count; i++) {
        id clip = clipped ? clips[i] : nil;
        AVAudioPlayer *player = clip ? [[AVAudioPlayer alloc] initWithData:clip error:nil] : nil;
        total += player ? player.duration : speakable(withoutTags(parts[i])).length / 14.0 + 0.15;
    }
    return total;
}

static void speakLine(NSArray<NSString *> *parts, NSArray *clips) {
    sg_waiting = NO;
    if (voiceMuted() || SGSleepTimerIsFading()) return;
    if (SGAutoMixEngineOn()) SGPlaybackTransition(SGEchoVoiceVenue() ? @"DJ preparing spatial speech" : @"DJ preparing speech");
    BOOL queues = YES;
    NSTimeInterval quiet = dropAsides(&queues);
    NSDictionary *persona = personaFor(SGMixDJVibeURI(), SGMixDJVibeName());
    // ElevenLabs' clips wait behind the aside giving way by themselves.
    if (clips && everyClip(parts, clips)) {
        playParts(parts, clips, persona, SGMixDJSaidPick);
        return;
    }
    // The iPhone's voice says it behind a sentence it finishes, or once an aside it stops or fades has gone quiet: one
    // voice at a time.
    NSString *text = [parts componentsJoinedByString:@" "];
    BOOL clipFading = speaker().clipOn && speaker().playing == SGMixDJSaidAside;
    if (quiet <= 0 || (queues && !clipFading)) {
        sayOnPhone(text, persona, SGMixDJSaidPick);
        return;
    }
    // The music stays down between the aside and the line (settled waits for it), and the line is said only while the
    // same pick's talk is due: a stop, a skip or another pick in the meantime lets it go, and the music comes back.
    SGMixDJSpeaker *s = speaker();
    NSUInteger epoch = s.epoch, cue = sg_cue;
    s.holds++;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((quiet + 0.05) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (s.holds) s.holds--;
        BOOL due = epoch == s.epoch && cue == sg_cue;
        if (due && speakable(withoutTags(text)).length) {
            sayOnPhone(text, persona, SGMixDJSaidPick);
            return;
        }
        if (!due) SGMixDJNote(@"the pick's line waiting behind an aside was let go: the song or the talk changed");
        [s settled];
        onAir();
    });
}

#pragma mark - talking over the blend

// With AutoMix, Spotify names the pick as soon as the engine starts pulling it, while the old song's held end (up to
// half a minute) still plays: a line said then is over the old song, and the blend comes after it unheard as a
// transition. So the line waits for AutoMix's plan (SGAutoMixUpcoming) and is timed to the blend: the voice comes in as
// the blend starts, or earlier over the old song's outro (kOverOutro at most) when the line is long, and is done by the
// new song's cue when that comes in loud (a drop, or a chorus AutoMix joins it at), else by the blend's end. The cue and
// where the new song is joined are the plan's own (SGAutoMixPlannedBlend: the chooser's entry, or the listener's or
// Claude's pair), and where both songs' synced lyrics are kept, the line also keeps clear of the old song's last sung
// line and the new song's first, as far as it still fits. No plan within kBlendWait, or AutoMix not blending this one
// (a short song, Speed not 1x), and the line is said over the new song's start as without AutoMix.
static const NSTimeInterval kBlendWait = 45, kBlendPoll = 0.25, kOverOutro = 5;
// How far past the blend's end a line may run over the new song's quiet intro, when its map or lyrics say how long it is.
static const NSTimeInterval kIntroRun = 6;

@interface SGMixDJCue : NSObject
@property (nonatomic, copy) NSDictionary *pick;
@property (nonatomic, copy) NSArray<NSString *> *parts;
@property (nonatomic) NSUInteger generation;
@property (nonatomic) CFAbsoluteTime asked;
@property (nonatomic) CFAbsoluteTime start, end, cue;   // the blend, and the new song's cue in it
@property (nonatomic) BOOL loud;                        // the new song comes in loud on its cue
@property (nonatomic, copy) NSString *entry;            // what the map says of that, for the log
@property (nonatomic) CFAbsoluteTime oldSung, newSings; // the old song's last sung line over, the new song's first begun; 0: not known
@property (nonatomic, copy) NSString *lyrics;           // what the lyrics say of those, for the log
@property (nonatomic) CFAbsoluteTime introEnds;         // the new song's first rise into a strong section or first sung
                                                        // line after where it is joined; 0: not known
@property (nonatomic, copy) NSString *intro;            // what the map and lyrics say of that, for the log
@property (nonatomic) BOOL essential;                   // a new set or mood: shortened to fit, never left out
@property (nonatomic) NSUInteger arm;                   // over the old song's end: the wait that set it (sg_outroArm)
@end

@implementation SGMixDJCue
@end

// The pick still playing, its line still wanted.
static BOOL cueLive(SGMixDJCue *cue) {
    if (cue.generation != sg_cue) return NO;
    SPTPlayerState *state = SGPlayerState();
    return state && !state.isPaused && [SGURIString(state.track.URI) isEqualToString:cue.pick[@"uri"]];
}

static NSArray<SGKaraokeLine *> *syncedLines(NSString *uri);

// The new song's intro, from Spotify's map of it and its synced lyrics: the second, at or after `from`, where it first
// rises into a strong section (one within 3 dB of its loudest coming after a quieter one, or a jump of 4 dB: a drop) or
// its first sung line begins; `from` itself when a line is being sung there. -1 when neither says (no map and no synced
// lyrics, or a song loud from its start whose vocals are not known): the DJ talks as it did. `said` is for the log.
static double introEnd(NSString *uri, double from, NSString **said) {
    double end = -1;
    NSMutableArray<NSString *> *notes = [NSMutableArray array];
    SGAutoMixSongMap map;
    if (SGAutoMixStructureMap(SGAutoMixTrackID(uri), &map) && map.sections >= 2) {
        double loudest = -INFINITY;
        for (int i = 0; i < map.sections; i++) loudest = MAX(loudest, map.sectionLoudness[i]);
        for (int i = 1; i < map.sections; i++) {
            double start = map.sectionStart[i];
            if (start < from + 0.3) continue;
            BOOL strong = map.sectionLoudness[i] >= loudest - 3 && map.sectionLoudness[i - 1] < loudest - 3;
            BOOL drop = map.sectionLoudness[i] - map.sectionLoudness[i - 1] >= 4;
            if (!strong && !drop) continue;
            end = start;
            [notes addObject:[NSString stringWithFormat:@"%@ at %.1f s", drop ? @"a drop" : @"a strong section", start]];
            break;
        }
    }
    for (SGKaraokeLine *line in syncedLines(uri)) {
        if (line.end <= 0 || SGKaraokeSungEnd(line) <= from * 1000) continue;
        double sings = MAX(from, line.start / 1000.0);
        if (end < 0 || sings < end) end = sings;
        [notes addObject:[NSString stringWithFormat:@"singing from %.1f s", sings]];
        break;
    }
    *said = notes.count ? [notes componentsJoinedByString:@", "] : @"no map or synced lyrics to say";
    return end;
}

// Seconds into `uri` playing now, by Spotify's clock run on from its last report; -1 when it is not the song playing.
static double placeNow(NSString *uri) {
    SPTPlayerState *state = SGPlayerState();
    if (![SGURIString(state.track.URI) isEqualToString:uri]) return -1;
    double at = state.positionAsOfTimestamp;
    if (!state.isPaused && state.timestamp) at += MAX(0, -state.timestamp.timeIntervalSinceNow) * (state.playbackSpeed > 0 ? state.playbackSpeed : 1);
    return MAX(0, at);
}

// Room left for a line under the intro's end, below which the DJ stays quiet rather than talk over the vocals or a drop.
static const NSTimeInterval kLeastRoom = 1.5;

// A shorter line for a room too small: the line's first sentence alone (step 0, the song's name on the iPhone's voice),
// then the DJ's shortest segue (step 1); nil once neither is shorter. `next` gets the parts and their clips.
static BOOL shorten(SGMixDJCue *cue, NSArray<NSString *> *parts, NSArray *clips, int step,
                    void (^next)(NSArray<NSString *> *parts, NSArray *clips, int step)) {
    if (step == 0 && parts.count > 1) {
        next(@[parts.firstObject], clips.count ? @[clips.firstObject] : clips, 1);
        return YES;
    }
    if (step <= 1) {
        NSString *shorter = pickSegue(vibeSegues(), YES, parts.firstObject);
        if (shorter && shorter.length < [parts componentsJoinedByString:@" "].length) {
            NSArray<NSString *> *instead = @[shorter];
            clipsFor(cue.pick[@"uri"], instead, ^(NSArray *shorterClips) {
                next(instead, shorterClips, 2);
            });
            return YES;
        }
    }
    return NO;
}

// Without AutoMix's blend: said at once over the pick's start, done before its intro ends (a strong section, a drop or
// its first sung line), a shorter line when it would run into it, quiet when even the shortest would.
static void sayFitted(SGMixDJCue *cue, NSArray<NSString *> *parts, NSArray *clips, int step) {
    if (!cueLive(cue)) return;
    double place = placeNow(cue.pick[@"uri"]);
    NSString *said;
    double end = place >= 0 ? introEnd(cue.pick[@"uri"], place, &said) : -1;
    if (end < 0) {
        speakLine(parts, clips);
        return;
    }
    // A mood line still being said goes first, so the room is what is left after it (an aside gives way: dropAsides).
    NSTimeInterval busy = busyFor();
    NSTimeInterval room = end - place - kDip - busy, length = lengthOf(parts, clips);
    NSString *after = busy > 0.05 ? [NSString stringWithFormat:@", after %.1f s of what the DJ is saying", busy] : @"";
    if (length <= room + 0.25) {
        SGMixDJNote([NSString stringWithFormat:@"the line (%.1f s) fits the intro of %@ (%.1f s to %@%@)", length, cue.pick[@"title"], end - place, said, after]);
        speakLine(parts, clips);
        return;
    }
    if ((room >= kLeastRoom || cue.essential) && shorten(cue, parts, clips, step, ^(NSArray<NSString *> *shorter, NSArray *shorterClips, int nextStep) {
            SGMixDJNote([NSString stringWithFormat:@"the line (%.1f s) is longer than the intro of %@ (%.1f s to %@%@); a shorter one", length,
                         cue.pick[@"title"], end - place, said, after]);
            sayFitted(cue, shorter, shorterClips, nextStep);
        }))
        return;
    // A new set or mood is said all the same, its shortest line over the vocals: it is the line that matters most.
    if (cue.essential) {
        SGMixDJNote([NSString stringWithFormat:@"the line for %@ (%.1f s) runs past %@ (%.1f s%@), said all the same: %@", cue.pick[@"title"], length,
                     said, end - place, after, sg_decidedWhy ?: @"a new set or mood"]);
        speakLine(parts, clips);
        return;
    }
    SGMixDJNote([NSString stringWithFormat:@"quiet into %@: %.1f s to %@%@, too little for the line (%.1f s); the next transition talks",
                 cue.pick[@"title"], end - place, said, after, length]);
    quietTurn(cue.generation);
}

static void sayPickNow(SGMixDJCue *cue, NSString *why) {
    SGMixDJNote([NSString stringWithFormat:@"talks over the start of %@ (%@; %@)", cue.pick[@"title"], why, sg_decidedWhy ?: @"Talk"]);
    clipsFor(cue.pick[@"uri"], cue.parts, ^(NSArray *clips) {
        sayFitted(cue, cue.parts, clips, 0);
    });
}

// Whether the pick comes in loud where AutoMix joins it: its entry (`planned`, the plan's own; below 0, the map's usual
// one, SGAutoMixEntryTime) is a drop, or a section within 3 dB of its loudest (AutoMix skips the intro into one). Talking
// over that is talking over the song's vocals.
static BOOL entersLoud(NSString *uri, double planned, NSString **said) {
    SGAutoMixSongMap map;
    if (!SGAutoMixStructureMap(SGAutoMixTrackID(uri), &map) || map.sections < 2) {
        *said = @"no map of the new song";
        return NO;
    }
    double entry = planned >= 0 ? planned : SGAutoMixEntryTime(&map);
    if (entry <= 0) {
        *said = @"the new song comes in from its start";
        return NO;
    }
    if (SGAutoMixEntryIsDrop(&map, entry)) {
        *said = [NSString stringWithFormat:@"the new song comes in on a drop at %.0f s", entry];
        return YES;
    }
    double loudest = -INFINITY, there = -INFINITY;
    for (int i = 0; i < map.sections; i++) {
        loudest = MAX(loudest, map.sectionLoudness[i]);
        if (map.sectionStart[i] <= entry + 0.5) there = map.sectionLoudness[i];
    }
    BOOL loud = there >= loudest - 3;
    *said = [NSString stringWithFormat:@"the new song comes in at %.0f s, %@", entry, loud ? @"a loud section" : @"a quieter section"];
    return loud;
}

// Seconds from now, for the log.
static NSString *fromNow(CFAbsoluteTime at) {
    return [NSString stringWithFormat:@"%+.1f s", at - CFAbsoluteTimeGetCurrent()];
}

// A song's synced lines, when the lyrics engine keeps them already (nothing is asked for here); nil without timing.
static NSArray<SGKaraokeLine *> *syncedLines(NSString *uri) {
    NSArray<SGKaraokeLine *> *lines = SGKaraokeLinesForTrack(SGAutoMixTrackID(uri));
    return lines.count && SGKaraokeLinesTiming(lines) != SGKaraokeTimingNone ? lines : nil;
}

// Where the synced lyrics put singing around the blend, on the clock: when the old song's last line begun before its
// cue (`exit`, its second on the cue) is sung out, and when the new song's first line heard in the blend begins
// (`entry`, its second on the cue). Each 0 when not known. Both songs play at about 1x here (AutoMix blends at 1x only).
static void lyricsAround(SGMixDJCue *cue, NSString *from, double exit, double entry) {
    NSMutableArray<NSString *> *said = [NSMutableArray array];
    NSArray<SGKaraokeLine *> *old = exit >= 0 && from ? syncedLines(from) : nil;
    if (old) {
        NSInteger last = -1;
        for (SGKaraokeLine *line in old) {
            if (line.start >= exit * 1000) break;   // kept in time order (SGKaraokeInTimeOrder)
            if (line.end > 0) last = MAX(last, SGKaraokeSungEnd(line));
        }
        if (last > 0) {
            cue.oldSung = cue.cue + (last / 1000.0 - exit);
            [said addObject:[NSString stringWithFormat:@"the old song's last line sung by %@", fromNow(cue.oldSung)]];
        }
    }
    NSArray<SGKaraokeLine *> *fresh = entry >= 0 ? syncedLines(cue.pick[@"uri"]) : nil;
    if (fresh) {
        // The new song's second as the blend starts: what comes before is not heard.
        double heardFrom = entry - (cue.cue - cue.start);
        for (SGKaraokeLine *line in fresh) {
            if (line.end <= 0 || SGKaraokeSungEnd(line) <= heardFrom * 1000) continue;
            cue.newSings = cue.cue + (MAX(line.start / 1000.0, heardFrom) - entry);
            [said addObject:[NSString stringWithFormat:@"the new song sings from %@", fromNow(cue.newSings)]];
            break;
        }
    }
    cue.lyrics = said.count ? [said componentsJoinedByString:@", "] : @"no synced lyrics kept for either";
}

// The line placed over the blend and set off; `step` is how far it may still be shortened to fit: its first sentence
// alone (the song's name on the iPhone's voice), then, before a loud entry, the DJ's shortest segue.
static void placeOverBlend(SGMixDJCue *cue, NSArray<NSString *> *parts, NSArray *clips, int step) {
    if (!cueLive(cue)) {
        SGMixDJNote([NSString stringWithFormat:@"the line for %@ was dropped: it stopped playing or was paused", cue.pick[@"title"]]);
        return;
    }
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    // Done by the cue when the new song comes in loud, else by the blend's end; and either way before the new song's
    // intro is over (its first strong section, drop or sung line), which past a quiet entry may run on after the blend
    // (kIntroRun at most), so a longer line lands over the intro.
    CFAbsoluteTime wall = cue.introEnds > 0 ? cue.introEnds : 0;
    if (cue.newSings > 0 && (!wall || cue.newSings < wall)) wall = cue.newSings;
    CFAbsoluteTime latestEnd = cue.loud ? cue.cue - 0.25 : cue.end + 0.5;
    if (wall > 0) latestEnd = cue.loud ? MIN(latestEnd, wall - 0.3) : MIN(wall - 0.3, cue.end + kIntroRun);
    BOOL hard = cue.loud || wall > 0;
    // After a mood line still being said (an aside gives way: dropAsides).
    CFAbsoluteTime earliest = MAX(now + MAX(kDip, busyFor()), cue.start - kOverOutro);
    NSTimeInterval length = lengthOf(parts, clips);
    if (earliest + length > latestEnd + 0.5) {
        NSString *what = hard ? @"would run into the new song's entry or vocals" : @"is longer than the blend leaves";
        // With nothing to keep clear of but the blend's end (no map or lyrics say more), only the first sentence alone,
        // as before; a segue in place of the song's name only to keep off a drop or the vocals.
        if ((hard || (step == 0 && parts.count > 1)) && shorten(cue, parts, clips, step, ^(NSArray<NSString *> *shorter, NSArray *shorterClips, int nextStep) {
                SGMixDJNote([NSString stringWithFormat:@"the line (%.1f s) %@; %@", length, what,
                             nextStep == 1 ? @"its first sentence alone" : @"a shorter segue"]);
                placeOverBlend(cue, shorter, shorterClips, nextStep);
            }))
            return;
        // Nothing shorter: quiet rather than talking over a drop or the vocals, but for a new set or mood, said all the
        // same.
        if (hard && earliest + length > latestEnd + 1) {
            if (!cue.essential) {
                SGMixDJNote([NSString stringWithFormat:@"quiet into %@: even its shortest line (%.1f s) would run %.1f s into %@; the next "
                             @"transition talks", cue.pick[@"title"], length, earliest + length - latestEnd, cue.intro ?: cue.entry]);
                quietTurn(cue.generation);
                return;
            }
            SGMixDJNote([NSString stringWithFormat:@"the line for %@ (%.1f s) runs %.1f s into %@, said all the same: %@", cue.pick[@"title"],
                         length, earliest + length - latestEnd, cue.intro ?: cue.entry, sg_decidedWhy ?: @"a new set or mood"]);
        }
    }
    if (earliest > cue.end + 3 && !cue.essential) {
        SGMixDJNote([NSString stringWithFormat:@"the line for %@ came after the blend was over; the DJ stays quiet, and the next transition talks",
                     cue.pick[@"title"]]);
        quietTurn(cue.generation);
        return;
    }
    // Kept clear of the singing where the lyrics say where it is, each only while the line still fits: done before the
    // new song's first sung line (talking over the vocals coming in is the worse), then begun after the old song's last.
    CFAbsoluteTime from = earliest, until = latestEnd;
    NSMutableArray<NSString *> *clear = [NSMutableArray array];
    if (cue.newSings > 0 && cue.newSings - 0.3 < until && from + length <= cue.newSings - 0.3) {
        until = cue.newSings - 0.3;
        [clear addObject:@"done before the new song's first sung line"];
    }
    if (cue.oldSung > 0 && cue.oldSung + 0.3 > from && cue.oldSung + 0.3 + length <= until) {
        from = cue.oldSung + 0.3;
        [clear addObject:@"after the old song's last sung line"];
    }
    // In as the blend starts; earlier, over the old song's outro, when that is what it takes to be done in time.
    CFAbsoluteTime voice = MAX(from, MIN(cue.start, until - length));
    NSTimeInterval over = voice + length - latestEnd;
    SGMixDJNote([NSString stringWithFormat:@"talks over the blend into %@ (%@): blend %@ to %@, cue %@ (%@); intro: %@; lyrics: %@; line %.1f s from %@%@%@",
                 cue.pick[@"title"], sg_decidedWhy ?: @"Talk", fromNow(cue.start), fromNow(cue.end), fromNow(cue.cue), cue.entry,
                 cue.introEnds > 0 ? [NSString stringWithFormat:@"%@, ends %@", cue.intro, fromNow(cue.introEnds)] : cue.intro ?: @"not looked at",
                 cue.lyrics ?: @"not looked at", length, fromNow(voice),
                 clear.count ? [NSString stringWithFormat:@" (%@)", [clear componentsJoinedByString:@", "]] : @"",
                 over > 0.05 ? [NSString stringWithFormat:@", %.1f s past where it should end", over] : @""]);
    // Set off a dip's length before the first word: the music dips, then the DJ speaks.
    NSTimeInterval wait = MAX(0, voice - kDip - now);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (!cueLive(cue)) {
            SGMixDJNote([NSString stringWithFormat:@"the line for %@ was dropped before its moment", cue.pick[@"title"]]);
            return;
        }
        speakLine(parts, clips);
    });
}

static BOOL sameTitle(NSString *a, NSString *b) {
    return !b.length || !a.length || [a caseInsensitiveCompare:b] == NSOrderedSame;
}

// Spotify can advance to the new song while the old one is still audible.
// A committed blend is the final chance to name the pick before the first beat.
static void announceAtBlend(SGMixDJCue *cue, NSDate *start) {
    double delay = SGMixDJAnnouncementDelay(start.timeIntervalSinceNow, lengthOf(cue.parts, nil));
    if (delay < 0) {
        quietTurn(cue.generation);
        SGMixDJNote(@"not enough time to announce the pick before the blend");
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        NSDate *actual, *end;
        NSString *title;
        if (!cueLive(cue) || !announceBefore() || voiceMuted() || SGSleepTimerIsFading() ||
            !SGAutoMixUpcoming(&actual, &end, &title) || !sameTitle(title, cue.pick[@"title"]) ||
            fabs([actual timeIntervalSinceDate:start]) > 0.4 || busyFor() > kDip ||
            SGMixDJAnnouncementDelay(actual.timeIntervalSinceNow, lengthOf(cue.parts, nil)) < 0) {
            quietTurn(cue.generation);
            return;
        }
        speakLine(cue.parts, nil);
    });
}

static void waitForBlend(SGMixDJCue *cue) {
    if (cue.generation != sg_cue) return;
    if (!cueLive(cue)) {
        SGMixDJNote([NSString stringWithFormat:@"stopped waiting for the blend into %@: it stopped playing or was paused", cue.pick[@"title"]]);
        return;
    }
    NSTimeInterval waited = CFAbsoluteTimeGetCurrent() - cue.asked;
    NSDate *start, *end;
    NSString *title;
    if (SGAutoMixUpcoming(&start, &end, &title)) {
        if (announceBefore()) {
            if (sameTitle(title, cue.pick[@"title"])) announceAtBlend(cue, start);
            else quietTurn(cue.generation);
            return;
        }
        if (!sameTitle(title, cue.pick[@"title"])) {
            // A blend out of the pick into the song after it: the one into the pick went by unseen.
            if (waited < 20) sayPickNow(cue, @"its own blend went by unseen");
            else {
                SGMixDJNote([NSString stringWithFormat:@"the blend into %@ went by unseen; the DJ stays quiet, and the next transition talks",
                             cue.pick[@"title"]]);
                quietTurn(cue.generation);
            }
            return;
        }
        cue.start = start.timeIntervalSinceReferenceDate;
        cue.end = end.timeIntervalSinceReferenceDate;
        // The plan as the engine plays it: its cue, after the overlap's first half, and the second the new song is
        // joined at. Without it, the plan's fade after the cue taken as a beat or two, and the map's usual entry.
        NSString *from;
        double exit = -1, joined = -1, before = 0, after = 0;
        if (SGAutoMixPlannedBlend(&from, &exit, &joined, &before, &after)) cue.cue = MIN(cue.end, cue.start + before);
        else cue.cue = cue.end - MIN(1.5, (cue.end - cue.start) * 0.2);
        NSString *entry;
        cue.loud = entersLoud(cue.pick[@"uri"], joined, &entry);
        cue.entry = joined >= 0 ? entry : [entry stringByAppendingString:@" (AutoMix's usual entry; the plan named none)"];
        lyricsAround(cue, from, exit, joined);
        // Where the new song's intro ends after its entry (the plan's, else the map's usual one).
        SGAutoMixSongMap map;
        double entered = joined >= 0 ? joined : SGAutoMixStructureMap(SGAutoMixTrackID(cue.pick[@"uri"]), &map) ? SGAutoMixEntryTime(&map) : -1;
        if (entered >= 0) {
            NSString *intro;
            double ends = introEnd(cue.pick[@"uri"], entered, &intro);
            if (ends >= 0) cue.introEnds = cue.cue + (ends - entered);
            cue.intro = intro;
        }
        clipsFor(cue.pick[@"uri"], cue.parts, ^(NSArray *clips) {
            placeOverBlend(cue, cue.parts, clips, 0);
        });
        return;
    }
    SGAutoMixPhase phase = SGAutoMixEnginePhase();
    if (announceBefore() && (phase == SGAutoMixIdle || (phase == SGAutoMixMixing && waited > 2) || waited > kBlendWait)) {
        quietTurn(cue.generation);
        return;
    }
    if (phase == SGAutoMixIdle) {
        sayPickNow(cue, waited < 1 ? @"AutoMix is not blending into it" : @"AutoMix let its blend go");
        return;
    }
    // Mixing with no blend ahead: it is over, its plan never seen.
    if (phase == SGAutoMixMixing && waited > 2) {
        sayPickNow(cue, @"its blend was over before it was seen");
        return;
    }
    if (waited > kBlendWait) {
        sayPickNow(cue, @"AutoMix planned no blend in time");
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kBlendPoll * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        waitForBlend(cue);
    });
}

#pragma mark - talking over the old song's end

// Without AutoMix a pick starts as the old song ends, and many songs sing within their first two seconds: a line said
// over the new song's start would be cut to nothing. So while the DJ's pick is next, as the old song nears its end, a
// line that would not fit a pick singing within kSingsSoon starts over the old song's last seconds instead (kOverOutro at
// most), the music dipped, timed to be done as the singing starts, the way a radio DJ talks up a record. Its turn is
// counted as the pick starts (SGMixDJTalkOverPick); should the line not fit even so, it is left to the pick's start.
static const NSTimeInterval kOutroLook = 8, kSingsSoon = 2.5;
// The wait armed last: for which pick, under which sg_cue, firing when; each arming lets the one before go.
static NSUInteger sg_outroArm, sg_outroCue;
static NSString *sg_outroFor;
static CFAbsoluteTime sg_outroAt;

// Seconds on the clock until the song playing ends; -1 when not known.
static NSTimeInterval songLeft(SPTPlayerState *state) {
    if (!state || state.duration <= 0) return -1;
    double speed = state.playbackSpeed > 0 ? state.playbackSpeed : 1;
    double at = state.positionAsOfTimestamp;
    if (!state.isPaused && state.timestamp) at += MAX(0, -state.timestamp.timeIntervalSinceNow) * speed;
    return MAX(0, state.duration - at) / speed;
}

// Whether an aside of `text`, said now, would still be sounding when the pick's line may start: without AutoMix (whose
// blend the line waits for, and asides with it), while the DJ's pick is next and has a line ready, a line that may begin
// kOverOutro before the song's end. Then the aside is not started at all, rather than give way to the line halfway.
static BOOL asideWouldClash(NSString *text) {
    if (SGAutoMixEngineOn() || !sg_preparedParts.count || !sg_preparedFor || !SGMixDJPickIsNext(sg_preparedFor)) return NO;
    SPTPlayerState *state = SGPlayerState();
    NSTimeInterval left = state.isPaused ? -1 : songLeft(state);
    if (left < 0) return NO;
    NSTimeInterval length = kDip + speakable(withoutTags(text ?: @"")).length / 14.0 + 0.3;
    return length > left - kOverOutro;
}

static void placeOverOutro(SGMixDJCue *cue, NSArray<NSString *> *parts, NSArray *clips, int step) {
    NSString *uri = cue.pick[@"uri"];
    SPTPlayerState *state = SGPlayerState();
    // Armed again since (a seek, say): that wait places the line.
    if (cue.arm != sg_outroArm) return;
    if (cue.generation != sg_cue || state.isPaused || !SGMixDJPickIsNext(uri)) {
        if (cue.generation == sg_cue) sg_waiting = NO;
        return;
    }
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent(), ends = now + songLeft(state);
    // Done a moment before the pick's first sung line (or strong section), after anything the DJ is still saying.
    CFAbsoluteTime until = ends + cue.introEnds - 0.3, earliest = MAX(now + MAX(kDip, busyFor()), ends - kOverOutro);
    NSTimeInterval length = lengthOf(parts, clips);
    if (earliest + length > until + 0.25) {
        if (shorten(cue, parts, clips, step, ^(NSArray<NSString *> *shorter, NSArray *shorterClips, int nextStep) {
                SGMixDJNote([NSString stringWithFormat:@"the line (%.1f s) is longer than the old song's end leaves; a shorter one", length]);
                placeOverOutro(cue, shorter, shorterClips, nextStep);
            }))
            return;
        sg_waiting = NO;
        SGMixDJNote([NSString stringWithFormat:@"even the shortest line (%.1f s) does not fit before %@ sings; left to its start", length, cue.pick[@"title"]]);
        return;
    }
    CFAbsoluteTime voice = MAX(earliest, until - length);
    SGMixDJNote([NSString stringWithFormat:@"talks over the old song's end into %@ (%@): it ends %@, %@; line %.1f s from %@",
                 cue.pick[@"title"], sg_decidedWhy ?: @"Talk", fromNow(ends), cue.intro, length, fromNow(voice)]);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(MAX(0, voice - kDip - now) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (cue.generation != sg_cue || cue.arm != sg_outroArm) return;
        if (SGPlayerState().isPaused || !SGMixDJPickIsNext(uri)) {
            sg_waiting = NO;
            SGMixDJNote([NSString stringWithFormat:@"the line for %@ was dropped before its moment: paused, or the pick is no longer next", cue.pick[@"title"]]);
            return;
        }
        speakLine(parts, clips);
        sg_saidEarly = uri;
    });
}

static void talkUpPick(NSDictionary *pick, NSUInteger generation) {
    NSString *uri = pick[@"uri"];
    if (generation != sg_cue || SGAutoMixEngineOn() || SGPlayerState().isPaused || !SGMixDJPickIsNext(uri)) return;
    NSString *intro;
    double sings = introEnd(uri, 0, &intro);
    // Room enough at its start, or nothing says how much: the line is said over its start (SGMixDJTalkOverPick).
    if (sings < 0 || sings >= kSingsSoon) return;
    NSArray<NSString *> *parts = talkFor(pick);
    if (!parts.count) return;
    SGMixDJCue *cue = [SGMixDJCue new];
    cue.pick = pick;
    cue.parts = parts;
    cue.generation = generation;
    cue.asked = CFAbsoluteTimeGetCurrent();
    cue.essential = sg_decidedEssential;
    cue.introEnds = sings;
    cue.intro = intro;
    cue.arm = sg_outroArm;
    sg_waiting = YES;
    sg_waitingCue = generation;
    clipsFor(uri, parts, ^(NSArray *clips) {
        placeOverOutro(cue, parts, clips, 0);
    });
}

static double untilTransition(NSString *uri, SPTPlayerState *state) {
    if (!state || state.isPaused || !state.isPlaying || state.isLoading) return -1;
    if (!SGAutoMixEngineOn()) return songLeft(state);
    double start = SGAutoMixGatherStart(uri, state.duration);
    if (start < 0) return SGAutoMixGatheringInto() ? -1 : songLeft(state);
    double speed = state.playbackSpeed > 0 ? state.playbackSpeed : 1;
    return songLeft(state) - (state.duration - start) / speed;
}

// One pending timer, rearmed only when the predicted start moves. A seek,
// manual queue edit, repeat, pause or changed setting invalidates the wait.
static NSTimer *sg_announceTimer;
static void armAnnouncement(NSDictionary *pick) {
    NSString *uri = pick[@"uri"];
    NSArray *parts = talkFor(pick);
    if (!parts.count) return;
    double length = lengthOf(parts, nil);
    double delay = SGMixDJAnnouncementDelay(untilTransition(uri, SGPlayerState()), length);
    if (delay < 0) return;
    if (sg_announceTimer && sg_outroCue == sg_cue && [sg_outroFor isEqualToString:uri] &&
        fabs(sg_announceTimer.fireDate.timeIntervalSinceNow - delay) < .4) return;
    [sg_announceTimer invalidate];
    sg_outroFor = uri;
    NSUInteger generation = sg_outroCue = sg_cue;
    sg_announceTimer = [NSTimer scheduledTimerWithTimeInterval:delay repeats:NO block:^(NSTimer *timer) {
        if (sg_announceTimer != timer) return;
        sg_announceTimer = nil;
        if (generation != sg_cue || !announceBefore() || voiceMuted() || SGSleepTimerIsFading() ||
            !SGMixDJPickIsNext(uri) || [sg_saidEarly isEqualToString:uri]) return;
        double left = SGMixDJAnnouncementDelay(untilTransition(uri, SGPlayerState()), length);
        if (left > .4) { armAnnouncement(pick); return; }
        if (left < 0 || busyFor() > kDip) return;
        sg_saidEarly = uri;
        SGMixDJNote(@"announcing the next pick before the transition");
        speakLine(parts, nil);
    }];
}

void SGMixDJVoiceSettingsChanged(void) {
    [sg_announceTimer invalidate];
    sg_announceTimer = nil;
    sg_outroFor = nil;
    sg_outroArm++;
    sg_decidedFor = nil;
    if (voiceMuted()) { SGMixDJHush(); return; }
    if (SGMixDJPickTalkWaiting() && !sg_saidEarly) stopPickTalk();
    if (SGMixDJPickIsNext(sg_preparedFor) && ![sg_saidEarly isEqualToString:sg_preparedFor]) {
        SGMixDJPrepareTalk(sg_preparedPick);
        if (!announceBefore()) SGMixDJTalkBeforePick(sg_preparedPick);
    }
}

void SGMixDJTalkBeforePick(NSDictionary *pick) {
    if (SGSleepTimerIsFading()) return;
    NSString *uri = pick[@"uri"];
    if (!uri || !pick[@"title"] || voiceMuted() || [sg_saidEarly isEqualToString:uri]) return;
    if (announceBefore()) { armAnnouncement(pick); return; }
    if (SGAutoMixEngineOn()) return;
    SPTPlayerState *state = SGPlayerState();
    NSTimeInterval left = state.isPaused ? -1 : songLeft(state);
    if (left < 2) return;
    NSTimeInterval wait = MAX(0, left - kOutroLook);
    CFAbsoluteTime fire = CFAbsoluteTimeGetCurrent() + wait;
    // Armed already for this pick at about this moment: nothing changed.
    if ([sg_outroFor isEqualToString:uri] && sg_outroCue == sg_cue && fabs(fire - sg_outroAt) < 0.5) return;
    sg_outroFor = uri;
    sg_outroCue = sg_cue;
    sg_outroAt = fire;
    NSUInteger arm = ++sg_outroArm, generation = sg_cue;
    NSDictionary *held = [pick copy];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (arm == sg_outroArm) talkUpPick(held, generation);
    });
}

void SGMixDJTalkOverPick(NSDictionary *pick) {
    [sg_announceTimer invalidate];
    sg_announceTimer = nil;
    // Its line began over the old song's end (talkUpPick): it was said, whether it is still going on or done already
    // (a pick that sings at once has it end just before), so it is never said again, and the turn counts as talked.
    NSString *early = sg_saidEarly;
    sg_saidEarly = nil;
    if (early && [pick[@"uri"] isEqualToString:early]) {
        countTurn(early);
        SGMixDJNote([NSString stringWithFormat:@"%@ starts; its line was said over the old song's end%@", pick[@"title"],
                     speaker().sounding ? @" and goes on" : @""]);
        return;
    }
    stopPickTalk();
    if (!pick[@"title"] || SGSleepTimerIsFading()) return;
    if (voiceMuted()) {
        SGMixDJNote([NSString stringWithFormat:@"quiet into %@: Talk is Off", pick[@"title"]]);
        return;
    }
    NSArray<NSString *> *parts = talkFor(pick);
    countTurn(pick[@"uri"]);
    if (!parts.count) {
        SGMixDJNote([NSString stringWithFormat:@"quiet into %@: %@", pick[@"title"], sg_decidedWhy ?: @"nothing to say"]);
        return;
    }
    if (SGPlayerState().isPaused) {
        SGMixDJNote([NSString stringWithFormat:@"quiet into %@: paused; the next transition talks", pick[@"title"]]);
        quietTurn(sg_cue);
        return;
    }
    SGMixDJCue *cue = [SGMixDJCue new];
    cue.pick = pick;
    cue.parts = parts;
    cue.generation = sg_cue;
    cue.asked = CFAbsoluteTimeGetCurrent();
    cue.essential = sg_decidedEssential;
    sg_waiting = YES;
    sg_waitingCue = cue.generation;
    if (SGAutoMixEngineOn()) {
        SGPlaybackTransition(@"DJ waiting for the blend");
        waitForBlend(cue);
        return;
    }
    if (announceBefore()) quietTurn(cue.generation);
    else sayPickNow(cue, @"AutoMix is off");
}

void SGMixDJHush(void) {
    [sg_announceTimer invalidate];
    sg_announceTimer = nil;
    SGMixDJSpeaker *s = speaker();
    if (s.sounding || s.ducked || s.holds) { stopSpeaking(); return; }
    // Also invalidate a pending clip or cue that has not started playing yet.
    s.epoch++;
    sg_cue++;
    sg_saidEarly = nil;
}

#pragma mark - choosing a voice

static void sample(void) {
    NSDictionary *persona = personaFor(SGMixDJVibeURI(), SGMixDJVibeName());
    stopSpeaking();
    say([NSString stringWithFormat:@"Hey, it's %@. This is how I'll sound between your songs.", persona[@"name"]], persona, SGMixDJSaidMood);
}

// A voice's name as ElevenLabs gives it ("Sarah - Mature, Reassuring, Confident") is a name and what it sounds like:
// the name on the row's first line, the rest with its accent and use under it.
static NSDictionary *elevenItem(NSDictionary *voice) {
    NSString *name = voice[@"name"];
    NSMutableArray<NSString *> *about = [NSMutableArray array];
    NSRange dash = [name rangeOfString:@" - "];
    if (dash.location != NSNotFound && dash.location > 0) {
        [about addObject:[name substringFromIndex:NSMaxRange(dash)]];
        name = [name substringToIndex:dash.location];
    }
    for (NSString *key in @[@"accent", @"about"]) {
        NSString *value = voice[key];
        if (![value isKindOfClass:NSString.class] || !value.length) continue;
        NSString *shown = [value stringByReplacingOccurrencesOfString:@"_" withString:@" "].capitalizedString;
        BOOL said = NO;
        for (NSString *already in about) if ([already.lowercaseString containsString:shown.lowercaseString]) said = YES;
        if (!said) [about addObject:shown];
    }
    return @{@"id": voice[@"id"], @"name": name, @"detail": [about componentsJoinedByString:@", "]};
}

static NSString *const kElevenNote = @"Tap a voice to hear it. The voices are your ElevenLabs account's; a sample uses a few credits the first time.";

// The ElevenLabs voices in the picker's sections, and what a tap on one does.
static NSArray<NSDictionary *> *elevenSections(NSArray<NSDictionary *> *voices) {
    NSMutableArray<NSDictionary *> *female = [NSMutableArray array], *male = [NSMutableArray array], *other = [NSMutableArray array];
    for (NSDictionary *voice in voices) {
        NSDictionary *item = elevenItem(voice);
        if ([voice[@"gender"] isEqualToString:@"female"]) [female addObject:item];
        else if ([voice[@"gender"] isEqualToString:@"male"]) [male addObject:item];
        else [other addObject:item];
    }
    NSMutableArray<NSDictionary *> *sections = [NSMutableArray arrayWithObject:@{@"title": @"", @"items": @[
        @{@"name": @"Automatic", @"detail": @"Each vibe's DJ gets a voice of its own that suits its name."}]}];
    if (female.count) [sections addObject:@{@"title": @"Female", @"items": female}];
    if (male.count) [sections addObject:@{@"title": @"Male", @"items": male}];
    if (other.count) [sections addObject:@{@"title": @"Other", @"items": other}];
    return sections;
}

static NSString *elevenCurrent(void) {
    NSString *current = [NSUserDefaults.standardUserDefaults stringForKey:SGKeyMixDJElevenVoice];
    return current.length ? current : nil;
}

static void (^elevenChose(void (^changed)(void)))(NSString *) {
    return ^(NSString *identifier) {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        if (identifier) [defaults setObject:identifier forKey:SGKeyMixDJElevenVoice];
        else [defaults removeObjectForKey:SGKeyMixDJElevenVoice];
        SGPrefsChanged();
        if (changed) changed();
        sample();
    };
}

void SGMixDJChooseVoice(void (^changed)(void)) {
    if (SGMixDJElevenHasKey()) {
        NSArray<NSDictionary *> *voices = SGMixDJElevenVoices();
        if (voices.count) {
            SGMixDJShowVoicePicker(kElevenNote, elevenSections(voices), elevenCurrent(), elevenChose(changed));
            return;
        }
        // The sheet comes up at once and fills in when ElevenLabs answers; a failure is said in it, not in an alert
        // over it.
        UIViewController *picker = SGMixDJShowVoicePickerLoading(@"Loading your ElevenLabs voices…");
        SGMixDJElevenLoadVoices(^(NSArray<NSDictionary *> *found, NSString *error) {
            if (found.count) {
                SGMixDJVoicePickerFill(picker, kElevenNote, elevenSections(found), elevenCurrent(), elevenChose(changed));
                return;
            }
            SGMixDJVoicePickerFailed(picker, [NSString stringWithFormat:@"ElevenLabs didn't list your voices (%@). Check the key can read "
                                                                        @"voices, then close this and try again.", error ?: @"none"]);
        });
        return;
    }
    NSArray<AVSpeechSynthesisVoice *> *voices = englishVoices();
    NSMutableArray<NSDictionary *> *items = [NSMutableArray array];
    for (AVSpeechSynthesisVoice *voice in voices) {
        NSString *quality = qualityName(voice);
        NSString *language = [NSLocale.currentLocale localizedStringForLocaleIdentifier:voice.language] ?: voice.language;
        [items addObject:@{@"id": voice.identifier, @"name": voice.name,
                           @"detail": quality ? [NSString stringWithFormat:@"%@, %@", quality, language] : language}];
    }
    NSArray<NSDictionary *> *sections = @[
        @{@"title": @"", @"items": @[@{@"name": @"Automatic", @"detail": @"Each vibe's DJ gets one of the most natural voices installed, of its kind, with a pitch and pace of its own."}]},
        @{@"title": @"On this iPhone", @"items": items},
    ];
    NSString *current = [NSUserDefaults.standardUserDefaults stringForKey:SGKeyMixDJVoice];
    SGMixDJShowVoicePicker(@"Premium and Enhanced voices sound the most natural: download them in Settings › Accessibility › Spoken "
                           @"Content › Voices › English. For a voice that sounds like a person, add an ElevenLabs key.",
                           sections, current.length ? current : nil, ^(NSString *identifier) {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        if (identifier) [defaults setObject:identifier forKey:SGKeyMixDJVoice];
        else [defaults removeObjectForKey:SGKeyMixDJVoice];
        SGPrefsChanged();
        if (changed) changed();
        sample();
    });
}
