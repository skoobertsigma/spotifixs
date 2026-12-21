#import "SGFanart.h"
#import "Core/SGKeychain.h"
#import "Core/SGLocalize.h"

NSString *SGFanartProjectKey(void) {
    static NSString *project;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURL *url = [SGResourceBundle() URLForResource:@"FanartProject" withExtension:@"txt"];
        if (!url) return;
        NSString *value = [NSString stringWithContentsOfURL:url encoding:NSASCIIStringEncoding error:nil];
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

NSString *SGFanartKey(void) {
    NSMutableDictionary *query = [identity() mutableCopy];
    query[(__bridge id)kSecReturnData] = @YES;
    query[(__bridge id)kSecAttrSynchronizable] = @NO;
    CFTypeRef result = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)query, &result) != errSecSuccess) return nil;
    NSData *data = CFBridgingRelease(result);
    NSString *key = [[NSString alloc] initWithData:data encoding:NSASCIIStringEncoding];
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
