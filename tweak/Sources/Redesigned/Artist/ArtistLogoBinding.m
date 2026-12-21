#import "ArtistLogoBinding.h"
#import "Artist.h"
#import "Core/SGCore.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/AnimatedArtwork/SGFanart.h"
#import "Shared/ArtworkManager/SGArtworkStudio.h"
#import "Redesigned/Kit/SGRTokens.h"

#import <objc/runtime.h>

static char ownerKey;
// Keep artist marks local, keyed by Spotify ID so namesakes never share
// artwork. Read and downsample on the same worker as the custom logo check.
static UIImage *bundledMark(NSString *uri) {
    NSString *prefix = @"spotify:artist:";
    if (![uri hasPrefix:prefix] || uri.length != prefix.length + 22) return nil;
    NSString *artistID = [uri substringFromIndex:prefix.length];
    if ([artistID rangeOfString:@"[^A-Za-z0-9]" options:NSRegularExpressionSearch].length) return nil;
    NSURL *url = [SGResourceBundle() URLForResource:artistID withExtension:@"png" subdirectory:@"ArtistMarks"];
    if (!url) return nil;
    UIImage *image = [UIImage imageWithContentsOfFile:url.path];
    return [image imageByPreparingThumbnailOfSize:CGSizeMake(768, 256)] ?: image;
}

static void SGRFetchLogoSnapshot(NSString *uri, BOOL includeMark, void (^done)(SGArtistLogoEdit *, UIImage *)) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        SGArtistLogoEdit *edit = [SGArtistLogoEdit beginForArtist:uri error:nil];
        UIImage *mark = includeMark && edit && !edit.revisionID ? bundledMark(uri) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{ done(edit, mark); });
    });
}

typedef NS_ENUM(NSUInteger, LogoState) { LogoDirty, LogoLoading, LogoSettled };
typedef NS_ENUM(NSUInteger, LogoSource) { LogoName, LogoApple, LogoFanart, LogoCustom, LogoBundled };

@implementation SGRArtistLogoBinding {
    __weak SGRHeaderInfo *_info;
    NSString *_uri, *_name;
    BOOL (^_current)(NSString *, NSString *);
    SGRLogoChoose _choose;
    id _observer;
    NSUInteger _ticket, _choice;
    BOOL _confirmed;
    LogoSource _source;
    LogoState _state;
}
- (instancetype)initWithInfo:(SGRHeaderInfo *)info current:(BOOL (^)(NSString *, NSString *))current
                      choose:(SGRLogoChoose)choose {
    if (!(self = [super init])) return nil;
    _info = info;
    _current = [current copy];
    _choose = [choose copy];
    SGRArtistLogoBinding *previous = objc_getAssociatedObject(info, &ownerKey);
    [previous retire];
    objc_setAssociatedObject(info, &ownerKey, self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [UIView performWithoutAnimation:^{ [info showTitleImage:nil]; }];
    __weak typeof(self) weak = self;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(fanartChanged:) name:SGFanartKeyDidChange object:nil];
    _observer = [NSNotificationCenter.defaultCenter addObserverForName:SGArtistLogosDidChangeNotification object:nil queue:nil
        usingBlock:^(NSNotification *note) {
            dispatch_block_t changed = ^{
                SGRArtistLogoBinding *me = weak;
                if (me && [me ownsInfo:me->_info] && (!note.object || [me->_uri isEqual:note.object])) [me changed];
            };
            if (NSThread.isMainThread) changed();
            else dispatch_async(dispatch_get_main_queue(), changed);
        }];
    return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:_observer]; }

