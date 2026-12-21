// AutoMix's own mark: two rings of equal size overlapping by a third, the lens where they overlap filled. Two songs,
// and the part where both play. A template image (it takes the tint of wherever it sits), for AutoMix's tile, its
// page header and its pill. Main thread.
#import <UIKit/UIKit.h>

// `height` in points: the rings' diameter. The image is as wide as the two rings together.
UIImage *SGAutoMixMark(CGFloat height);

// Two vinyl records in original color for the settings header. Small buttons use the template above.
UIImage *SGAutoMixRecords(BOOL on, CGFloat height);
