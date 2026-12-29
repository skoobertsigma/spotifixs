#pragma once
#import <Foundation/Foundation.h>
@class SGAccountScope;

// Record a blind-listening rating only if the same song and account are active.
void SGJournalRate(SGAccountScope *account, NSString *uri, NSUInteger stars, void (^done)(BOOL ok));
