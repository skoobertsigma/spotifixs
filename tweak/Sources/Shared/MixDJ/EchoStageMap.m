#import "EchoStageMap.h"

BOOL SGEchoStageAllowsAnimation(void) {
    NSProcessInfo *process = NSProcessInfo.processInfo;
    return !UIAccessibilityIsReduceMotionEnabled() && !process.lowPowerModeEnabled &&
        process.thermalState < NSProcessInfoThermalStateSerious;
}

// The rings show the same stage radii that the editor and the stereo mix use.
// The light falling towards the listener follows the listener's seat.
static const CGFloat kUnit = 100, kHit = 22, kButton = 34;

static CGPoint polarPoint(CGPoint centre, CGFloat angle, CGFloat radius) {
    return CGPointMake(centre.x + radius * sin(angle), centre.y - radius * cos(angle));
}

static CGFloat separation(CGPoint a, CGPoint b) {
    return hypot(a.x - b.x, a.y - b.y);
}

static CGPoint shown(CALayer *layer) {
    return (layer.presentationLayer ?: layer).position;
}

static CAGradientLayer *pool(void) {
    CAGradientLayer *light = [CAGradientLayer layer];
    light.type = kCAGradientLayerRadial;
    light.bounds = CGRectMake(0, 0, kUnit, kUnit);
    light.startPoint = CGPointMake(.5, .5);
    light.endPoint = CGPointMake(1, 1);
    light.colors = @[(id)UIColor.whiteColor.CGColor,
                     (id)[UIColor colorWithRed:.68 green:.85 blue:1 alpha:.52].CGColor,
                     (id)[UIColor colorWithRed:.41 green:.63 blue:1 alpha:0].CGColor];
    light.locations = @[@0, @.38, @1];
    return light;
}

static CALayer *disc(CGFloat size, UIColor *color) {
    CALayer *layer = [CALayer layer];
    layer.bounds = CGRectMake(0, 0, size, size);
    layer.backgroundColor = color.CGColor;
    layer.cornerRadius = size / 2;
    return layer;
}

// Only changing the source mode needs fresh symbols. Preserve each layer's geometry and selection.
static void setInstrument(CALayer *button, NSInteger band) {
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold];
    UIImage *icon = [UIImage systemImageNamed:SGEchoBandSymbol(band) withConfiguration:config];
    icon = [icon imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal];
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:button.bounds.size];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [icon drawAtPoint:CGPointMake((kButton - icon.size.width) / 2, (kButton - icon.size.height) / 2)];
    }];
    button.contentsScale = image.scale;
    button.contents = (__bridge id)image.CGImage;
}

@interface SGEchoStageMap () <UIGestureRecognizerDelegate>
@end

