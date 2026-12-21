// MixDJEleven.h says what this is. ElevenLabs' API: POST /v1/text-to-speech/{voice_id} (xi-api-key, JSON text,
// model_id, voice_settings) answers MP3; GET /v2/voices lists the account's voices (labels.gender, labels.accent);
// GET /v1/user/subscription gives character_count and character_limit. eleven_v4_turbo performs audio tags; an
// account it is refused to falls back to eleven_flash_v2_5 for the session.
#import "Core/SGGlass.h"
#import <UIKit/UIKit.h>
#import <CommonCrypto/CommonDigest.h>
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "MixDJ.h"
#import "MixDJEleven.h"
#import "Shared/AlbumQueue/AlbumQueue.h"

static NSString *const kService = @"Spotifix.DJ.ElevenLabs", *const kAccount = @"api-key";
static NSString *const kAPI = @"https://api.elevenlabs.io";
static NSString *const kVoicesKey = @"spotifyglass.mixdj.elevenVoices";       // {at, voices}
static NSString *const kExpressive = @"eleven_v4_turbo", *const kFallback = @"eleven_flash_v2_5";

#pragma mark - the key

static NSDictionary *keyQuery(void) {
    return @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
             (__bridge id)kSecAttrService: kService, (__bridge id)kSecAttrAccount: kAccount};
}

static NSString *storedKey(void) {
    NSMutableDictionary *query = [keyQuery() mutableCopy];
    query[(__bridge id)kSecReturnData] = @YES;
    query[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
    CFTypeRef data = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)query, &data) != errSecSuccess || !data) return nil;
    NSString *value = [[NSString alloc] initWithData:(__bridge_transfer NSData *)data encoding:NSUTF8StringEncoding];
    return value.length ? value : nil;
}

static void storeKey(NSString *value) {
    SecItemDelete((__bridge CFDictionaryRef)keyQuery());
    if (!value.length) return;
    NSMutableDictionary *item = [keyQuery() mutableCopy];
    item[(__bridge id)kSecValueData] = [value dataUsingEncoding:NSUTF8StringEncoding];
    item[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    OSStatus status = SecItemAdd((__bridge CFDictionaryRef)item, NULL);
    if (status != errSecSuccess) SGMixDJNote([NSString stringWithFormat:@"the ElevenLabs key could not be kept (%d)", (int)status]);
}

// Read once and kept: the voice asks for it on every line.
static NSString *sg_key;
static void forgetProblems(void);
static BOOL sg_keyRead;

static NSString *key(void) {
    if (!sg_keyRead) {
        sg_key = storedKey();
        sg_keyRead = YES;
    }
    return sg_key;
}

BOOL SGMixDJElevenHasKey(void) {
    return key() != nil;
}

static void tell(NSString *title, NSString *message) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    alert.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

void SGMixDJElevenAskForKey(void (^changed)(void)) {
    NSString *message = @"In ElevenLabs, open Developers › API Keys, create a key with Text to Speech, Voices and User read "
                        @"access, copy it, then tap Paste key. It stays in this iPhone's Keychain. Each line the DJ says is "
                        @"sent to ElevenLabs and uses your credits.";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.mixdj.eleven_key", @"ElevenLabs API key") message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    alert.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mixdj.paste_key", @"Paste key") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSMutableCharacterSet *around = [NSMutableCharacterSet whitespaceAndNewlineCharacterSet];
        [around addCharactersInString:@"\"'“”‘’"];
        UIPasteboard *board = UIPasteboard.generalPasteboard;
        NSString *value = [board.string stringByTrimmingCharactersInSet:around];
        if (value.length < 20 || value.length > 200 || [value hasPrefix:@"sk-ant-"] ||
            [value rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location != NSNotFound) {
            tell(@"No key on the clipboard", @"Copy your ElevenLabs API key (it usually starts with sk_), then tap Paste key again.");
            return;
        }
        storeKey(value);
        sg_key = value;
        sg_keyRead = YES;
        // Another key may be another account: what the last one was refused is tried again.
        forgetProblems();
        // Left on the clipboard, Universal Clipboard would hand the key on to the user's other devices.
        board.items = @[];
        SGMixDJNote(@"an ElevenLabs key was added");
        SGMixDJElevenLoadVoices(^(NSArray<NSDictionary *> *voices, NSString *error) {
            if (error) tell(@"ElevenLabs didn't answer", [NSString stringWithFormat:@"The key is kept, but ElevenLabs didn't list your voices (%@). Check the key has Voices access.", error]);
            if (changed) changed();
        });
        if (changed) changed();
    }]];
    if (SGMixDJElevenHasKey()) {
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mixdj.remove_key", @"Remove key") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            storeKey(nil);
            sg_key = nil;
            forgetProblems();
            SGMixDJNote(@"the ElevenLabs key was removed");
            if (changed) changed();
        }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

#pragma mark - requests

static NSString *errorText(NSData *data, NSInteger status, NSError *error) {
    if (error) return error.localizedDescription;
    id reply = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    id detail = [reply isKindOfClass:NSDictionary.class] ? reply[@"detail"] : nil;
    NSString *said;
    if ([detail isKindOfClass:NSDictionary.class]) {
        id message = detail[@"message"] ?: detail[@"status"];
        if ([message isKindOfClass:NSString.class]) said = message;
        if ([detail[@"status"] isKindOfClass:NSString.class] && ![detail[@"status"] isEqual:said]) said = [NSString stringWithFormat:@"%@ (%@)", said, detail[@"status"]];
    } else if ([detail isKindOfClass:NSString.class]) {
        said = detail;
    } else if ([detail isKindOfClass:NSArray.class] && [detail count] && [[detail firstObject] isKindOfClass:NSDictionary.class]) {
        said = [detail firstObject][@"msg"];
    }
    if (said.length > 200) said = [said substringToIndex:200];
    return said.length ? [NSString stringWithFormat:@"status %ld: %@", (long)status, said] : [NSString stringWithFormat:@"status %ld", (long)status];
}

