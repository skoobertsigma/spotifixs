// The player can report the previous position for a few callbacks after seekTo:.
// Stick to the requested position until a matching report or a bounded timeout,
// including when a paused player sends no further state changes.
typedef struct {
    double target;
    CFTimeInterval sent;
} SGRStyleSeekRequest;

static inline double styleSeekPosition(SGRStyleSeekRequest *request, double reported, double rate, CFTimeInterval now) {
    if (!request->sent) return reported;
    double elapsed = now - request->sent;
    double expected = request->target + elapsed * rate;
    if (elapsed < .8 && fabs(reported - expected) > .35 && fabs(reported - request->target) > .18)
        return expected;
    request->sent = 0;
    return reported;
}

// Both ends of the transition stay laid out at their real size. The moving
// image shares the album bitmap. No screenshots or per-frame layout passes.
static UIViewPropertyAnimator *styleReadingTransition(SGRStyleSurface *player, SGRStyleReading *page,
                                                    BOOL opening, BOOL travel, NSTimeInterval duration,
                                                    void (^completion)(BOOL expanded)) {
    [player layoutIfNeeded];
    [page layoutIfNeeded];
    UIViewPropertyAnimator *motion = [[UIViewPropertyAnimator alloc] initWithDuration:duration
        controlPoint1:CGPointMake(.22, .77) controlPoint2:CGPointMake(.24, 1) animations:nil];
    BOOL match = travel && player.art.image && player.art.contentMode != UIViewContentModeCenter &&
        player.art.image == page.art.image && player.art.superview == player &&
        CGAffineTransformIsIdentity(player.transform) && !CGRectIsEmpty(player.art.bounds) && !CGRectIsEmpty(page.art.bounds);
    UIImageView *cover = nil;
    UIView *cut = nil;
    CGRect start = CGRectZero;
    CGAffineTransform angle = CGAffineTransformIdentity;
    if (match) {
        // Use the unrotated label bounds on Turntable. Its axis-aligned
        // bounding box would make the record jump in size as it stopped.
        start = player.art.bounds;
        CGPoint center = [player convertPoint:player.art.center toView:page];
        start.origin = CGPointMake(center.x - start.size.width * .5, center.y - start.size.height * .5);
        angle = player.art.transform;
        cover = [[UIImageView alloc] initWithImage:player.art.image];
        cover.contentMode = UIViewContentModeScaleAspectFill;
        cover.clipsToBounds = YES;
        cover.layer.cornerCurve = player.art.layer.cornerCurve;
        [page insertSubview:cover aboveSubview:page.stage];
        if ([player isKindOfClass:SGRStylePoster.class]) {
            // The paper cut is part of the cover until it becomes a square.
            CAShapeLayer *edge = ((SGRStylePoster *)player).edge;
            CAShapeLayer *paper = [CAShapeLayer layer];
            paper.path = edge.path;
            paper.fillColor = edge.fillColor;
            cut = [[UIView alloc] initWithFrame:player.art.bounds];
            [cut.layer addSublayer:paper];
            [cover addSubview:cut];
        } else if ([player.art.layer.mask isKindOfClass:CAGradientLayer.class]) {
            CAGradientLayer *fade = (id)player.art.layer.mask;
            CAGradientLayer *copy = [CAGradientLayer layer];
            copy.startPoint = fade.startPoint;
            copy.endPoint = fade.endPoint;
            copy.colors = fade.colors;
            copy.locations = fade.locations;
            copy.frame = player.art.bounds;
            cover.layer.mask = copy;
        }
        player.art.hidden = page.art.hidden = YES;
    }
    CGRect thumb = page.art.frame;
    UIColor *background = page.backgroundColor;
    NSArray<UIView *> *body = @[page.stage, page.lyric, page.nextLyric, page.upNext, page.seek, page.elapsed, page.total];
    NSArray<UIView *> *heading = @[page.title, page.artist, page.close];
    NSArray<UIButton *> *controls = @[page.previous, page.play, page.next, page.heart];
    NSArray<UIButton *> *keys = @[player.previous, player.play, player.next, player.heart];
    BOOL carry = travel && CGAffineTransformIsIdentity(player.transform) && ![player isKindOfClass:SGRStyleWheel.class];
    if (carry) for (UIButton *key in keys) key.hidden = YES;
    void (^place)(BOOL) = ^(BOOL expanded) {
        CGFloat show = expanded ? 1 : 0;
        page.backgroundColor = expanded ? background : [background colorWithAlphaComponent:0];
        if (cover) {
            CGRect rect = expanded ? thumb : start;
            cover.bounds = (CGRect){CGPointZero, rect.size};
            cover.center = CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));
            cover.transform = expanded ? CGAffineTransformIdentity : angle;
            cover.layer.cornerRadius = expanded ? page.art.layer.cornerRadius : player.art.layer.cornerRadius;
            if (cut) {
                cut.transform = CGAffineTransformMakeScale(rect.size.width / start.size.width, rect.size.height / start.size.height);
                cut.center = CGPointMake(rect.size.width / 2, rect.size.height / 2);
                cut.alpha = 1 - show;
            }
        } else {
            page.art.alpha = show;
            page.art.transform = expanded || !travel ? CGAffineTransformIdentity : CGAffineTransformMakeScale(.8, .8);
        }
        for (UIView *view in heading) {
            view.alpha = show;
            view.transform = CGAffineTransformMakeTranslation(0, expanded || !travel ? 0 : -14);
        }
        for (UIView *view in body) {
            view.alpha = show;
            view.transform = CGAffineTransformMakeTranslation(0, expanded || !travel ? 0 : view == page.stage ? 50 : 22);
        }
        for (NSUInteger i = 0; i < controls.count; i++) {
            UIButton *key = controls[i], *source = keys[i];
            key.alpha = carry ? 1 : show;
            CGAffineTransform t = CGAffineTransformIdentity;
            if (carry && !expanded) {
                CGPoint from = [player convertPoint:source.center toView:page];
                t = CGAffineTransformMakeTranslation(from.x - key.center.x, from.y - key.center.y);
                CGFloat scale = MIN(1, source.bounds.size.height / MAX(1, key.bounds.size.height));
                t = CGAffineTransformScale(t, scale, scale);
            }
            key.transform = t;
        }
    };
    [UIView performWithoutAnimation:^{ place(!opening); }];
    [motion addAnimations:^{ place(opening); }];
    [motion addCompletion:^(UIViewAnimatingPosition position) {
        [cover removeFromSuperview];
        if (cover) player.art.hidden = page.art.hidden = NO;
        if (carry) for (UIButton *key in keys) key.hidden = NO;
        if (completion) completion(position == UIViewAnimatingPositionEnd ? opening : !opening);
    }];
    return motion;
}