@implementation SGEchoStageMap {
    SGEchoScene _scene, _initial;
    NSInteger _selection, _target;
    int _edge;
    CGPoint _start;
    CGFloat _radius;
    CAShapeLayer *_rings, *_guide, *_arcs[SGEchoBands];
    CALayer *_listener, *_markers[SGEchoBands], *_ties[SGEchoBands], *_handles[2];
    CAGradientLayer *_pools[SGEchoBands];
    float _levels[SGEchoBands];
    BOOL _hasScene;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.opaque = NO;
    self.clipsToBounds = YES;
    _selection = -1;
    _rings = [CAShapeLayer layer];
    _rings.bounds = CGRectMake(0, 0, 2 * kUnit, 2 * kUnit);
    UIBezierPath *circles = [UIBezierPath bezierPath];
    for (int i = 0; i <= 3; i++) {
        CGFloat r = (.4 + .2 * i) * kUnit;
        [circles appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(kUnit - r, kUnit - r, 2 * r, 2 * r)]];
    }
    _rings.path = circles.CGPath;
    _rings.fillColor = nil;
    _rings.strokeColor = [UIColor colorWithWhite:1 alpha:.15].CGColor;
    [self.layer addSublayer:_rings];

    UIBezierPath *arc = [UIBezierPath bezierPathWithArcCenter:CGPointMake(kUnit, kUnit) radius:kUnit
                                                 startAngle:-M_PI endAngle:0 clockwise:YES];
    _guide = [CAShapeLayer layer];
    _guide.bounds = _rings.bounds;
    _guide.path = arc.CGPath;
    _guide.strokeColor = [UIColor colorWithWhite:1 alpha:.52].CGColor;
    _guide.fillColor = nil;
    [self.layer addSublayer:_guide];
    for (int i = 0; i < SGEchoBands; i++) {
        _pools[i] = pool();
        [self.layer addSublayer:_pools[i]];
        _arcs[i] = [CAShapeLayer layer];
        _arcs[i].bounds = _rings.bounds;
        _arcs[i].path = arc.CGPath;
        _arcs[i].lineCap = kCALineCapRound;
        _arcs[i].strokeColor = [UIColor colorWithRed:.79 green:.90 blue:1 alpha:1].CGColor;
        _arcs[i].fillColor = nil;
        [self.layer addSublayer:_arcs[i]];
        _ties[i] = [CALayer layer];
        _ties[i].backgroundColor = [UIColor colorWithWhite:1 alpha:.50].CGColor;
        [self.layer addSublayer:_ties[i]];
        _markers[i] = disc(kButton, [UIColor colorWithRed:.15 green:.22 blue:.31 alpha:.93]);
        _markers[i].borderWidth = 1;
        [self.layer addSublayer:_markers[i]];
    }
    [self reloadSources];
    [self showLevels:NULL];
    for (int i = 0; i < 2; i++) {
        _handles[i] = disc(10, UIColor.whiteColor);
        _handles[i].borderColor = [UIColor colorWithRed:.24 green:.41 blue:.65 alpha:1].CGColor;
        _handles[i].borderWidth = 1.5;
        _handles[i].zPosition = 3;
        [self.layer addSublayer:_handles[i]];
    }
    _listener = disc(32, [UIColor colorWithRed:.26 green:.52 blue:.85 alpha:.9]);
    _listener.allowsGroupOpacity = NO;
    _listener.borderWidth = 1;
    _listener.borderColor = [UIColor colorWithWhite:1 alpha:.64].CGColor;
    CALayer *dot = disc(10, UIColor.whiteColor);
    dot.position = CGPointMake(16, 16);
    [_listener addSublayer:dot];
    CAShapeLayer *front = [CAShapeLayer layer];
    front.path = [UIBezierPath bezierPathWithArcCenter:dot.position radius:10 startAngle:-2.2 endAngle:-.94 clockwise:YES].CGPath;
    front.fillColor = nil;
    front.strokeColor = UIColor.whiteColor.CGColor;
    front.lineWidth = 1.5;
    front.lineCap = kCALineCapRound;
    [_listener addSublayer:front];
    [self.layer addSublayer:_listener];

    // Claim the touched control immediately, leaving the gaps free for scrolling.
    UILongPressGestureRecognizer *drag = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)];
    drag.minimumPressDuration = 0;
    drag.delegate = self;
    [self addGestureRecognizer:drag];
    return self;
}

- (void)reloadSources {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (int i = 0; i < SGEchoBands; i++) setInstrument(_markers[i], i);
    [CATransaction commit];
}

- (CGPoint)location:(SGEchoXY)xy {
    return CGPointMake(CGRectGetMidX(self.bounds) + _radius * xy.x, CGRectGetMidY(self.bounds) + _radius * xy.y);
}

// Keep coincident controls reachable. A short line marks the actual source,
// and dragging is relative to the initial touch so the sound never jumps.
- (BOOL)freeAt:(CGPoint)point before:(int)band {
    if (separation(point, _listener.position) < kButton) return NO;
    for (int i = 0; i < band; i++)
        if (separation(point, _markers[i].position) < kButton) return NO;
    return YES;
}

- (CGPoint)markerFor:(int)band at:(CGPoint)source {
    if ([self freeAt:source before:band]) return source;
    CGPoint best = source;
    CGFloat distance = CGFLOAT_MAX;
    CGRect area = CGRectInset(self.bounds, kButton / 2, kButton / 2);
    for (int j = -1; j < band; j++) {
        CGPoint other = j < 0 ? _listener.position : _markers[j].position;
        CGFloat angle = atan2(source.x - other.x, other.y - source.y);
        for (int n = 0; n < 16; n++) {
            CGPoint candidate = polarPoint(other, angle + n * M_PI / 8, kButton + 1);
            CGFloat cost = separation(source, candidate);
            if (cost >= distance || !CGRectContainsPoint(area, candidate) || ![self freeAt:candidate before:band]) continue;
            best = candidate;
            distance = cost;
        }
    }
    return best;
}