// `http` is the answer's headers (Retry-After), nil when none came.
static void request(NSString *method, NSString *path, NSDictionary *body, NSString *accept, NSTimeInterval timeout,
                    void (^done)(NSData *data, NSInteger status, NSError *error, NSHTTPURLResponse *http)) {
    NSString *value = key();
    if (!value) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(nil, 0, [NSError errorWithDomain:@"Spotifix" code:1 userInfo:@{NSLocalizedDescriptionKey: @"no key"}], nil); });
        return;
    }
    NSMutableURLRequest *http = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[kAPI stringByAppendingString:path]]];
    http.HTTPMethod = method;
    http.timeoutInterval = timeout;
    [http setValue:value forHTTPHeaderField:@"xi-api-key"];
    [http setValue:accept forHTTPHeaderField:@"Accept"];
    if (body) {
        http.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
        [http setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    [[NSURLSession.sharedSession dataTaskWithRequest:http completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSHTTPURLResponse *http = [response isKindOfClass:NSHTTPURLResponse.class] ? (NSHTTPURLResponse *)response : nil;
        NSInteger status = http ? http.statusCode : 0;
        dispatch_async(dispatch_get_main_queue(), ^{ done(data, status, error, http); });
    }] resume];
}

#pragma mark - failures

// What a failed line means, from the status and the reply's detail (status, code and type, then the message). ElevenLabs
// answers spent credits with 401 too, so the words are read before the status.
typedef NS_ENUM(NSInteger, SGElevenFailure) {
    SGElevenFailureOther,   // offline, a server error, a line it would not take: that line only
    SGElevenFailureKey,     // the key is wrong, revoked or lacks Text to Speech, or the free tier is blocked
    SGElevenFailureQuota,   // the month's credits are spent
    SGElevenFailureVoice,   // the voice needs a paid plan (a library voice on a free account) or is not on the account
    SGElevenFailureModel,   // the expressive model refused to this account
    SGElevenFailureBusy,    // too many requests at once
};

static NSString *const kNeedsPlan = @"This voice needs a paid ElevenLabs plan. Choose another in Voice";

// The failure, and in `problem` how a settings row would say it (nil for a model refusal, which is tried again).
static SGElevenFailure failureOf(NSData *data, NSInteger status, NSError *error, NSString **problem) {
    *problem = nil;
    if (error || status == 0) {
        // No key (removed while a line waited) is no problem to show.
        if (![error.domain isEqualToString:@"Spotifix"]) *problem = @"ElevenLabs couldn't be reached, so the iPhone's voice spoke";
        return SGElevenFailureOther;
    }
    id reply = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    id detail = [reply isKindOfClass:NSDictionary.class] ? reply[@"detail"] : nil;
    NSMutableString *words = [NSMutableString string];
    if ([detail isKindOfClass:NSDictionary.class]) {
        for (NSString *field in @[@"status", @"code", @"type", @"message"]) {
            if ([detail[field] isKindOfClass:NSString.class]) [words appendFormat:@"%@ ", detail[field]];
        }
    } else if ([detail isKindOfClass:NSString.class]) {
        [words appendString:detail];
    } else if ([detail isKindOfClass:NSArray.class] && [detail count] && [[detail firstObject] isKindOfClass:NSDictionary.class] &&
               [[detail firstObject][@"msg"] isKindOfClass:NSString.class]) {
        [words appendString:[detail firstObject][@"msg"]];
    }
    NSString *said = words.lowercaseString;
    BOOL (^says)(NSArray<NSString *> *) = ^BOOL(NSArray<NSString *> *any) {
        for (NSString *each in any) if ([said containsString:each]) return YES;
        return NO;
    };
    // Its abuse block names a paid plan too, so the key's words come first.
    if (says(@[@"detected_unusual_activity", @"unusual activity"])) {
        *problem = @"ElevenLabs blocked free use on this account. Check the account at ElevenLabs";
        return SGElevenFailureKey;
    }
    if (says(@[@"missing_permissions", @"missing the permission"])) {
        *problem = @"The key lacks Text to Speech access. Add one that has it in Voice";
        return SGElevenFailureKey;
    }
    if (says(@[@"invalid_api_key", @"invalid api key", @"needs_authorization"])) {
        *problem = @"ElevenLabs rejected the key. Check it in Voice";
        return SGElevenFailureKey;
    }
    // max_character_limit_exceeded is one line too long, not the month spent.
    if (!says(@[@"max_character_limit"]) && says(@[@"quota", @"credit", @"character limit", @"character_limit"])) {
        *problem = @"Out of credits";
        return SGElevenFailureQuota;
    }
    if (status == 429 || says(@[@"too_many_concurrent", @"system_busy", @"rate_limit", @"rate limit"])) {
        *problem = @"ElevenLabs was busy, so some lines used the iPhone's voice";
        return SGElevenFailureBusy;
    }
    BOOL voice = says(@[@"voice"]), model = says(@[@"model"]);
    if (says(@[@"voice_not_found", @"voice not found"]) || (status == 404 && voice)) {
        *problem = @"This voice isn't on your ElevenLabs account. Choose another in Voice";
        return SGElevenFailureVoice;
    }
    if (status == 402 || says(@[@"paid_plan", @"paid plan", @"payment_required", @"upgrade", @"library voice", @"library_voice"])) {
        // A plan that names the model is the model's; one that names neither is tried on the plain model first, and
        // speakWith calls it the voice's if that is refused too.
        if (model && !voice) return SGElevenFailureModel;
        *problem = kNeedsPlan;
        return voice ? SGElevenFailureVoice : SGElevenFailureModel;
    }
    if (status == 401) {
        *problem = @"ElevenLabs rejected the key. Check it in Voice";
        return SGElevenFailureKey;
    }
    // Any other refusal is tried on the plain model, as before, unless it is about the voice.
    if (status >= 400 && status < 500 && status != 408 && !voice) return SGElevenFailureModel;
    *problem = [NSString stringWithFormat:status >= 500 ? @"ElevenLabs had trouble (status %ld), so the iPhone's voice spoke" : @"ElevenLabs refused a line (status %ld), so the iPhone's voice spoke", (long)status];
    return SGElevenFailureOther;
}

