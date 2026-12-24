#import "SGShaderPort.h"
#import <simd/simd.h>

// The host owns the real mini player glass. Borrow the tab renderer's
// clock and spectrum so the two surfaces never need separate readers.
typedef struct {
    simd_float4 hits;
    float bass, beat, glow;
} SGPortBarLight;

@protocol SGPortBarLighting <NSObject>
- (void)sg_displayBarLight:(SGPortBarLight)light feed:(SGShaderPortFeed *)feed;
- (void)sg_clearBarLight;
@end