- (void)place {
    CGPoint seat = [self location:SGEchoListenerXY(_scene.distance)];
    CGPoint origin = [self location:SGEchoOriginXY(_scene.distance)];
    _listener.position = seat;
    _rings.position = origin;
    CGFloat scale = _radius * (1 + SGEchoOriginXY(_scene.distance).y) / kUnit;
    _rings.affineTransform = CGAffineTransformMakeScale(scale, scale);
    _rings.lineWidth = .75 / scale;
    for (int i = 0; i < SGEchoBands; i++) {
        SGEchoPoint p = _scene.point[i];
        CGPoint source = [self location:SGEchoPointXY(p, _scene.distance)];
        CGPoint marker = [self markerFor:i at:source];
        _markers[i].position = marker;
        CGFloat offset = separation(source, marker);
        _ties[i].position = CGPointMake((source.x + marker.x) / 2, (source.y + marker.y) / 2);
        _ties[i].bounds = CGRectMake(0, 0, offset, 1);
        _ties[i].affineTransform = CGAffineTransformMakeRotation(atan2(marker.y - source.y, marker.x - source.x));

        CGFloat angle = p.angle * M_PI / 180, radius = MAX(1, separation(origin, source));
        CGFloat halfWidth = p.spread * M_PI / 360;
        CGAffineTransform turn = CGAffineTransformMakeRotation(angle);
        CAShapeLayer *arc = _arcs[i];
        arc.position = origin;
        arc.affineTransform = CGAffineTransformScale(turn, radius / kUnit, radius / kUnit);
        arc.lineWidth = (i == _selection ? 10 : 7) * kUnit / radius;
        arc.strokeStart = .5 - halfWidth / M_PI;
        arc.strokeEnd = .5 + halfWidth / M_PI;
        CGFloat bearing = SGEchoBearing(p, _scene.distance);
        _pools[i].position = polarPoint(source, bearing, -MIN(20, separation(source, seat) / 2));
        CGFloat width = 56 + radius * sin(halfWidth) * 1.7;
        _pools[i].affineTransform = CGAffineTransformScale(CGAffineTransformMakeRotation(bearing), width / kUnit, .91);
        if (i == _selection) {
            // Give narrow sources usable handles even at zero width.
            CGFloat opening = MAX(halfWidth, 2 * asin(MIN(.7, 25 / (2 * radius))));
            _guide.position = origin;
            _guide.affineTransform = arc.affineTransform;
            _guide.lineWidth = kUnit / radius;
            _guide.strokeStart = .5 - opening / M_PI;
            _guide.strokeEnd = .5 + opening / M_PI;
            for (int j = 0; j < 2; j++)
                _handles[j].position = polarPoint(origin, angle + (2 * j - 1) * opening, radius);
        }
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _radius = MAX(0, MIN(self.bounds.size.width, self.bounds.size.height) / 2 - kHit);
    if (!_hasScene || !_radius) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self place];
    [CATransaction commit];
}

- (void)updateLight {
    for (int i = 0; i < SGEchoBands; i++) {
        float intensity = _selection < 0 ? .75f : _selection == i ? 1 : .24f;
        float opacity = intensity * (.16f + .54f * _levels[i]) * _scene.point[i].level / 100;
        if (fabsf(_pools[i].opacity - opacity) > .002f) _pools[i].opacity = opacity;
    }
}

- (void)showLevels:(const float *)levels {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (int i = 0; i < SGEchoBands; i++) _levels[i] = levels ? levels[i] : .28f;
    [self updateLight];
    [CATransaction commit];
}