// What stops lines being sent, read by SGMixDJElevenProblem from any thread, so behind one lock. Kept in memory only:
// a launch tries once again.
static NSString *sg_keyProblem;                          // the key was rejected: nothing until it changes
static NSDate *sg_quotaUntil;                            // credits spent: nothing for an hour
static NSMutableDictionary<NSString *, NSString *> *sg_refused;   // {voice_id: why}, while the voice setting is
static NSString *sg_refusedUnder;                        //   this (@"" for Automatic)
static NSString *sg_lastProblem;                         // a passing one, gone with the next line made
static NSString *sg_limitDay;                            // the local day the daily limit was reached on
static NSString *sg_model;

static NSObject *problemLock(void) {
    static NSObject *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSObject new]; });
    return lock;
}

static void forgetProblems(void) {
    @synchronized (problemLock()) {
        sg_keyProblem = nil;
        sg_quotaUntil = nil;
        [sg_refused removeAllObjects];
        sg_lastProblem = nil;
    }
    // Another account may be given the expressive model.
    sg_model = nil;
}

// The refused voices, emptied when the voice setting has changed since. Under the lock.
static NSMutableDictionary<NSString *, NSString *> *refusedVoices(void) {
    NSString *setting = [NSUserDefaults.standardUserDefaults stringForKey:SGKeyMixDJElevenVoice] ?: @"";
    if (!sg_refused) sg_refused = [NSMutableDictionary dictionary];
    if (![sg_refusedUnder isEqualToString:setting]) {
        [sg_refused removeAllObjects];
        sg_refusedUnder = setting;
    }
    return sg_refused;
}

static BOOL voiceRefused(NSString *voiceID) {
    if (!voiceID.length) return NO;
    @synchronized (problemLock()) {
        return refusedVoices()[voiceID] != nil;
    }
}

// The daily limit (below, with the credits): why it holds a new line back, and whether it was reached today.
static NSString *dailyHeld(void);
static NSString *dayOf(NSDate *date);
static void noteSent(long long credits);
static long long creditsFor(NSHTTPURLResponse *http, NSString *model, NSUInteger characters);

// Why a line in `voiceID` is not sent at all, or nil to send it. The daily limit is not out of credits: the DJ's
// iPhone voice says the new words until midnight, and saved clips (asked for before this) still play. Main.
static NSString *heldBack(NSString *voiceID, BOOL *outOfCredits) {
    *outOfCredits = NO;
    @synchronized (problemLock()) {
        if (sg_keyProblem) return [NSString stringWithFormat:@"%@; nothing is sent until the key changes", sg_keyProblem];
        if (sg_quotaUntil && sg_quotaUntil.timeIntervalSinceNow > 0) {
            *outOfCredits = YES;
            return @"out of credits; nothing is sent for an hour";
        }
        NSString *refused = voiceID.length ? refusedVoices()[voiceID] : nil;
        if (refused) return [NSString stringWithFormat:@"%@; that voice is skipped until another is chosen", refused];
    }
    return dailyHeld();
}

// A line failed as `failure` (not Model or a first Busy): what is held back from now on, said once in the log.
static void noteFailure(SGElevenFailure failure, NSString *problem, NSString *voiceID, NSString *why) {
    NSString *line;
    @synchronized (problemLock()) {
        switch (failure) {
            case SGElevenFailureKey:
                if (!sg_keyProblem) line = [NSString stringWithFormat:@"ElevenLabs: %@ (%@); no lines are sent until the key changes", problem, why];
                sg_keyProblem = problem;
                break;
            case SGElevenFailureQuota:
                if (!sg_quotaUntil || sg_quotaUntil.timeIntervalSinceNow <= 0) {
                    line = [NSString stringWithFormat:@"ElevenLabs: out of credits (%@); no lines are sent for an hour", why];
                }
                sg_quotaUntil = [NSDate dateWithTimeIntervalSinceNow:3600];
                break;
            case SGElevenFailureVoice:
                if (voiceID.length && !refusedVoices()[voiceID]) {
                    line = [NSString stringWithFormat:@"ElevenLabs: voice %@ refused (%@); it is skipped until the voice setting changes", voiceID, why];
                    refusedVoices()[voiceID] = problem;
                }
                sg_lastProblem = problem;
                break;
            default:
                sg_lastProblem = problem;
                break;
        }
    }
    if (line) SGMixDJNote(line);
}

NSString *SGMixDJElevenProblem(void) {
    @synchronized (problemLock()) {
        if (sg_keyProblem) return sg_keyProblem;
        if (sg_quotaUntil && sg_quotaUntil.timeIntervalSinceNow > 0) {
            NSDateFormatter *format = [NSDateFormatter new];
            format.dateStyle = NSDateFormatterNoStyle;
            format.timeStyle = NSDateFormatterShortStyle;
            return [NSString stringWithFormat:@"ElevenLabs is out of credits. The iPhone's voice speaks, and the DJ tries again after %@", [format stringFromDate:sg_quotaUntil]];
        }
        if ([sg_limitDay isEqualToString:dayOf(NSDate.date)]) return @"Today's limit is reached. New lines use the iPhone's voice until midnight";
        NSString *chosen = [NSUserDefaults.standardUserDefaults stringForKey:SGKeyMixDJElevenVoice];
        NSString *refused = chosen.length ? refusedVoices()[chosen] : nil;
        return refused ?: sg_lastProblem;
    }
}

#pragma mark - voices

NSArray<NSDictionary *> *SGMixDJElevenVoices(void) {
    NSDictionary *kept = [NSUserDefaults.standardUserDefaults dictionaryForKey:kVoicesKey];
    NSArray *voices = kept[@"voices"];
    return [voices isKindOfClass:NSArray.class] ? voices : @[];
}

static NSString *label(NSDictionary *labels, NSString *name) {
    id value = [labels isKindOfClass:NSDictionary.class] ? labels[name] : nil;
    return [value isKindOfClass:NSString.class] && [value length] ? value : nil;
}