- (BOOL)ownsInfo:(SGRHeaderInfo *)info {
    return info && info == _info && objc_getAssociatedObject(info, &ownerKey) == self;
}
- (void)detach {
    _ticket++;
    _confirmed = NO;
    _state = LogoDirty;
    if ([self ownsInfo:_info]) _info.chooseLogo = nil;
}
- (void)showName {
    _source = LogoName;
    [UIView performWithoutAnimation:^{ [self->_info showTitleImage:nil]; }];
}
- (void)showFallback:(UIImage *)mark {
    if (_source == LogoBundled && mark) return;
    if (_source != LogoName) [self showName];
    if (!mark) return;
    _source = LogoBundled;
    if (mark.size.width >= 1.4 * mark.size.height) [_info showTitleImage:mark];
    else [_info showTitleMark:mark];
}
- (void)retire {
    [self detach];
    if ([self ownsInfo:_info]) objc_setAssociatedObject(_info, &ownerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [NSNotificationCenter.defaultCenter removeObserver:_observer];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
- (BOOL)currentTicket:(NSUInteger)ticket uri:(NSString *)uri name:(NSString *)name {
    return ticket == _ticket && _confirmed && [self ownsInfo:_info] && [_uri isEqual:uri] &&
        [_name isEqual:name] && _current(uri, name);
}

- (void)bindURI:(NSString *)uri name:(NSString *)name {
    if (![self ownsInfo:_info]) return;
    if ((uri && ![uri isEqual:_uri]) || (name.length && ![name isEqual:_name])) {
        [self detach];
        _uri = [uri copy]; _name = [name copy];
        [self showName];
    }
    if (!uri || !name.length) {
        if (_confirmed) {
            _confirmed = NO; _ticket++;
            _info.chooseLogo = nil;
            if (_state == LogoLoading) _state = LogoDirty;
        }
        return;
    }
    if (!_confirmed) {
        _confirmed = YES;
        NSUInteger ticket = _ticket;
        __weak typeof(self) weak = self;
        BOOL (^current)(void) = ^BOOL{ return [weak currentTicket:ticket uri:uri name:name]; };
        _info.chooseLogo = ^{
            SGRArtistLogoBinding *opener = weak;
            if (!opener || !current()) return;
            NSUInteger choice = opener->_choice;
            SGRFetchLogoSnapshot(uri, NO, ^(SGArtistLogoEdit *edit, UIImage *unused) {
                SGRArtistLogoBinding *me = weak;
                if (!me || choice != me->_choice || !current() || edit.superseded) return;
                if (!edit) { me->_choice++; [me storeUnavailable]; }
                me->_choose(uri, name, edit, current);
            });
        };
    }
    [self loadIfNeeded];
}

- (void)fanartChanged:(NSNotification *)note {
    if (_source == LogoCustom || _source == LogoApple) return;
    if (_source == LogoFanart || _source == LogoBundled) [self showName];
    [self changed];
}

- (void)changed {
    _choice++;
    if (_source == LogoCustom) [self showName];
    _state = LogoDirty;
    [self loadIfNeeded];
}

- (void)storeUnavailable {
    _state = LogoSettled;
    if (_source != LogoName) [self showName];
}

- (void)loadIfNeeded {
    if (_state != LogoDirty || !_confirmed || !_current(_uri, _name)) return;
    _state = LogoLoading;
    NSUInteger ticket = _ticket, choice = _choice;
    NSString *uri = _uri, *name = _name;
    __weak typeof(self) weak = self;
    BOOL (^accept)(SGArtistLogoEdit *) = ^BOOL(SGArtistLogoEdit *edit) {
        SGRArtistLogoBinding *me = weak;
        if (!me || choice != me->_choice) return NO;
        if (![me currentTicket:ticket uri:uri name:name]) {
            if (ticket == me->_ticket) me->_state = LogoDirty;
            return NO;
        }
        if (edit.superseded) { [me changed]; return NO; }
        return YES;
    };
    SGRFetchLogoSnapshot(uri, SGFlag(SGKeyFanartLogos, YES), ^(SGArtistLogoEdit *edit, UIImage *mark) {
        if (!accept(edit)) return;
        SGRArtistLogoBinding *me = weak;
        if (!edit) { [me storeUnavailable]; return; }
        void (^apply)(UIImage *, BOOL, LogoSource) = ^(UIImage *logo, BOOL definitive, LogoSource source) {
            if (!accept(edit)) return;
            SGRArtistLogoBinding *bound = weak;
            bound->_state = LogoSettled;
            if (!logo) {
                if (definitive || (bound->_source != LogoApple && bound->_source != LogoFanart)) [bound showFallback:mark];
            } else if (edit.revisionID) {
                bound->_source = LogoCustom;
                SGArtistLogoAdjustments adjustments = edit.adjustments;
                CGRect ink = edit.trimRect;
                NSDictionary *record = SGArtworkRecord(SGArtworkArtistLogo, uri);
                if (record) {
                    SGArtworkDesign design = SGArtworkReadDesign(record);
                    adjustments.scale = design.scale;
                    logo = SGArtworkRenderLogo(logo, design, &ink, &adjustments, SGRAccent(), 0);
                }
                [bound->_info showTitleImage:logo trimRect:ink adjustments:adjustments];
            } else {
                bound->_source = source;
                [bound->_info showTitleImage:logo];
            }
        };
        if (edit.revisionID) {
            SGArtistLogoRead(edit, ^(UIImage *image, NSError *why) { apply(image, YES, LogoCustom); });
            return;
        }
        if (me->_source == LogoCustom) [me showName];
        // A local mark can appear immediately while the catalogs load.
        if (mark && me->_source == LogoName) [me showFallback:mark];
        void (^fallback)(BOOL) = ^(BOOL appleDefinitive) {
            SGFanartLogo(uri, ^(UIImage *image, BOOL definitive) {
                // Only clear an existing logo when both sources ruled it out.
                apply(image, appleDefinitive && definitive, LogoFanart);
            });
        };
        if (!SGEnabled(SGRKeyArtistLogo)) { fallback(YES); return; }
        SGMotionArtistLogoLookup(name, UIScreen.mainScreen.bounds.size.width * UIScreen.mainScreen.scale,
            ^(UIImage *logo, BOOL definitive) {
                if (!accept(edit)) return;
                SGRArtistLogoBinding *bound = weak;
                // A temporary catalog failure must not strand a new page on
                // text alone, or displace an Apple logo we already have.
                if (logo || (!definitive && bound && bound->_source == LogoApple)) {
                    apply(logo, definitive, LogoApple);
                } else {
                    fallback(definitive);
                }
            });
    });
}
@end
