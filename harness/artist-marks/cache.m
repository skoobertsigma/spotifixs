#import "Shared/AnimatedArtwork/SGMarks.h"
#import "Shared/AnimatedArtwork/SGFanart.h"
#import "Core/SGLocalize.h"
#import "Core/SGDataRoot.h"
#import "Core/SGPrefs.h"

static NSURL *base;
static NSString *const artist = @"spotify:artist:0000000000000000000001";
static int mappings, calls, fetches;
static BOOL offline, promoted, holdIdentity, disabled;
static SGMarkIdentityReply held;
static int fanartRequests, nativeRequests;
static BOOL connected;
@interface SGArtistMusicKit : NSObject
@end
@implementation SGArtistMusicKit
+ (BOOL)authorized { return connected; }
@end
static NSData *png;
static void check(BOOL ok, const char *message) {
    if (!ok) { fprintf(stderr, "Artist cache failed: %s\n", message); exit(1); }
}
NSURL *SGDataRoot(NSSearchPathDirectory d) { return [base URLByAppendingPathComponent:@(d).stringValue]; }
NSString *SGL(NSString *key, NSString *value) { return value; }
NSBundle *SGResourceBundle(void) { return nil; }
NSString *SGFanartProjectKey(void) { return @"project"; }
NSString *SGFanartKey(void) { return nil; }
BOOL SGMarkHasAppleToken(void) { return NO; }
BOOL SGEnabled(NSString *key) { return ![key isEqual:SGKeyFanartLogos] || !disabled; }
NSInteger SGInt(NSString *key, NSInteger fallback) { return fallback; }