static NSArray<NSDictionary *> *voicesFrom(id json) {
    NSMutableArray<NSDictionary *> *voices = [NSMutableArray array];
    id list = [json isKindOfClass:NSDictionary.class] ? json[@"voices"] : nil;
    for (id each in [list isKindOfClass:NSArray.class] ? list : @[]) {
        if (![each isKindOfClass:NSDictionary.class] || ![each[@"voice_id"] isKindOfClass:NSString.class] || ![each[@"name"] isKindOfClass:NSString.class]) continue;
        NSMutableDictionary *voice = [@{@"id": each[@"voice_id"], @"name": each[@"name"]} mutableCopy];
        NSDictionary *labels = each[@"labels"];
        if (label(labels, @"gender")) voice[@"gender"] = label(labels, @"gender").lowercaseString;
        if (label(labels, @"accent")) voice[@"accent"] = label(labels, @"accent");
        NSString *about = label(labels, @"description") ?: label(labels, @"descriptive") ?: label(labels, @"use_case") ?: label(labels, @"use case");
        if (about) voice[@"about"] = about;
        [voices addObject:voice];
    }
    return voices;
}

void SGMixDJElevenLoadVoices(void (^done)(NSArray<NSDictionary *> *voices, NSString *error)) {
    request(@"GET", @"/v2/voices?page_size=100", nil, @"application/json", 20, ^(NSData *data, NSInteger status, NSError *error, NSHTTPURLResponse *http) {
        id json = status == 200 && data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSArray<NSDictionary *> *voices = voicesFrom(json);
        void (^finish)(NSArray<NSDictionary *> *, NSString *) = ^(NSArray<NSDictionary *> *found, NSString *why) {
            if (found.count) {
                [NSUserDefaults.standardUserDefaults setObject:@{@"at": NSDate.date, @"voices": found} forKey:kVoicesKey];
                SGMixDJNote([NSString stringWithFormat:@"ElevenLabs: %lu voices", (unsigned long)found.count]);
            } else {
                SGMixDJNote([NSString stringWithFormat:@"ElevenLabs voices: %@", why ?: @"none"]);
            }
            done(found.count ? found : nil, found.count ? nil : (why ?: @"no voices"));
        };
        if (voices.count) {
            finish(voices, nil);
            return;
        }
        // The older list, which has the premade voices too.
        NSString *first = status == 200 ? @"no voices" : errorText(data, status, error);
        request(@"GET", @"/v1/voices", nil, @"application/json", 20, ^(NSData *data2, NSInteger status2, NSError *error2, NSHTTPURLResponse *http2) {
            id json2 = status2 == 200 && data2.length ? [NSJSONSerialization JSONObjectWithData:data2 options:0 error:nil] : nil;
            NSArray<NSDictionary *> *older = voicesFrom(json2);
            finish(older, older.count ? nil : (status2 == 200 ? first : errorText(data2, status2, error2)));
        });
    });
}

static NSUInteger stableHash(NSString *text) {
    NSUInteger hash = 5381;
    for (NSUInteger i = 0; i < text.length; i++) hash = hash * 33 + [text characterAtIndex:i];
    return hash;
}

NSString *SGMixDJElevenVoiceFor(NSString *djName, NSString *kind) {
    NSString *chosen = [NSUserDefaults.standardUserDefaults stringForKey:SGKeyMixDJElevenVoice];
    if (chosen.length) return chosen;
    NSArray<NSDictionary *> *voices = SGMixDJElevenVoices();
    // A list kept over a day old is asked again for next time.
    NSDate *at = [NSUserDefaults.standardUserDefaults dictionaryForKey:kVoicesKey][@"at"];
    if (!voices.count || ![at isKindOfClass:NSDate.class] || -at.timeIntervalSinceNow > 86400) {
        static NSDate *askedAt;
        if (!askedAt || -askedAt.timeIntervalSinceNow > 600) {
            askedAt = NSDate.date;
            SGMixDJElevenLoadVoices(^(NSArray<NSDictionary *> *found, NSString *error) {});
        }
    }
    // A voice ElevenLabs refused (a library voice on a free plan) is left out of Automatic's choice.
    NSMutableArray<NSDictionary *> *usable = [NSMutableArray array];
    for (NSDictionary *voice in voices) if (!voiceRefused(voice[@"id"])) [usable addObject:voice];
    NSMutableArray<NSDictionary *> *matching = [NSMutableArray array];
    for (NSDictionary *voice in usable) if ([voice[@"gender"] isEqualToString:kind]) [matching addObject:voice];
    NSArray<NSDictionary *> *pool = matching.count ? matching : usable;
    if (!pool.count) return nil;
    return pool[stableHash(djName ?: @"") % pool.count][@"id"];
}

NSString *SGMixDJElevenVoiceName(void) {
    NSString *chosen = [NSUserDefaults.standardUserDefaults stringForKey:SGKeyMixDJElevenVoice];
    if (!chosen.length) return @"Automatic";
    for (NSDictionary *voice in SGMixDJElevenVoices()) if ([voice[@"id"] isEqualToString:chosen]) return voice[@"name"];
    return @"Chosen voice";
}

#pragma mark - saved clips

static const NSUInteger kSavedMost = 500;

