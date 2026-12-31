#import "Core/SGMotion.h"
#import "Shared/Haptics/FeedbackPolicy.h"

typedef struct {
    NSTimeInterval duration;
    CGFloat damping;
} SGRMotionTiming;

static inline SGRMotionTiming SGRTimingFor(SGRMotionMode mode, NSTimeInterval seconds, CGFloat damping) {
    if (mode == SGRMotionReduced && damping > 0) return (SGRMotionTiming){0, 1};
    if (mode == SGRMotionSnappy) return (SGRMotionTiming){seconds * 0.75, damping > 0 ? 1 : 0};
    return (SGRMotionTiming){seconds, damping};
}

SGRMotionMode SGRCurrentMotion(void);
void SGRPlayHaptic(SGRHapticTier tier);
void SGRPrepareHaptic(SGRHapticTier tier);