// Let the old line finish leaving for the first half of the incoming lift.
// Reuse the attributed text, with no snapshot of the playing surface.
static void styleRetireText(UILabel *label) {
    if (label.hidden || !label.text.length || CGRectIsEmpty(label.bounds) || !label.window) return;
    UILabel *old = [[UILabel alloc] initWithFrame:label.frame];
    old.accessibilityElementsHidden = YES;
    old.isAccessibilityElement = NO;
    old.font = label.font;
    old.textColor = label.textColor;
    old.numberOfLines = label.numberOfLines;
    old.attributedText = label.attributedText;
    [label.superview insertSubview:old belowSubview:label];
    [UIView animateWithDuration:.18 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction
        animations:^{ old.alpha = 0; old.transform = CGAffineTransformMakeTranslation(0, -19); }
        completion:^(BOOL finished) { [old removeFromSuperview]; }];
}

// Keep joined syllables together for the type treatment. Highlight changes
// only recolor the run, so the rest of the line never shifts on a beat.
static NSInteger styleWordAt(NSArray<SGKaraokeWord *> *parts, NSInteger ms) {
    NSInteger word = -1;
    for (SGKaraokeWord *part in parts) {
        if (part.start > ms) break;
        word++;
    }
    return word;
}

static NSAttributedString *styleSungText(NSString *text, NSArray<SGKaraokeWord *> *parts,
                                          NSInteger current, BOOL timed, CGFloat posterSize, BOOL glow) {
    NSMutableAttributedString *result = [[NSMutableAttributedString alloc] initWithString:text];
    if ((!timed && !posterSize) || !text.length) return result;
    NSRange active = NSMakeRange(0, 0), accent = active;
    NSUInteger offset = 0;
    NSInteger longest = 0, index = 0;
    if (timed) for (SGKaraokeWord *part in parts) {
        if (offset && !part.joined) offset++;
        NSRange range = NSMakeRange(offset, part.text.length);
        if (NSMaxRange(range) > text.length) break;
        if (index == current) active = range;
        NSInteger length = part.end - part.start;
        if (posterSize && length > longest && !part.joined && range.length >= 2 &&
            (index + 1 == (NSInteger)parts.count || !parts[index + 1].joined)) {
            longest = length;
            accent = range;
        }
        offset = NSMaxRange(range);
        index++;
    }
    if (posterSize) {
        // Spotify often supplies just a line. Keep the same typography and
        // lift on those tracks, without assigning a clock to individual words.
        if (!timed && text.length <= 34) {
            NSUInteger start = 0;
            for (NSString *part in [text componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]) {
                if (part.length >= 3 && part.length <= 9) { accent = NSMakeRange(start, part.length); break; }
                start += part.length + 1;
            }
        }
        [result addAttribute:NSFontAttributeName value:[UIFont systemFontOfSize:posterSize weight:UIFontWeightBold]
                       range:NSMakeRange(0, text.length)];
        if (accent.length && accent.length <= 12 && text.length <= 34)
            [result addAttribute:NSFontAttributeName value:[UIFont systemFontOfSize:posterSize * 1.5 weight:UIFontWeightBold]
                           range:accent];
    }
    if (!timed) return result;
    NSUInteger end = NSMaxRange(active);
    if (end) [result addAttribute:NSForegroundColorAttributeName value:UIColor.whiteColor range:NSMakeRange(0, end)];
    if (end < text.length)
        [result addAttribute:NSForegroundColorAttributeName value:[UIColor colorWithWhite:1 alpha:.35]
                       range:NSMakeRange(end, text.length - end)];
    if (glow && active.length) {
        NSShadow *shadow = [NSShadow new];
        shadow.shadowOffset = CGSizeZero;
        shadow.shadowColor = [UIColor colorWithWhite:1 alpha:.46];
        shadow.shadowBlurRadius = 5;
        [result addAttribute:NSShadowAttributeName value:shadow range:active];
    }
    return result;
}

// A new line rises from the next-line slot. Only the text layers travel,
// leaving the controls, cover, and progress clock in place.
static void styleLiftText(UILabel *label, CGFloat distance, NSTimeInterval duration) {
    if (label.hidden || !label.text.length || CGRectIsEmpty(label.bounds)) return;
    CABasicAnimation *lift = [CABasicAnimation animationWithKeyPath:@"transform.translation.y"];
    lift.additive = YES;
    lift.fromValue = @(distance);
    lift.toValue = @0;
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = @.15;
    fade.toValue = @(label.layer.opacity);
    CAAnimationGroup *group = [CAAnimationGroup animation];
    group.animations = @[lift, fade];
    group.duration = duration;
    group.timingFunction = [CAMediaTimingFunction functionWithControlPoints:.22 :.70 :.24 :1];
    [label.layer addAnimation:group forKey:@"style.line"];
}

static void styleFadeContents(UIView *view, NSTimeInterval duration) {
    CATransition *fade = [CATransition animation];
    fade.type = kCATransitionFade;
    fade.duration = duration;
    fade.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [view.layer addAnimation:fade forKey:@"style.content"];
}
