#pragma once
#import <UIKit/UIKit.h>
#import "MixFit.h"

UIViewController *SGMixOrderPage(void);

// Main queue. Both AutoMix and Echo cache this metadata. No network requests here.
SGMixFitSound SGMixFitForURI(NSString *uri);
