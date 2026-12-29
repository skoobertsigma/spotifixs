#import <UIKit/UIKit.h>

// One account's ordered groups, including the titles to show while songs are out of the queue.
#define SGKeyLinkedSongs @"spotifyglass.linkedSongs"

UIViewController *SGLinkedSongsPage(void);
// Main queue. A permutation of the input, including repeated songs. Empty slots are boundaries.
NSArray<NSString *> *SGLinkedSongsOrder(NSArray<NSString *> *uris);