static NSURL *savedFolder(void) {
    NSURL *caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *folder = [caches URLByAppendingPathComponent:@"SpotifixDJVoice" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
    return folder;
}

// One file per model, voice and line: the SHA-256 of the three.
static NSURL *savedFile(NSString *model, NSString *voiceID, NSString *text) {
    NSData *data = [[NSString stringWithFormat:@"%@|%@|%@", model, voiceID, text] dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *hex = [NSMutableString string];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
    return [savedFolder() URLByAppendingPathComponent:[hex stringByAppendingPathExtension:@"mp3"]];
}

static NSArray<NSURL *> *savedFiles(void) {
    return [NSFileManager.defaultManager contentsOfDirectoryAtURL:savedFolder() includingPropertiesForKeys:@[NSURLContentModificationDateKey]
                                                          options:NSDirectoryEnumerationSkipsHiddenFiles error:nil] ?: @[];
}

// The clip, its date moved to now so the ones used lately are the ones kept.
static NSData *savedClip(NSString *model, NSString *voiceID, NSString *text) {
    NSURL *file = savedFile(model, voiceID, text);
    NSData *data = [NSData dataWithContentsOfURL:file];
    if (data.length <= 512) return nil;
    [NSFileManager.defaultManager setAttributes:@{NSFileModificationDate: NSDate.date} ofItemAtPath:file.path error:nil];
    return data;
}

static void saveClip(NSData *clip, NSString *model, NSString *voiceID, NSString *text) {
    NSURL *file = savedFile(model, voiceID, text);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        [clip writeToURL:file atomically:YES];
        NSArray<NSURL *> *files = savedFiles();
        if (files.count <= kSavedMost) return;
        NSArray<NSURL *> *oldest = [files sortedArrayUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) {
            NSDate *x, *y;
            [a getResourceValue:&x forKey:NSURLContentModificationDateKey error:nil];
            [b getResourceValue:&y forKey:NSURLContentModificationDateKey error:nil];
            return [x ?: NSDate.distantPast compare:y ?: NSDate.distantPast];
        }];
        for (NSUInteger i = 0; i < files.count - kSavedMost + 50 && i < oldest.count; i++) [NSFileManager.defaultManager removeItemAtURL:oldest[i] error:nil];
    });
}

NSUInteger SGMixDJElevenSavedCount(void) {
    return savedFiles().count;
}

void SGMixDJElevenClearSaved(void) {
    for (NSURL *file in savedFiles()) [NSFileManager.defaultManager removeItemAtURL:file error:nil];
    SGMixDJNote(@"the DJ's saved clips were cleared");
}

#pragma mark - speech

static NSString *withoutTags(NSString *text) {
    NSString *plain = [text stringByReplacingOccurrencesOfString:@"\\s*\\[[^\\]]{1,30}\\]\\s*" withString:@" "
                                                         options:NSRegularExpressionSearch range:NSMakeRange(0, text.length)];
    return [plain stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

// Two requests out at once at most (the free tier's limit is about that, and more come back 429, so one line's
// sentences would be said in two voices); the rest wait their turn in order. All on main.
static const NSUInteger kAtOnce = 2;
static NSMutableArray *sg_waiting;
static NSUInteger sg_running;

static void nextInTurn(void) {
    while (sg_running < kAtOnce && sg_waiting.count) {
        void (^job)(void (^)(void)) = sg_waiting.firstObject;
        [sg_waiting removeObjectAtIndex:0];
        sg_running++;
        __block BOOL given = NO;
        job(^{
            // The place is given up once, and the next started on a later turn, so a run of lines held back at once
            // does not recurse.
            dispatch_async(dispatch_get_main_queue(), ^{
                if (given) return;
                given = YES;
                sg_running--;
                nextInTurn();
            });
        });
    }
}

// `job` holds one of the places until it calls `finished`.
static void inTurn(void (^job)(void (^finished)(void))) {
    if (!sg_waiting) sg_waiting = [NSMutableArray array];
    [sg_waiting addObject:[job copy]];
    nextInTurn();
}

// How long "too many at once" asks to wait: its Retry-After, else a second and a half, with a little more so two waiting
// do not ask together again; -1 when it asks for over 10 s, which is longer than a line can wait.
static NSTimeInterval busyWait(NSHTTPURLResponse *http) {
    NSString *after = [http valueForHTTPHeaderField:@"Retry-After"];
    double seconds = after.length ? after.doubleValue : 0;
    if (seconds > 10) return -1;
    return MAX(seconds, 1.5) + arc4random_uniform(500) / 1000.0;
}

// One line in its place in the queue: on the plain model once if the expressive one is refused, and once more after a
// wait if ElevenLabs says too many at once. Anything else fails the line, and a rejected key, spent credits or a refused
// voice hold the next ones back (heldBack). `finished` gives the place up.
static void speakWith(NSString *model, NSString *text, NSString *voiceID, BOOL triedPlain, BOOL triedAgain,
                      void (^finished)(void), void (^done)(NSData *mp3, NSString *error, BOOL outOfCredits)) {
    BOOL credits;
    NSString *held = heldBack(voiceID, &credits);
    if (held) {
        finished();
        dispatch_async(dispatch_get_main_queue(), ^{ done(nil, held, credits); });
        return;
    }
    NSString *said = [model isEqualToString:kExpressive] ? text : withoutTags(text);
    NSDictionary *body = @{@"text": said, @"model_id": model,
                           @"voice_settings": @{@"stability": @0.4, @"similarity_boost": @0.8, @"style": @0.35, @"use_speaker_boost": @YES}};
    NSString *path = [NSString stringWithFormat:@"/v1/text-to-speech/%@?output_format=mp3_44100_128", voiceID];
    request(@"POST", path, body, @"audio/mpeg", 15, ^(NSData *data, NSInteger status, NSError *error, NSHTTPURLResponse *http) {
        if (status == 200 && data.length > 512) {
            sg_model = model;
            @synchronized (problemLock()) {
                sg_lastProblem = nil;
            }
            saveClip(data, model, voiceID, text);
            noteSent(creditsFor(http, model, said.length));
            finished();
            done(data, nil, NO);
            return;
        }
        NSString *why = errorText(data, status, error);
        NSString *problem;
        SGElevenFailure failure = failureOf(data, status, error, &problem);
        if (failure == SGElevenFailureModel) {
            // The expressive model refused to this account (its plan, or the model unknown to it): the plain one
            // instead, and for the session once it answers.
            if (!triedPlain && [model isEqualToString:kExpressive]) {
                SGMixDJNote([NSString stringWithFormat:@"ElevenLabs %@ refused (%@); trying %@", kExpressive, why, kFallback]);
                speakWith(kFallback, text, voiceID, YES, triedAgain, finished, done);
                return;
            }
            // Refused on the plain model too: a paid plan it asks for is the voice's, anything else this line's.
            if ([problem isEqualToString:kNeedsPlan]) {
                failure = SGElevenFailureVoice;
            } else {
                failure = SGElevenFailureOther;
                problem = [NSString stringWithFormat:@"ElevenLabs refused a line (status %ld), so the iPhone's voice spoke", (long)status];
            }
        }
        if (failure == SGElevenFailureBusy && !triedAgain) {
            NSTimeInterval wait = busyWait(http);
            if (wait >= 0) {
                SGMixDJNote([NSString stringWithFormat:@"ElevenLabs: too many at once (%@); trying again in %.1f s", why, wait]);
                // The place is kept meanwhile, so nothing else is sent into the same limit.
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    speakWith(model, text, voiceID, triedPlain, YES, finished, done);
                });
                return;
            }
        }
        noteFailure(failure, problem, voiceID, why);
        finished();
        done(nil, why, failure == SGElevenFailureQuota);
    });
}

