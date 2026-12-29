#pragma once
#import <Foundation/Foundation.h>

// Inaccessible and malformed files return nil and are never replaced. Callers
// serialize access. An edit must still match the complete record it replaces.
NSArray *SGJournalRead(NSURL *file);
NSArray *SGJournalChange(NSURL *file, NSDictionary *before, NSDictionary *after);
