// One result per queue occurrence, including repeated URIs. Tracks are immutable
// dictionaries with a nonempty "uri" and optional "artist" and "title" strings.
// Adjacent rows with the same optional NSNumber "section" are shuffled as
// one group. Results are concatenated in section order, with unchanged lengths.
#import <Foundation/Foundation.h>

// Main thread. Quick order from the last 1,024 published log entries only.
NSArray<NSString *> *SGTrueShuffleOrder(NSArray<NSDictionary *> *tracks);

// Main thread in and out. Uses the complete log (imports may be out of order)
// off main. Recheck the source queue before applying. An empty result for a
// nonempty queue means invalid input or a replaced/erased history snapshot.
void SGTrueShuffleOrderAsync(NSArray<NSDictionary *> *tracks, void (^completion)(NSArray<NSString *> *order));
