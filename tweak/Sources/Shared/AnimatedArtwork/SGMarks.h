#import <UIKit/UIKit.h>
#import "SGArtistLogos.h"
#import "SGMarkProvider.h"

#define SGMarkLogos @"spotifyglass.artistMarks.logos"
#define SGMarkSignatures @"spotifyglass.artistMarks.signatures"
#define SGMarkCommunity @"spotifyglass.artistMarks.community"
#define SGMarkBackground @"spotifyglass.artistMarks.background"
#define SGMarkAppleEnabled @"spotifyglass.redesign.artist.logo"
#define SGMarkColor @"spotifyglass.artistMarks.color"
#define SGMarkSize @"spotifyglass.artistMarks.size"
#define SGMarkPriority @"spotifyglass.artistMarks.priority"
#define SGMarkChanged @"app.retrine.artistMarks.changed"

NSArray<NSString *> *SGMarkOrder(void);
NSString *SGMarkLabel(NSString *provider);
void SGMarkRefresh(NSString *uri, BOOL clear);
// Invalidate in-flight work only. Preserve provider caches and manual choices.
void SGMarkSourcesChanged(void);
void SGMarkNotify(NSString *uri);

// Main queue replies. May first return a cached image, followed by refreshed
// results. Each display candidate contains image, provider and provenance.
void SGMarkLookup(NSString *uri, NSString *name, BOOL all, BOOL refresh, SGMarkReply done);
void SGMarkPresent(NSString *uri, NSString *name, NSDictionary *choice, void (^done)(NSDictionary *, BOOL));
SGArtistLogoAdjustments SGMarkStyle(NSDictionary *row);
UIImage *SGMarkDecode(NSData *data, BOOL photo, CGFloat *quality);
void SGMarkReadUpload(NSData *data, void (^done)(UIImage *));
UIImage *SGMarkExtract(UIImage *photo, CGRect area, CGPoint sample, CGFloat tolerance);

// On SGMarkQueue only. Personal choices survive eviction. A choice tied to
// an older studio revision can never displace a newly imported custom logo.
NSDictionary *SGMarkChoice(NSString *uri, NSString *revision);
BOOL SGMarkPin(NSString *uri, NSString *revision, NSDictionary *row);
NSArray *SGMarkLocal(NSString *uri);
BOOL SGMarkUpdateLocal(NSString *uri, NSDictionary *row, BOOL remove);
// Only review tools have access to these references. No portrait is a mark.
NSArray *SGMarkPhotoReferences(NSString *uri);
BOOL SGMarkSample(UIImage *photo, CGRect *area, CGPoint *point);
void SGMarkShowGallery(UIViewController *owner, SGArtistLogoEdit *edit, NSString *name);
@class SGModRow;
SGModRow *SGMarkSettingsRow(void);