void SGMixDJElevenSpeak(NSString *text, NSString *voiceID, void (^done)(NSData *mp3, NSString *error, BOOL outOfCredits)) {
    // The queue and the model are main's.
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ SGMixDJElevenSpeak(text, voiceID, done); });
        return;
    }
    if (!voiceID.length || !text.length) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(nil, voiceID.length ? @"nothing to say" : @"no voice yet", NO); });
        return;
    }
    // A line said before in this voice, by either model, plays from the phone: no request, no credits.
    for (NSString *model in @[sg_model ?: kExpressive, [sg_model ?: kExpressive isEqualToString:kExpressive] ? kFallback : kExpressive]) {
        NSData *saved = savedClip(model, voiceID, text);
        if (saved) {
            SGMixDJNote(@"ElevenLabs: a saved clip, no credits");
            dispatch_async(dispatch_get_main_queue(), ^{ done(saved, nil, NO); });
            return;
        }
    }
    BOOL credits;
    NSString *held = heldBack(voiceID, &credits);
    if (held) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(nil, held, credits); });
        return;
    }
    // The model is the one in use when its turn comes, so a refusal met by an earlier line is not met again.
    inTurn(^(void (^finished)(void)) {
        speakWith(sg_model ?: kExpressive, text, voiceID, NO, NO, finished, done);
    });
}

#pragma mark - credits

static NSString *sg_credits;
static NSInteger sg_left = -1;
static NSInteger sg_limit;   // the plan's credits a month, as last read
static NSTimeInterval sg_resetAt;
static NSDate *sg_creditsAt;
static BOOL sg_creditsLoading;

// Days to the reset, at least one; a month when the account does not say.
static double daysLeft(void) {
    double days = sg_resetAt > 0 ? (sg_resetAt - NSDate.date.timeIntervalSince1970) / 86400.0 : 30;
    return MAX(days, 1);
}

NSInteger SGMixDJElevenDailyBudget(void) {
    if (!sg_creditsLoading && SGMixDJElevenHasKey() && (!sg_creditsAt || -sg_creditsAt.timeIntervalSinceNow > 1800)) SGMixDJElevenLoadCredits(nil);
    return sg_left < 0 ? -1 : (NSInteger)(sg_left / daysLeft());
}

double SGMixDJElevenPace(void) {
    NSInteger daily = SGMixDJElevenDailyBudget();
    // An even share of the plan over a month: 10,000 a month is 333 a day, so 322 a day with a day used is on pace.
    double even = sg_limit / 30.0;
    return daily < 0 || even <= 0 ? -1 : daily / even;
}

#pragma mark - today's use

// Today's use, kept across launches: the account's character_count as the local day began (`start`, absent until
// the first reading of a day with nothing before it), the last reading's (`last`), the characters of the lines made
// since that reading (`sent`, so the count is live between the half-hourly readings), and what was used today before
// the plan's month reset (`before`). Main thread.
static NSString *const kTodayKey = @"spotifyglass.mixdj.elevenToday";        // {day, start, last, sent, before}
static NSString *const kHistoryKey = @"spotifyglass.mixdj.elevenHistory";    // [{day, used}], oldest first
static NSString *const kSinceKey = @"spotifyglass.mixdj.elevenSince";        // the day counting began (an NSDate)
static NSString *const kWarnedKey = @"spotifyglass.mixdj.elevenWarnedReset"; // the reset an early run-out was told for
static const NSUInteger kHistoryKept = 14;

// A local day as "2026-12-09". Any thread.
static NSString *dayOf(NSDate *date) {
    NSDateComponents *parts = [NSCalendar.currentCalendar components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay fromDate:date];
    return [NSString stringWithFormat:@"%04ld-%02ld-%02ld", (long)parts.year, (long)parts.month, (long)parts.day];
}

static long long numberIn(NSDictionary *record, NSString *field) {
    id value = record[field];
    return [value isKindOfClass:NSNumber.class] ? [value longLongValue] : 0;
}

static long long usedIn(NSDictionary *record) {
    long long used = numberIn(record, @"sent") + numberIn(record, @"before");
    if ([record[@"start"] isKindOfClass:NSNumber.class]) used += MAX(numberIn(record, @"last") - numberIn(record, @"start"), 0);
    return used;
}

static void addHistory(NSString *day, long long used) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableArray<NSDictionary *> *history = [NSMutableArray array];
    for (id entry in [defaults arrayForKey:kHistoryKey] ?: @[]) {
        if ([entry isKindOfClass:NSDictionary.class] && ![entry[@"day"] isEqual:day]) [history addObject:entry];
    }
    [history addObject:@{@"day": day, @"used": @(used)}];
    while (history.count > kHistoryKept) [history removeObjectAtIndex:0];
    [defaults setObject:history forKey:kHistoryKey];
}

static NSMutableDictionary *sg_today;

static void saveToday(void) {
    [NSUserDefaults.standardUserDefaults setObject:sg_today forKey:kTodayKey];
}

