#import "BarSwipe.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Shared/SGMediaClock.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Kit/SGRBridges.h"
#import "Redesigned/Player/PlayerTrackMotion.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/Player/SGLastTrack.h"
#import "Shared/Player/PlayerState.h"

static const CGFloat kPageMidpoint = 0.5;
// A rejected skip or a local file may never supply a tagged image.
static const NSTimeInterval kSwipeHandoffSeconds = 3;
static const NSTimeInterval kSwipeHandoffGrace = .15;

static NSString *queueID(SPTPlayerTrack *track) {
    NSString *uid = track.UID;
    return uid.length ? uid : [track.URI description];
}

// A second swipe can start before the player acknowledges the first.
// Look up only the destination and its neighbours, preserving placeholders.
static NSUInteger queueIndex(NSArray *items, Class track, NSString *origin) {
    NSUInteger count = items.count;
    for (NSUInteger index = 0; index < count; ++index) {
        id item = items[index];
        if ([item isKindOfClass:track] && [queueID(item) isEqual:origin]) return index;
    }
    return NSNotFound;
}

static BOOL singleNativeCover(UIView *view, UIImageView **host) {
    if (view.hidden || view.alpha <= 0 || [view conformsToProtocol:@protocol(SGAlbumCoverPresentation)]) return YES;
    if ([view isKindOfClass:UIImageView.class]) {
        if (*host) return NO;
        *host = (UIImageView *)view;
    }
    for (UIView *child in view.subviews) if (!singleNativeCover(child, host)) return NO;
    return YES;
}

@implementation SGRBarSwipe {
    __weak UIScrollView *_pager;
    __weak UIView *_artwork;
    CADisplayLink *_link;
    NSTimer *_handoffTimer;
    CGFloat _startX, _pageWidth, _lastOffsetX, _lastDrag;
    NSInteger _armed;
    BOOL _released, _blocked, _coasting;
    CFTimeInterval _settlingSince, _settleDuration, _handoffDeadline;
    CGFloat _progress, _target, _rendered;
    NSString *_playing;
    NSMutableArray<NSString *> *_expected;
    SPTPlayerTrack *_destination, *_current, *_next, *_previous;
    UIView *_clip, *_outgoing;
    UIImageView *_forward, *_back, *_pending;
    UIView *_textClip, *_outgoingText, *_forwardText, *_backText;
    CALayer *_mask, *_textMask;
    NSUInteger _generation;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(artworkChanged:)
        name:SGRNowPlayingArtworkDidChangeNotification object:nil];
    return self;
}

