#import <Foundation/Foundation.h>

// Provider calls and replies run on the same serial worker. A definitive
// empty result is a miss. Throttling and transport errors are retryable.
typedef void (^SGMarkIdentityReply)(NSDictionary *fields, BOOL definitive);
typedef void (^SGMarkReply)(NSArray<NSDictionary *> *candidates, BOOL definitive);
typedef void (^SGMarkHTTPReply)(NSData *data, NSInteger status);
void SGMarkGET(NSURL *url, NSDictionary *headers, SGMarkHTTPReply done);
dispatch_queue_t SGMarkQueue(void);
NSUInteger SGMarkGeneration(void);
NSDictionary *SGMarkAsset(NSURL *url, NSString *sourceURL, CGFloat score);

void SGMarkBrainz(NSString *spotifyID, NSString *name, SGMarkIdentityReply done);
void SGMarkWikidata(NSDictionary *identity, SGMarkIdentityReply done);
void SGMarkFanart(NSDictionary *identity, SGMarkReply done);
void SGMarkApple(NSDictionary *identity, SGMarkReply done);
void SGMarkAudioDB(NSDictionary *identity, SGMarkReply done);
void SGMarkSignedPhotos(NSDictionary *identity, SGMarkReply done);
void SGMarkCommons(NSDictionary *identity, BOOL signature, SGMarkReply done);
BOOL SGMarkSaveAudioKey(NSString *key);
BOOL SGMarkHasAudioKey(void);
BOOL SGMarkSaveAppleToken(NSString *token);
BOOL SGMarkHasAppleToken(void);