// Today's record, a new one at local midnight: the day before goes in the history, and today starts where its count
// ended (its last reading and what was made after it).
static NSMutableDictionary *today(void) {
    if (!sg_today) {
        NSDictionary *stored = [NSUserDefaults.standardUserDefaults dictionaryForKey:kTodayKey];
        sg_today = stored ? [stored mutableCopy] : [NSMutableDictionary dictionary];
    }
    NSString *now = dayOf(NSDate.date);
    if (![sg_today[@"day"] isEqual:now]) {
        NSMutableDictionary *fresh = [@{@"day": now, @"sent": @0, @"before": @0} mutableCopy];
        if ([sg_today[@"day"] isKindOfClass:NSString.class]) {
            addHistory(sg_today[@"day"], usedIn(sg_today));
            if ([sg_today[@"start"] isKindOfClass:NSNumber.class]) {
                // Today starts where yesterday's count ended, the lines made after its last reading guessed in; `last`
                // stays the account's own reading, so the first of today, often under the guess, is not taken for the
                // plan's new month (which held every line back all day).
                long long last = numberIn(sg_today, @"last");
                fresh[@"start"] = @(last + numberIn(sg_today, @"sent"));
                fresh[@"last"] = @(last);
            }
        }
        sg_today = fresh;
        saveToday();
    }
    return sg_today;
}

// A line made: its credits count until the next reading has them.
static void noteSent(long long credits) {
    NSMutableDictionary *record = today();
    record[@"sent"] = @(numberIn(record, @"sent") + credits);
    saveToday();
}

// What a line cost: the answer's own count when it gives one, else its characters, at half for the Flash and Turbo
// models, which ElevenLabs bills at half a credit a character.
static long long creditsFor(NSHTTPURLResponse *http, NSString *model, NSUInteger characters) {
    for (NSString *header in @[@"character-cost", @"x-character-count"]) {
        NSString *value = [http valueForHTTPHeaderField:header];
        if (value.length && value.longLongValue > 0) return value.longLongValue;
    }
    BOOL half = [model containsString:@"flash"] || [model containsString:@"turbo"];
    return half ? (long long)((characters + 1) / 2) : (long long)characters;
}

// A reading of the account's count: it takes in what was sent before it. A count lower than the last is the plan's new
// month: what today used before it is kept apart.
static void noteReading(long long count) {
    NSMutableDictionary *record = today();
    long long sent = numberIn(record, @"sent");
    if (![record[@"start"] isKindOfClass:NSNumber.class]) {
        // The first reading of a day with nothing before it: the lines sent today are in this count already.
        record[@"start"] = @(MAX(count - sent, 0));
        record[@"last"] = record[@"start"];
    }
    long long start = numberIn(record, @"start"), last = numberIn(record, @"last");
    if (count < last) {
        record[@"before"] = @(numberIn(record, @"before") + MAX(last - start, 0) + sent);
        record[@"start"] = @0;
    }
    record[@"last"] = @(count);
    record[@"sent"] = @0;
    saveToday();
    if (![[NSUserDefaults.standardUserDefaults objectForKey:kSinceKey] isKindOfClass:NSDate.class]) {
        [NSUserDefaults.standardUserDefaults setObject:[NSCalendar.currentCalendar startOfDayForDate:NSDate.date] forKey:kSinceKey];
    }
}

NSInteger SGMixDJElevenUsedToday(void) {
    return (NSInteger)usedIn(today());
}

// The credits left now: the last reading's, less what was made since.
static long long leftNow(void) {
    return sg_left < 0 ? -1 : MAX((long long)sg_left - numberIn(today(), @"sent"), 0);
}

// Credits used a day lately: the last seven days' use (a day with none counts as none) and today's so far, over the
// days that covers, today as the part of it gone by. -1 with under half a day to go on.
static double dailyAverage(void) {
    NSCalendar *calendar = NSCalendar.currentCalendar;
    NSDate *now = NSDate.date, *midnight = [calendar startOfDayForDate:now];
    id since = [NSUserDefaults.standardUserDefaults objectForKey:kSinceKey];
    NSInteger past = [since isKindOfClass:NSDate.class]
        ? [calendar components:NSCalendarUnitDay fromDate:[calendar startOfDayForDate:since] toDate:midnight options:0].day : 0;
    past = MIN(MAX(past, 0), 7);
    NSMutableDictionary<NSString *, NSNumber *> *byDay = [NSMutableDictionary dictionary];
    for (id entry in [NSUserDefaults.standardUserDefaults arrayForKey:kHistoryKey] ?: @[]) {
        if ([entry isKindOfClass:NSDictionary.class] && [entry[@"day"] isKindOfClass:NSString.class] && [entry[@"used"] isKindOfClass:NSNumber.class])
            byDay[entry[@"day"]] = entry[@"used"];
    }
    double total = SGMixDJElevenUsedToday();
    for (NSInteger back = 1; back <= past; back++) {
        NSDate *day = [calendar dateByAddingUnit:NSCalendarUnitDay value:-back toDate:midnight options:0];
        total += byDay[dayOf(day)].doubleValue;
    }
    double partOfToday = [now timeIntervalSinceDate:midnight] / 86400.0;
    if (!past && partOfToday < 0.5) return -1;
    return total / (past + MAX(partOfToday, 0.25));
}

NSString *SGMixDJElevenForecast(void) {
    long long left = leftNow();
    double average = dailyAverage();
    if (left < 0 || sg_resetAt <= 0 || average <= 0) return nil;
    NSCalendar *calendar = NSCalendar.currentCalendar;
    NSDate *reset = [NSDate dateWithTimeIntervalSince1970:sg_resetAt];
    NSDate *runOut = [NSDate dateWithTimeIntervalSinceNow:left / average * 86400.0];
    NSInteger early = [calendar components:NSCalendarUnitDay fromDate:[calendar startOfDayForDate:runOut]
                                    toDate:[calendar startOfDayForDate:reset] options:0].day;
    if (early < 1) return nil;
    NSDateFormatter *format = [NSDateFormatter new];
    [format setLocalizedDateFormatFromTemplate:@"dMMM"];
    return [NSString stringWithFormat:@"At this pace you'll run out on %@, %ld day%@ early", [format stringFromDate:runOut], (long)early,
            early == 1 ? @"" : @"s"];
}

