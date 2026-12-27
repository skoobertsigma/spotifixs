#import "Shared/AnimatedArtwork/SGMarks.h"
#import "Shared/AnimatedArtwork/SGFanart.h"
#import "Core/SGLocalize.h"
#import "Core/SGDataRoot.h"
#import "Core/SGPrefs.h"

static NSURL *base;
static NSString *const artist = @"spotify:artist:0000000000000000000001";
static int mappings, calls, fetches;
static BOOL offline, promoted;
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
BOOL SGEnabled(NSString *key) { return YES; }
NSInteger SGInt(NSString *key, NSInteger fallback) { return fallback; }

dispatch_queue_t SGMarkQueue(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("fixture", DISPATCH_QUEUE_SERIAL); });
    return q;
}
void SGMarkBrainz(NSString *sid, NSString *name, SGMarkIdentityReply done) {
    mappings++;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10*NSEC_PER_MSEC),SGMarkQueue(), ^{
        done(offline ? @{} : @{@"mbid":@"match"}, !offline);
    });
}
void SGMarkWikidata(NSDictionary *identity, SGMarkIdentityReply done) { done(@{},!offline); }
void SGMarkApple(NSDictionary *identity, SGMarkReply done) { check(NO,"Apple queried without token"); }
void SGMarkFanart(NSDictionary *identity, SGMarkReply done) {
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
            check(!SGMarkChoice(artist,@"new-revision"),"old pin displaced custom");
            check(!SGMarkChoice(@"spotify:artist:0000000000000000000002",nil),"namesake");
            check(!SGMarkPin(@"spotify:artist:../../",nil,first),"invalid ID");
        });
        SGMarkRefresh(nil,YES);
        dispatch_sync(SGMarkQueue(), ^{
            check(SGMarkChoice(artist,nil)[@"image"] != nil,"cache clear removed manual selection");
            check(SGMarkPin(artist,nil,@{@"provider":@"name"}),"text override");
            check([SGMarkChoice(artist,nil)[@"provider"] isEqual:@"name"],"text override missing");
            check(SGMarkPin(artist,nil,nil) && !SGMarkChoice(artist,nil)[@"provider"],"reset");
            check(SGMarkPin(artist,@"studio",@{@"automatic":@YES}) &&
                [SGMarkChoice(artist,@"studio")[@"automatic"] boolValue], "automatic over existing studio revision");
            check(!SGMarkChoice(artist,@"replacement"), "automatic suppressed a new custom upload");
            check(SGMarkPin(artist,@"studio",nil) && !SGMarkChoice(artist,@"studio")[@"automatic"], "restore studio logo");
        });
        puts("Artist artwork cache and overrides passed");
    }
    return 0;
}