- (void)showScene:(SGEchoScene)scene selection:(NSInteger)selection animated:(BOOL)animated {
    BOOL changingBand = !_hasScene || _selection != selection;
    BOOL changingRoom = !_hasScene || scene.venue != _scene.venue || scene.distance != _scene.distance;
    // Faders and the wet/dry slider leave every instrument in place.
    BOOL moving = changingBand || changingRoom;
    for (int i = 0; !moving && i < SGEchoBands; i++) {
        SGEchoPoint a = _scene.point[i], b = scene.point[i];
        moving = a.angle != b.angle || a.radius != b.radius || a.spread != b.spread;
    }
    animated = animated && _hasScene && SGEchoStageAllowsAnimation();
    _hasScene = YES;
    _scene = scene;
    _selection = selection;
    [CATransaction begin];
    [CATransaction setDisableActions:!animated];
    if (animated) {
        [CATransaction setAnimationDuration:changingBand && !changingRoom ? .22 : .45];
        [CATransaction setAnimationTimingFunction:[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut]];
    }
    if (changingBand) {
        for (int i = 0; i < SGEchoBands; i++) {
            BOOL selected = selection == i;
            _markers[i].zPosition = selected ? 2 : 1;
            _markers[i].opacity = selection < 0 || selected ? 1 : .56;
            _markers[i].borderColor = selected ? [UIColor colorWithRed:.57 green:.9 blue:1 alpha:1].CGColor
                                                : [UIColor colorWithWhite:1 alpha:.19].CGColor;
            _arcs[i].opacity = selected ? .57 : selection < 0 ? .25 : .08;
        }
        _listener.opacity = selection < 0 ? 1 : .78;
        _guide.opacity = selection < 0 ? 0 : 1;
        for (int j = 0; j < 2; j++) _handles[j].opacity = selection < 0 ? 0 : 1;
    }
    [self updateLight];
    // On selection, fade the handles in at the new source, never fly them in
    // from their last position or the top left corner.
    if (changingBand && !changingRoom) [CATransaction setDisableActions:YES];
    if (moving && _radius > 0) [self place];
    [CATransaction commit];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    if (!_hasScene || !_radius || recognizer.state != UIGestureRecognizerStatePossible) return NO;
    _start = [touch locationInView:self];
    _target = -1;
    _edge = 0;
    CGFloat nearest = separation(_start, shown(_listener));
    for (int i = 0; i < SGEchoBands; i++) {
        CGFloat d = separation(_start, shown(_markers[i]));
        if (d < nearest) { _target = i; nearest = d; }
    }
    if (_selection >= 0) {
        for (int j = 0; j < 2; j++) {
            CGFloat d = separation(_start, shown(_handles[j]));
            if (d < nearest || d < 6) { _target = _selection; _edge = 2 * j - 1; nearest = d; }
        }
    }
    return nearest <= kHit;
}

- (void)drag:(UILongPressGestureRecognizer *)gesture {
    UIGestureRecognizerState state = gesture.state;
    BOOL began = state == UIGestureRecognizerStateBegan;
    BOOL cancelled = state == UIGestureRecognizerStateCancelled || state == UIGestureRecognizerStateFailed;
    if (began) {
        _initial = _scene;
        for (CALayer *layer in self.layer.sublayers) [layer removeAllAnimations];
    }
    SGEchoScene scene = _initial;
    CGPoint at = [gesture locationInView:self];
    if (!began && !cancelled && _radius > 0 && separation(at, _start) >= 2) {
        CGFloat dx = (at.x - _start.x) / _radius, dy = (at.y - _start.y) / _radius;
        if (_target < 0) {
            scene.distance = SGEchoDistanceAt(SGEchoListenerXY(scene.distance).y + dy);
        } else if (_edge) {
            CGPoint origin = [self location:SGEchoOriginXY(scene.distance)];
            CGFloat start = atan2(_start.x - origin.x, origin.y - _start.y);
            CGFloat angle = atan2(at.x - origin.x, origin.y - at.y);
            int change = (int)lround(_edge * remainder(angle - start, 2 * M_PI) * 360 / M_PI);
            scene.point[_target].spread = SGEchoBound(scene.point[_target].spread + change, 0, 180);
        } else {
            SGEchoPoint point = scene.point[_target];
            SGEchoXY xy = SGEchoPointXY(point, scene.distance);
            xy.x += dx;
            xy.y += dy;
            scene.point[_target] = SGEchoPointAt(point, xy, scene.distance);
        }
    }
    [self showScene:scene selection:_target animated:began];
    if (_edited) _edited(scene, _target, cancelled || state == UIGestureRecognizerStateEnded);
}

@end