dispatch_queue_t SGMarkQueue(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("fixture", DISPATCH_QUEUE_SERIAL); });
    return q;
}
void SGMarkBrainz(NSString *sid, NSString *name, SGMarkIdentityReply done) {
    mappings++;
    if (holdIdentity) { held = [done copy]; return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10*NSEC_PER_MSEC),SGMarkQueue(), ^{
        done(offline ? @{} : @{@"mbid":@"match"}, !offline);
    });
}
void SGMarkWikidata(NSDictionary *identity, SGMarkIdentityReply done) { done(@{},!offline); }
void SGMarkApple(NSDictionary *identity, SGMarkReply done) {
    check(connected,"Apple queried without a connection");
    nativeRequests++;
    done(@[@{@"url":@"https://example.test/apple.png"}], YES);
}
void SGMarkFanart(NSDictionary *identity, SGMarkReply done) {
    check(!disabled,"Fanart contacted after opt-out");
    fanartRequests++;
    calls++;
    done(promoted ? @[@{@"url":@"https://example.test/hd.png"}] : @[], !offline);
}
void SGMarkAudioDB(NSDictionary *identity, SGMarkReply done) {
    check([identity[@"mbid"] isEqual:@"match"],"mapping lost offline");
    calls++;
    done(offline ? @[] : @[@{@"url":@"https://example.test/logo.png"}], !offline);
}
void SGMarkSignedPhotos(NSDictionary *identity, SGMarkReply done) {
    done(@[@{@"photoURL":@"https://example.test/private-photo.jpg"}],YES);
}
void SGMarkCommons(NSDictionary *identity, BOOL signature, SGMarkReply done) { done(@[], !offline); }
void SGMarkGET(NSURL *url, NSDictionary *headers, SGMarkHTTPReply done) { fetches++; done(png,200); }
static void waitFor(BOOL (^ready)(void)) {
    NSDate *timeout = [NSDate dateWithTimeIntervalSinceNow:5];
    while (!ready() && timeout.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    check(ready(),"timeout");
}
int main(int argc, char **argv) {
    @autoreleasepool {
        base = [NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[1]]];
        [NSUserDefaults.standardUserDefaults removeObjectForKey:SGMarkPriority];
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(NULL,200,100,8,800,rgb,kCGImageAlphaPremultipliedLast);
        CGContextSetRGBFillColor(ctx,1,1,1,1);
        CGContextFillEllipseInRect(ctx,CGRectMake(20,10,160,80));
        CGImageRef img = CGBitmapContextCreateImage(ctx);
        png = UIImagePNGRepresentation([UIImage imageWithCGImage:img]);
        CGImageRelease(img);
        CGContextFillRect(ctx,CGRectMake(0,0,200,100));
        img = CGBitmapContextCreateImage(ctx);
        check(!SGMarkDecode(UIImagePNGRepresentation([UIImage imageWithCGImage:img]),NO,NULL),"accepted a solid image");
        CGImageRelease(img); CGContextRelease(ctx); CGColorSpaceRelease(rgb);
        check(SGMarkDecode(png,NO,NULL).size.width == 160,"trim");
        __block int received = 0;
        __block NSDictionary *first;
        SGMarkReply callback = ^(NSArray *rows, BOOL definitive) {
            first = rows.firstObject; received++;
        };
        SGMarkLookup(artist,@"Test",NO,NO,callback);
        SGMarkLookup(artist,@"Test",NO,NO,callback);
        waitFor(^BOOL{ return received == 2; });
        check(mappings==1 && calls==2 && fetches==1 && [first[@"provider"] isEqual:@"audio"],"coalescing and priority");
        SGMarkLookup(artist,@"Test",NO,NO,callback);
        waitFor(^BOOL{ return received == 3; });
        check(calls==2 && fetches==1,"positive and negative caching");
        offline=YES;
        SGMarkLookup(artist,@"Test",YES,YES,callback);
        waitFor(^BOOL{ return received == 4; });
        check([first[@"provider"] isEqual:@"audio"],"offline fallback");
        offline=NO; promoted=YES;
        SGMarkLookup(artist,@"Test",YES,YES,callback);
        waitFor(^BOOL{ return received == 5; });
        check([first[@"provider"] isEqual:@"fanart"],"higher priority refresh");
        check(fetches == 3,"a photograph was requested as artwork");
        dispatch_sync(SGMarkQueue(), ^{
            check(SGMarkPin(artist,nil,first),"pin");
            NSURL *local = [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:SGMarkLibraryName];
            NSNumber *excluded = nil;
            check([local getResourceValue:&excluded forKey:NSURLIsExcludedFromBackupKey error:nil] && excluded.boolValue,
                "gallery not excluded from device backup");
            check(SGMarkUpdateLocal(artist,@{@"id":@"test",@"provider":@"community",@"image":first[@"image"]},NO),"store submission");
            check(!SGMarkChoice(artist,@"new-revision"),"old pin displaced custom");
            check(!SGMarkChoice(@"spotify:artist:0000000000000000000002",nil),"namesake");
            check(!SGMarkPin(@"spotify:artist:../../",nil,first),"invalid ID");
        });
        NSString *cold = @"spotify:artist:0000000000000000000003";
        __block int cancelled = 0;
        SGMarkReply stale = ^(NSArray *rows, BOOL definitive) {
            check(!rows.count && !definitive, "old subscribers received disabled provider");
            cancelled++;
        };
        int fanartBefore = fanartRequests;
        holdIdentity = YES;
        SGMarkLookup(cold,@"Test",NO,NO,stale);
        SGMarkLookup(cold,@"Test",NO,NO,stale);
        dispatch_sync(SGMarkQueue(), ^{ check(held!=nil,"identity not held"); });
        disabled=YES; holdIdentity=NO;
        SGMarkSourcesChanged();
        SGMarkLookup(cold,@"Test",NO,NO,callback);
        dispatch_async(SGMarkQueue(), ^{
            held(@{@"mbid":@"match"},YES);
            held=nil;
        });
        waitFor(^BOOL{ return received==6 && cancelled==2; });
        check(fanartRequests==fanartBefore && [first[@"provider"] isEqual:@"audio"], "new subscriber reused stale job");
        int before = calls;
        dispatch_sync(SGMarkQueue(), ^{
            check([SGMarkChoice(artist,nil)[@"provider"] isEqual:@"fanart"],"opt-out removed override");
        });
        disabled=NO;
        [NSUserDefaults.standardUserDefaults setObject:@[@"audio",@"fanart"] forKey:SGMarkPriority];
        SGMarkSourcesChanged();
        SGMarkLookup(artist,@"Test",NO,NO,callback);
        waitFor(^BOOL{ return received==7; });
        check(calls==before && [first[@"provider"] isEqual:@"audio"], "reorder lost warm cache");
        [NSUserDefaults.standardUserDefaults removeObjectForKey:SGMarkPriority];
        SGMarkSourcesChanged();
        SGMarkLookup(artist,@"Test",NO,NO,callback);
        waitFor(^BOOL{ return received==8; });
        check(calls==before && [first[@"provider"] isEqual:@"fanart"],"restored source did not reuse cached mark");
        SGMarkRefresh(nil,YES);
        dispatch_sync(SGMarkQueue(), ^{
            check(SGMarkChoice(artist,nil)[@"image"] != nil,"cache clear removed manual selection");
            check(SGMarkLocal(artist).count==1,"cache clear removed submissions");
            check(SGMarkPin(artist,nil,@{@"provider":@"name"}),"text override");
            check([SGMarkChoice(artist,nil)[@"provider"] isEqual:@"name"],"text override missing");
            check(SGMarkPin(artist,nil,nil) && !SGMarkChoice(artist,nil)[@"provider"],"reset");
            check(SGMarkPin(artist,@"studio",@{@"automatic":@YES}) &&
                [SGMarkChoice(artist,@"studio")[@"automatic"] boolValue], "automatic over existing studio revision");
            check(!SGMarkChoice(artist,@"replacement"), "automatic suppressed a new custom upload");
            check(SGMarkPin(artist,@"studio",nil) && !SGMarkChoice(artist,@"studio")[@"automatic"], "restore studio logo");
            check(SGMarkLocal(artist).count==1,"reset removed local artwork");
        });
        connected=YES; promoted=NO;
        SGMarkSourcesChanged();
        SGMarkLookup(artist,@"Test",NO,NO,callback);
        waitFor(^BOOL{ return received==9; });
        check(nativeRequests==1 && [first[@"provider"] isEqual:@"apple"],"native MusicKit skipped");
        SGMarkLookup(artist,@"Test",NO,NO,callback);
        waitFor(^BOOL{ return received==10; });
        check(nativeRequests==1 && [first[@"provider"] isEqual:@"apple"],"native response not cached");
        connected=NO;
        SGMarkSourcesChanged();
        SGMarkLookup(artist,@"Test",NO,NO,callback);
        waitFor(^BOOL{ return received==11; });
        check(nativeRequests==1 && [first[@"provider"] isEqual:@"audio"],"permission revocation left Apple visible");
        puts("Artist artwork cache and overrides passed");
    }
    return 0;
}
