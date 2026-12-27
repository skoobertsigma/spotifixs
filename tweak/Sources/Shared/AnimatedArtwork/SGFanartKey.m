#import "SGFanart.h"
#import "SGMarkProvider.h"
#import "Core/SGKeychain.h"
#import "Core/SGLocalize.h"

NSString *SGFanartProjectKey(void) {
    static NSString *project;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *value = NSProcessInfo.processInfo.environment[@"SG_FANART_PROJECT_KEY"];
        if (!value.length) {
            NSURL *url = [SGResourceBundle() URLForResource:@"FanartProject" withExtension:@"txt"];
            if (!url) return;
            value = [NSString stringWithContentsOfURL:url encoding:NSASCIIStringEncoding error:nil];
        }
        value = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (value.length == 32 && ![value rangeOfString:@"[^0-9a-fA-F]" options:NSRegularExpressionSearch].length)
            project = value;
    });
    return project;
}

static NSDictionary *identity(void) {
    return @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
             (__bridge id)kSecAttrService: @"Spotifix.FanartTV", (__bridge id)kSecAttrAccount: @"client-key"};
}

BOOL SGFanartValidKey(NSString *key) {
    return key.length >= 16 && key.length <= 256 &&
        ![key rangeOfString:@"[^A-Za-z0-9._-]" options:NSRegularExpressionSearch].length;
}

static NSString *readKey(NSDictionary *account) {
    NSMutableDictionary *query = [account mutableCopy];
    query[(__bridge id)kSecReturnData] = @YES;
    query[(__bridge id)kSecAttrSynchronizable] = @NO;
    CFTypeRef result = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)query, &result) != errSecSuccess) return nil;
    NSData *data = CFBridgingRelease(result);
    return [[NSString alloc] initWithData:data encoding:NSASCIIStringEncoding];
}

NSString *SGFanartKey(void) {
    NSString *key = readKey(identity());
    return SGFanartValidKey(key) ? key : nil;
}

// Settings polls visible rows. Keep only the presence flag between ticks.
static NSNumber *configured;
BOOL SGFanartHasPersonalKey(void) {
    if (!configured) configured = @(SGFanartKey() != nil);
    return configured.boolValue;
}

BOOL SGFanartSaveKey(NSString *key) {
    if (key && !SGFanartValidKey(key)) return NO;
    if (SGStoreDeviceKey(identity(), key) != errSecSuccess) return NO;
    configured = @(key != nil);
    [NSNotificationCenter.defaultCenter postNotificationName:SGFanartKeyDidChange object:nil];
    return YES;
}

static NSDictionary *audioAccount(void) {
    return @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
             (__bridge id)kSecAttrService: @"Spotifix.TheAudioDB", (__bridge id)kSecAttrAccount: @"v2-key"};
}

static BOOL validAudioKey(NSString *key) {
    return key.length > 0 && key.length <= 256 && ![key isEqual:@"123"] &&
        ![key rangeOfString:@"[^A-Za-z0-9._-]" options:NSRegularExpressionSearch].length;
}

NSString *SGMarkAudioKey(void) {
    NSString *key = readKey(audioAccount()) ?: NSProcessInfo.processInfo.environment[@"SPOTIFIX_AUDIODB_KEY"];
    return validAudioKey(key) ? key : nil;
}

static NSNumber *audioConfigured;
BOOL SGMarkHasAudioKey(void) {
    if (!audioConfigured) audioConfigured = @(SGMarkAudioKey() != nil);
    return audioConfigured.boolValue;
}

BOOL SGMarkSaveAudioKey(NSString *key) {
    if (key && !validAudioKey(key)) return NO;
    if (SGStoreDeviceKey(audioAccount(), key) != errSecSuccess) return NO;
    audioConfigured = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:SGFanartKeyDidChange object:nil];
    return YES;
}