#pragma mark - the daily limit

NSArray<NSString *> *SGMixDJElevenDailyLimitChoices(void) {
    return @[@"Even share", @"150 a day", @"250 a day", @"500 a day", @"1,000 a day", @"No limit"];
}

NSInteger SGMixDJElevenDailyLimit(void) {
    static const NSInteger fixed[] = {0, 150, 250, 500, 1000};
    NSInteger choice = SGInt(SGKeyMixDJElevenDailyLimit, 0);
    if (choice >= 1 && choice <= 4) return fixed[choice];
    if (choice != 0) return -1;
    // An even share: what was left as the day began, over the days from then until the reset. Fixed for the day, so
    // what is used today does not shrink it. A reading half an hour old is asked again in the background.
    if (SGMixDJElevenDailyBudget() < 0) return -1;
    NSDate *midnight = [NSCalendar.currentCalendar startOfDayForDate:NSDate.date];
    double days = sg_resetAt > 0 ? (sg_resetAt - midnight.timeIntervalSince1970) / 86400.0 : 30;
    long long atMidnight = leftNow() + SGMixDJElevenUsedToday();
    // Nothing left at all is the month's credits spent, which ElevenLabs itself says.
    if (atMidnight <= 0) return -1;
    return (NSInteger)(atMidnight / MAX(days, 1));
}

// Why the daily limit holds a new line back, or nil. Main.
static NSString *dailyHeld(void) {
    NSInteger limit = SGMixDJElevenDailyLimit();
    long long used = SGMixDJElevenUsedToday();
    NSString *day = today()[@"day"];
    BOOL reached = limit >= 0 && used >= limit, first = NO;
    @synchronized (problemLock()) {
        if (reached) {
            first = ![sg_limitDay isEqualToString:day];
            sg_limitDay = day;
        } else if ([sg_limitDay isEqualToString:day]) {
            // The limit was raised since.
            sg_limitDay = nil;
        }
    }
    if (!reached) return nil;
    if (first) {
        SGMixDJNote([NSString stringWithFormat:@"ElevenLabs: today's limit of %ld credits reached (%lld used); new lines use the iPhone's voice "
                     @"until midnight, saved clips still play", (long)limit, used]);
    }
    return [NSString stringWithFormat:@"today's limit of %ld credits is reached; new lines wait for midnight", (long)limit];
}

BOOL SGMixDJElevenDailyLimitReached(void) {
    if (!SGMixDJElevenHasKey()) return NO;
    return dailyHeld() != nil;
}

#pragma mark - the reading

// Once a reset period, the first time the forecast says the credits run out before it: a note under the Dynamic
// Island, only while the app is in front (else it waits for the next reading).
static void warnOnce(void) {
    NSString *forecast = SGMixDJElevenForecast();
    if (!forecast || sg_resetAt <= 0) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if ([defaults doubleForKey:kWarnedKey] == sg_resetAt) return;
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    UIWindow *window = SGTopController().view.window;
    if (!window) return;
    [defaults setDouble:sg_resetAt forKey:kWarnedKey];
    SGMixDJNote([NSString stringWithFormat:@"ElevenLabs: %@", forecast]);
    [SGAlbumQueueNotice showIn:window title:@"DJ voice credits" detail:[forecast stringByAppendingString:@"."] symbol:@"gauge.with.dots.needle.33percent"];
}

NSString *SGMixDJElevenCredits(void) {
    return sg_credits;
}

NSString *SGMixDJElevenToday(void) {
    if (!SGMixDJElevenHasKey()) return nil;
    NSNumberFormatter *format = [NSNumberFormatter new];
    format.numberStyle = NSNumberFormatterDecimalStyle;
    NSInteger used = SGMixDJElevenUsedToday(), limit = SGMixDJElevenDailyLimit();
    NSString *usedText = [format stringFromNumber:@(used)];
    if (limit >= 0) return [NSString stringWithFormat:@"%@ of %@ today", usedText, [format stringFromNumber:@(limit)]];
    return [NSString stringWithFormat:@"%@ today", usedText];
}

void SGMixDJElevenLoadCredits(void (^done)(void)) {
    sg_creditsLoading = YES;
    request(@"GET", @"/v1/user/subscription", nil, @"application/json", 15, ^(NSData *data, NSInteger status, NSError *error, NSHTTPURLResponse *http) {
        sg_creditsLoading = NO;
        // A failed reading waits its half hour too, rather than being asked again with every line.
        sg_creditsAt = NSDate.date;
        id json = status == 200 && data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        id used = [json isKindOfClass:NSDictionary.class] ? json[@"character_count"] : nil;
        id limit = [json isKindOfClass:NSDictionary.class] ? json[@"character_limit"] : nil;
        id reset = [json isKindOfClass:NSDictionary.class] ? json[@"next_character_count_reset_unix"] : nil;
        if ([used isKindOfClass:NSNumber.class] && [limit isKindOfClass:NSNumber.class]) {
            NSNumberFormatter *format = [NSNumberFormatter new];
            format.numberStyle = NSNumberFormatterDecimalStyle;
            noteReading([used longLongValue]);
            sg_left = MAX([limit longLongValue] - [used longLongValue], 0);
            sg_limit = [limit integerValue];
            sg_resetAt = [reset isKindOfClass:NSNumber.class] ? [reset doubleValue] : 0;
            NSInteger daily = (NSInteger)(sg_left / daysLeft());
            // The daily figure is the even share of what is left until the reset.
            sg_credits = [NSString stringWithFormat:@"%@ of %@ used this month, about %@ a day left.", [format stringFromNumber:used],
                          [format stringFromNumber:limit], [format stringFromNumber:@(daily)]];
            warnOnce();
        } else {
            sg_credits = status == 401 ? @"This key can't read your usage. Add one with User read access in Voice." : nil;
            SGMixDJNote([NSString stringWithFormat:@"ElevenLabs credits: %@", errorText(data, status, error)]);
        }
        if (done) done();
    });
}
