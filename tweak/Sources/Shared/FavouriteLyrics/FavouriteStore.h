#import <Foundation/Foundation.h>

// The correction key distinguishes repeated verses, even in untimed lyrics.
NSDictionary *SGFindFavouriteLyric(NSArray *rows, NSString *uri, NSString *key);
NSArray *SGFilterFavouriteLyrics(NSArray *rows, NSString *query);
// Call on the serial favourites queue. nil means the file must be left alone.
NSArray *SGReadFavouriteLyrics(NSURL *file);
NSArray *SGChangeFavouriteLyric(NSURL *file, NSDictionary *record, BOOL remove);