- (void)dealloc {
    [_handoffTimer invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)artworkChanged:(NSNotification *)note {
    if (_handoffDeadline) [self reconcile:SGPlayerState().track artworkChanged:YES];
}

- (UIView *)preview { return _clip; }
- (UIView *)metadataPreview { return _textClip; }

- (void)clearGesture {
    _handoffDeadline = 0;
    _released = _blocked = _coasting = NO;
    _settlingSince = 0;
    _progress = _target = _rendered = 0;
    _armed = 0;
}

- (void)stopFollowing {
    [_link invalidate];
    _link = nil;
    [_handoffTimer invalidate];
    _handoffTimer = nil;
    _current = _previous = _next = nil;
}

- (void)releaseMetadata {
    if (!_textClip && !_textMask) return;
    [_textClip removeFromSuperview];
    if (_textMask && _pager.layer.mask == _textMask) _pager.layer.mask = nil;
    _textClip = _outgoingText = _forwardText = _backText = nil;
    _textMask = nil;
}

- (void)reset {
    ++_generation;
    [self clearGesture];
    SGRTrackMotion(nil, nil, NO);
    [self stopFollowing];
    [self releaseMetadata];
    [_clip removeFromSuperview];
    if (_mask && _artwork.layer.mask == _mask) _artwork.layer.mask = nil;
    _clip = _outgoing = nil;
    _forward = _back = _pending = nil;
    _mask = nil;
    _destination = nil;
    _expected = nil;
    _coverMetadata = nil;
    _coverKeys = nil;
}

- (void)followPager:(UIScrollView *)pager artwork:(UIView *)artwork {
    if (_pager != pager) {
        [self reset];
        [_pager.panGestureRecognizer removeTarget:self action:@selector(panned:)];
        _pager = pager;
        _playing = queueID(SGPlayerState().track);
        [pager.panGestureRecognizer addTarget:self action:@selector(panned:)];
    }
    if (_artwork != artwork || (_clip && _clip.superview != artwork.superview)) {
        [self reset];
        _artwork = artwork;
    }
    if (_clip) [self placePreview];
    [self refreshArtwork];
}

- (void)placePreview {
    _clip.frame = _artwork.frame;
    _clip.layer.cornerRadius = _artwork.layer.cornerRadius;
    _clip.layer.cornerCurve = _artwork.layer.cornerCurve;
    if (_handoffDeadline) {
        _outgoing.frame = _clip.bounds;
        _pending.frame = _clip.bounds;
    }
}

- (void)trackChanged:(SPTPlayerTrack *)track visible:(BOOL)visible {
    NSString *identity = queueID(track);
    if (_expected) {
        if (visible) [self reconcile:track artworkChanged:NO];
        else {
            _playing = identity;
            [self reset];
        }
        return;
    }
    if ([_playing isEqual:identity]) return;
    BOOL changed = _playing && identity;
    _playing = identity;
    [self reset];
    if (!changed || !visible || !_pager.window || _pager.dragging || _pager.decelerating) return;
    if (@available(iOS 17.4, *)) if (_pager.scrollAnimating) return;
    SGRTrackMotion(_artwork, _pager, NO);
}

- (void)showPendingCover {
    if (!_pending.image) return;
    [_outgoing removeFromSuperview];
    _outgoing = _pending;
    _pending = nil;
}

- (UIImageView *)preview:(SPTPlayerTrack *)track {
    UIImageView *picture = [[UIImageView alloc] initWithFrame:_clip.bounds];
    picture.contentMode = UIViewContentModeScaleAspectFill;
    picture.clipsToBounds = YES;
    [_clip addSubview:picture];
    SGShownTrack *shown = SGShownTrackUpcoming(track);
    if (!shown) return picture;
    __weak UIImageView *target = picture;
    NSUInteger generation = _generation;
    SGShownTrackArtwork(shown, ^(UIImage *image) {
        if (generation != self->_generation || !image || target.image) return;
        target.image = image;
        if (target == self->_pending) {
            target.frame = self->_outgoing.frame;
            [self showPendingCover];
        }
    });
    return picture;
}

- (void)followFrames {
    if (_link) return;
    [_handoffTimer invalidate];
    _handoffTimer = nil;
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(sample:)];
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

// The preview has settled. Reports, layout and the artwork bridge still wake
// it immediately. Only an unannounced native image change needs a fallback.
- (void)waitForArtwork {
    [_link invalidate];
    _link = nil;
    __weak SGRBarSwipe *weak = self;
    _handoffTimer = [NSTimer timerWithTimeInterval:.1 repeats:YES block:^(NSTimer *timer) {
        SGRBarSwipe *swipe = weak;
        if (!swipe || swipe->_handoffTimer != timer) { [timer invalidate]; return; }
        if (swipe->_pager.bounds.size.width != swipe->_pageWidth) [swipe reset];
        else [swipe refreshArtwork];
    }];
    _handoffTimer.tolerance = .02;
    [NSRunLoop.mainRunLoop addTimer:_handoffTimer forMode:NSRunLoopCommonModes];
}

- (void)refreshArtwork {
    if (_expected) [self reconcile:SGPlayerState().track artworkChanged:NO];
}

- (void)reconcile:(SPTPlayerTrack *)track artworkChanged:(BOOL)changed {
    if (!_artwork.window || !_pager.window || (_clip && !_clip.window)) {
        [self reset];
        return;
    }
    NSString *identity = queueID(track);
    if (identity && ![_playing isEqual:identity]) {
        NSUInteger index = [_expected indexOfObject:identity];
        if (index != NSNotFound) {
            [_expected removeObjectsInRange:NSMakeRange(0, index + 1)];
        } else {
            // The native skip may report before the pager has finished settling.
            NSInteger page = _settlingSince ? _target : _rendered > 0 ? 1 : _rendered < 0 ? -1 : 0;
            SPTPlayerTrack *candidate = page > 0 ? _next : _previous;
            if (!_clip) {
                _playing = identity;
                [self reset];
                return;
            }
            if (!_handoffDeadline && page && [queueID(candidate) isEqual:identity]) {
                [self keepPage:page];
            } else {
                ++_generation;
                [self keepPage:0];
                [self releaseMetadata];
                [_pending removeFromSuperview];
                _destination = track;
                _pending = [self preview:track];
                [self showPendingCover];
            }
            [_expected removeAllObjects];
            _settlingSince = 0;
            _handoffDeadline = SG_MEDIA_CLOCK() + kSwipeHandoffSeconds;
            [self followFrames];
        }
        _playing = identity;
    }
    if (!_handoffDeadline) return;
    BOOL expired = SG_MEDIA_CLOCK() >= _handoffDeadline;
    if (!identity || _expected.count) {
        if (!expired) return;
        if (![identity isEqual:queueID(_destination)]) {
            _playing = identity;
            [self reset];
            return;
        }
        [_expected removeAllObjects];
    }
    [self releaseMetadata];
    UIImageView *host = nil;
    BOOL unique = singleNativeCover(_artwork, &host);
    SGRBarCoverOwnership ownership = !unique ? SGRBarCoverMismatch :
        host ? [self ownershipOf:host forTrack:track] : SGRBarCoverUntagged;
    // Once the preview is painted it can still mask a revised cover, even
    // after the timer stops. Only a fresh bridge delivery can replace it.
    UIImageView *preview = _pending;
    if (!preview && changed && [_outgoing isKindOfClass:UIImageView.class]) preview = (UIImageView *)_outgoing;
    if (preview && ownership != SGRBarCoverOwned && [identity isEqual:queueID(_destination)]) {
        UIImage *current = SGRCurrentTrackArtwork(NULL);
        if (current && preview.image != current) {
            preview.image = current;
            if (_pending) [self showPendingCover];
        }
    }
    if (ownership == SGRBarCoverOwned || (expired && _pending)) [self reset];
    else if (expired) [self stopFollowing];
}

static void drawPair(UIView *clip, UIView *outgoing, UIView *incoming, CGFloat progress, BOOL fade, BOOL transitionOutgoing) {
    CGFloat amount = MIN(1, fabs(progress));
    CGFloat distance = fade ? 0 : clip.bounds.size.width * (progress > 0 ? 1 : -1);
    outgoing.frame = transitionOutgoing ? CGRectOffset(clip.bounds, -distance * amount, 0) : clip.bounds;
    incoming.frame = CGRectOffset(clip.bounds, distance * (1 - amount), 0);
    outgoing.alpha = fade && transitionOutgoing ? 1 - amount : 1;
    incoming.alpha = fade ? amount : 1;
}

- (void)drawProgress:(CGFloat)progress {
    _rendered = progress;
    UIView *art = _artwork;
    if (!art.window || CGRectIsEmpty(art.bounds)) return;
    if (!_clip) {
        if (art.layer.mask || progress == 0) return;
        _outgoing = [art snapshotViewAfterScreenUpdates:NO];
        if (!_outgoing) return;
        _clip = [UIView new];
        _clip.userInteractionEnabled = NO;
        _clip.accessibilityElementsHidden = YES;
        _clip.clipsToBounds = YES;
        [self placePreview];
        [_clip addSubview:_outgoing];
        [art.superview insertSubview:_clip aboveSubview:art];
        _mask = [CALayer layer];
        art.layer.mask = _mask;
    }
    if (!_pager.layer.mask && !_textClip) {
        _outgoingText = SGRBarPreviewText(_current, _pager, _startX);
        if (_outgoingText) {
            CGRect textFrame = _pager.frame;
            CGRect cover = [art convertRect:art.bounds toView:_pager.superview];
            if (CGRectIntersectsRect(textFrame, cover)) {
                BOOL left = CGRectGetMidX(cover) < CGRectGetMidX(textFrame);
                CGFloat start = left ? CGRectGetMaxX(cover) : CGRectGetMinX(textFrame);
                CGFloat end = left ? CGRectGetMaxX(textFrame) : CGRectGetMinX(cover);
                textFrame.origin.x = start;
                textFrame.size.width = end - start;
            }
            _textClip = [[UIView alloc] initWithFrame:textFrame];
            _textClip.clipsToBounds = YES;
            _textClip.userInteractionEnabled = NO;
            _textClip.accessibilityElementsHidden = YES;
            [_textClip addSubview:_outgoingText];
            [_pager.superview insertSubview:_textClip aboveSubview:_pager];
            _textMask = [CALayer layer];
            _pager.layer.mask = _textMask;
        }
    }
    if (progress > 0 && _next && !_forward) _forward = [self preview:_next];
    if (progress < 0 && _previous && !_back) _back = [self preview:_previous];
    if (progress > 0 && _textClip && !_forwardText) {
        _forwardText = SGRBarPreviewText(_next, _pager, _startX + _pageWidth);
        if (_forwardText) [_textClip addSubview:_forwardText];
    }
    if (progress < 0 && _textClip && !_backText) {
        _backText = SGRBarPreviewText(_previous, _pager, _startX - _pageWidth);
        if (_backText) [_textClip addSubview:_backText];
    }
    _forwardText.hidden = _forward.hidden = progress <= 0;
    _backText.hidden = _back.hidden = progress >= 0;
    BOOL fade = SGRReduceMotion();
    UIImageView *incoming = progress > 0 ? _forward : _back;
    drawPair(_clip, _outgoing, incoming, progress, fade, !fade && incoming.image);
    UIView *text = progress > 0 ? _forwardText : _backText;
    drawPair(_textClip, _outgoingText, text, progress, fade, text || [self atEdgeForDrag:progress]);
}

- (void)keepPage:(NSInteger)page {
    [self drawProgress:page];
    if (page != 0) {
        _destination = page > 0 ? _next : _previous;
        [_expected addObject:queueID(_destination)];
        _pending = page > 0 ? _forward : _back;
        [self showPendingCover];
        _outgoingText = page > 0 ? _forwardText : _backText;
        if (!_outgoingText) [self releaseMetadata];
    }
    for (UIView *view in _textClip.subviews) if (view != _outgoingText) [view removeFromSuperview];
    _forwardText = _backText = nil;
    for (UIView *view in _clip.subviews) if (view != _outgoing && view != _pending) [view removeFromSuperview];
    _forward = _back = nil;
}

- (void)finishSettle {
    _settlingSince = 0;
    if (!_clip || (!_target && !_destination)) {
        [self reset];
        return;
    }
    [self keepPage:_target];
    _handoffDeadline = SG_MEDIA_CLOCK() + kSwipeHandoffSeconds;
    [self refreshArtwork];
}

- (void)settle:(CGFloat)target feedback:(SGFeedback)feedback {
    SGPlayFeedback(feedback);
    _target = target;
    if (!_clip || _progress == target || SGRReduceMotion()) {
        [self finishSettle];
        return;
    }
    _settleDuration = SGRMotionToken(SGRMotionFade, SGRCurrentMotion()).duration * fabs(_target - _progress);
    _settlingSince = SG_MEDIA_CLOCK();
}

- (BOOL)atEdgeForDrag:(CGFloat)drag {
    UIEdgeInsets inset = _pager.adjustedContentInset;
    return drag > 0 ? _startX + _pageWidth >= _pager.contentSize.width + inset.right : _startX <= -inset.left;
}

// The native pager owns the detent and the skip. Follow its offset through deceleration.
- (void)sample:(CADisplayLink *)link {
    UIScrollView *pager = _pager;
    if (link != _link) return;
    if (!pager.window || !_artwork.window || pager.bounds.size.width != _pageWidth) {
        [self reset];
        return;
    }
    if (_handoffDeadline) {
        [self refreshArtwork];
        if (_link && _handoffDeadline && SG_MEDIA_CLOCK() >= _handoffDeadline - kSwipeHandoffSeconds + kSwipeHandoffGrace)
            [self waitForArtwork];
        return;
    }
    if (_settlingSince) {
        CGFloat remaining = 1 - (SG_MEDIA_CLOCK() - _settlingSince) / _settleDuration;
        if (remaining <= 0) [self finishSettle];
        else [self drawProgress:_target + (_progress - _target) * remaining * remaining * remaining];
        return;
    }
    CGFloat drag = -[pager.panGestureRecognizer translationInView:pager].x / _pageWidth;
    CGFloat offsetX = pager.contentOffset.x;
    CGFloat step = (offsetX - _lastOffsetX) / _pageWidth;
    CGFloat fingerStep = drag - _lastDrag;
    _lastOffsetX = offsetX;
    _lastDrag = drag;
    _coasting |= pager.isDecelerating;
    // After release, a recycle jumps against the visible page, never toward its detent.
    CGFloat recycle = _released ? (_coasting && step * _progress < 0 ? step : 0) : step - fingerStep;
    if (fabs(recycle) > kPageMidpoint) _startX += round(recycle) * _pageWidth;
    CGFloat progress = (offsetX - _startX) / _pageWidth;
    BOOL edge = [self atEdgeForDrag:drag];
    if (edge && !progress && !_released) progress = drag / (1 + fabs(drag) / kPageMidpoint);
    NSInteger armed = fabs(progress) < kPageMidpoint ? 0 : progress > 0 ? 1 : -1;
    if (armed != _armed) {
        _armed = armed;
        SGPrepareFeedback(armed ? SGFeedbackSkip : SGFeedbackRelease);
    }
    if (_released && !pager.isDragging && !pager.isDecelerating) {
        BOOL committed = armed && !_blocked && queueID(armed > 0 ? _next : _previous);
        CGFloat target = committed ? armed : 0;
        [self settle:target feedback:committed ? SGFeedbackSkip : _blocked ? SGFeedbackEdge : SGFeedbackRelease];
        return;
    }
    _progress = MAX(-1, MIN(1, progress));
    [self drawProgress:_progress];
}

- (void)panned:(UIPanGestureRecognizer *)pan {
    UIScrollView *pager = _pager;
    if (pan != pager.panGestureRecognizer) return;
    if (pan.state == UIGestureRecognizerStateBegan) {
        CGPoint velocity = [pan velocityInView:pager];
        if (fabs(velocity.x) <= fabs(velocity.y) || pager.bounds.size.width <= 0) return;
        SPTPlayerState *state = SGPlayerState();
        if (_handoffDeadline) [self refreshArtwork];
        if (_clip) {
            if (!_handoffDeadline) {
                NSInteger page = round(_rendered);
                [self keepPage:queueID(page > 0 ? _next : _previous) ? page : 0];
            }
            [self clearGesture];
        } else {
            [self reset];
            _playing = queueID(state.track);
            _expected = [NSMutableArray array];
        }
        _pageWidth = pager.bounds.size.width;
        _lastOffsetX = pager.contentOffset.x;
        _lastDrag = -[pan translationInView:pager].x / _pageWidth;
        _startX = round(_lastOffsetX / _pageWidth) * _pageWidth;
        SPTPlayerTrack *playing = state.track;
        _current = _destination ?: playing;
        Class track = NSClassFromString(@"SPTPlayerTrack");
        NSArray *history = state.reverse, *future = SGPlayerFuture(state);
        if (![history isKindOfClass:NSArray.class]) history = nil;
        id before = nil, after = nil;
        NSString *origin = queueID(_current);
        if (origin && (_current == playing || [origin isEqual:queueID(playing)])) {
            before = history.lastObject;
            after = future.firstObject;
        } else if (origin) {
            NSUInteger index = queueIndex(history, track, origin);
            if (index != NSNotFound) {
                before = index ? history[index - 1] : nil;
                after = index + 1 < history.count ? history[index + 1] : (playing ?: future.firstObject);
            } else if ((index = queueIndex(future, track, origin)) != NSNotFound) {
                before = index ? future[index - 1] : (playing ?: history.lastObject);
                after = index + 1 < future.count ? future[index + 1] : nil;
            }
        }
        _next = [after isKindOfClass:track] ? after : nil;
        _previous = [before isKindOfClass:track] ? before : nil;
        if (pager.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft) {
            SPTPlayerTrack *swap = _next;
            _next = _previous;
            _previous = swap;
        }
        SGPrepareFeedback(SGFeedbackDetent);
        [self followFrames];
    }
    if (!_link || _handoffDeadline) return;
    if (pan.state == UIGestureRecognizerStateEnded) {
        CGFloat drag = -[pan translationInView:pager].x;
        _blocked = fabs(drag) >= _pageWidth * kPageMidpoint && [self atEdgeForDrag:drag];
        _released = YES;
        _coasting = pager.isDecelerating;
    } else if (pan.state == UIGestureRecognizerStateCancelled || pan.state == UIGestureRecognizerStateFailed) {
        [self settle:0 feedback:SGFeedbackRelease];
    } else [self sample:_link];
}
@end
