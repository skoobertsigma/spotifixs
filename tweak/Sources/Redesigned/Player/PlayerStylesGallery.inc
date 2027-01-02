#import "Settings/SGVisualGallery.h"

static void placeStyle(SGRStyleSurface *face, CGSize size, UIEdgeInsets margins);

static NSArray<NSString *> *SGRPlayerStyleNames(void) {
    NSMutableArray *names = [NSMutableArray arrayWithCapacity:SGRStyleCount()];
    for (NSInteger i = 0; i < SGRStyleCount(); i++) [names addObject:SGRStyleName(i)];
    return names;
}

@interface SGRStyleGallery : SGVisualGallery<SGRStyleSurface *>
@end

@implementation SGRStyleGallery
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame title:SGL(@"player.styles.title", @"Styles") names:SGRPlayerStyleNames()];
    if (self) self.accessibilityIdentifier = @"spotifix.player.styles";
    return self;
}

- (void)layoutPreview:(SGRStyleSurface *)preview size:(CGSize)size margins:(UIEdgeInsets)margins {
    placeStyle(preview, size, margins);
}
@end
