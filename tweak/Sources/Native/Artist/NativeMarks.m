#import "Artist.h"
#import "Shared/AnimatedArtwork/SGMarkContrast.h"
#import "Settings/SGModPage.h"
#import "Native/Appearance/Appearance.h"
#import "Core/SGCore.h"
#import "Shared/AnimatedArtwork/SGMarks.h"
#import "Shared/AnimatedArtwork/SGFanart.h"
#import "Shared/ArtistProfile/SGArtistIdentity.h"
#import "Shared/ArtworkManager/SGArtworkStudio.h"
#import <objc/runtime.h>

// A sibling of Spotify's title. Do not insert, hide or resize arranged
// subviews of its header stack. The original label remains the VoiceOver target.
@interface SGNativeMark : UIView
@property (nonatomic, weak) UILabel *label;
@property (nonatomic, strong) UIImageView *pixels;
@property (nonatomic, strong) CALayer *blank;
@property (nonatomic, copy) NSString *uri, *name;
@property (nonatomic) NSUInteger generation;
@property (nonatomic) SGArtistLogoAdjustments style;
@end
@implementation SGNativeMark
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.isAccessibilityElement = NO;
    _pixels = [UIImageView new];
    _pixels.contentMode = UIViewContentModeScaleAspectFit;
    _pixels.accessibilityElementsHidden = YES;
    [self addSubview:_pixels];
    _blank = [CALayer layer];
    [self addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(hold:)]];
    UITapGestureRecognizer *click = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(open)];
    click.buttonMaskRequired = UIEventButtonMaskSecondary;
    [self addGestureRecognizer:click];
    for (NSString *key in @[SGMarkChanged,SGArtistLogosDidChangeNotification,SGFanartKeyDidChange])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(changed:) name:key object:nil];
    return self;
}
- (void)hold:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan) [self open];
}
- (BOOL)live:(NSUInteger)generation {
    return generation == _generation && self.window && [_name isEqual:_label.text] &&
        [_label isDescendantOfView:self.superview] && [_uri isEqual:SGArtistIdentity(self.superview)];
}
- (void)open {
    NSUInteger generation = _generation;
    NSString *uri = _uri;
    dispatch_async(SGMarkQueue(), ^{
        SGArtistLogoEdit *edit = [SGArtistLogoEdit beginForArtist:uri error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![self live:generation] || edit.superseded) return;
            UIResponder *owner = self;
            while (owner && ![owner isKindOfClass:UIViewController.class]) owner = owner.nextResponder;
            if (owner && ![(UIViewController *)owner presentedViewController]) SGMarkShowGallery((id)owner,edit,self.name);
        });
    });
}
- (void)changed:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!note.object || [note.object isEqual:self.uri]) [self reload];
    });
}
- (void)restore {
    if (_label.layer.mask == _blank) _label.layer.mask = nil;
    _pixels.image = nil;
}
- (void)place {
    CGRect slot = [_label convertRect:_label.bounds toView:self.superview];
    if (CGRectIsEmpty(slot)) { self.frame = CGRectZero; return; }
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat width = MIN(self.superview.bounds.size.width-32, MAX(slot.size.width, self.superview.bounds.size.width*.75));
    CGFloat height = MAX(44,slot.size.height);
    CGFloat left = rtl ? CGRectGetMaxX(slot)-width : slot.origin.x;
    self.frame = CGRectMake(left,CGRectGetMidY(slot)-height/2,MAX(0,width),height);
    if (!_pixels.image) {
        self.frame = CGRectInset(slot,0,MIN(0,(slot.size.height-44)/2));
        return;
    }
    // Follow the native title foreground as Spotify adapts the header.
    if (_style.tint == SGArtistLogoTintAutomatic) _pixels.tintColor = _label.textColor ?: UIColor.whiteColor;
    CGSize size = _pixels.image.size;
    CGFloat heightLimit = size.width < size.height * 1.35 ? MAX(70,height) : height;
    CGFloat fit = MIN(MAX(0,width)/size.width, heightLimit/size.height) * MIN(1,_style.scale*.83);
    CGFloat w = size.width*fit, h = size.height*fit;
    _pixels.frame = CGRectMake(rtl ? width-w : 0, MIN(height-h,(height-h)/2) + MIN(4,_style.offsetY), w,h);
}
- (void)drawMark:(UIImage *)image style:(SGArtistLogoAdjustments)style {
    if (!image || (_label.layer.mask && _label.layer.mask != _blank)) { [self restore]; return; }
    _style = style;
    BOOL lift = style.tint == SGArtistLogoTintOriginal && style.fitTitle && SGMarkDarkInk(image);
    _pixels.layer.shadowColor = UIColor.whiteColor.CGColor;
    _pixels.layer.shadowOffset = CGSizeZero;
    _pixels.layer.shadowRadius = 1.4;
    _pixels.layer.shadowOpacity = lift ? .84 : 0;
    _pixels.tintColor = style.tint == SGArtistLogoTintAccent ? SGColorRGB(SGAccentRGB()) : UIColor.whiteColor;
    _pixels.image = [image imageWithRenderingMode:style.tint == SGArtistLogoTintOriginal ?
        UIImageRenderingModeAlwaysOriginal : UIImageRenderingModeAlwaysTemplate];
    [self place];
    if (_label.layer.mask == _blank) return;
    _blank.frame = _label.bounds; _blank.backgroundColor = UIColor.blackColor.CGColor;
    _blank.opacity = 0; _label.layer.mask = _blank;
    if (!UIAccessibilityIsReduceMotionEnabled()) {
        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
        fade.duration = .19; fade.fromValue = @1; fade.toValue = @0;
        [_blank addAnimation:fade forKey:@"hide"];
        _pixels.alpha = 0;
        [UIView animateWithDuration:.19 animations:^{ self.pixels.alpha = 1; }];
    }
}
- (void)reload {
    NSUInteger generation = ++_generation;
    if (!SGEnabled(SGMarkLogos) || !self.window) { [self restore]; return; }
    NSString *uri = _uri, *name = _name;
    __weak typeof(self) weak = self;
    dispatch_async(SGMarkQueue(), ^{
        SGArtistLogoEdit *edit = [SGArtistLogoEdit beginForArtist:uri error:nil];
        NSDictionary *pin = SGMarkChoice(uri,edit.revisionID);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![weak live:generation] || edit.superseded) return;
            if (!edit || [pin[@"provider"] isEqual:@"name"]) { [weak restore]; return; }
            if (edit.revisionID && !pin[@"provider"] && ![pin[@"automatic"] boolValue]) {
                SGArtistLogoRead(edit, ^(UIImage *image, NSError *error) {
                    if (![weak live:generation] || edit.superseded) return;
                    SGArtistLogoAdjustments a = edit.adjustments;
                    CGRect ink = edit.trimRect;
                    NSDictionary *record = SGArtworkRecord(SGArtworkArtistLogo,uri);
                    if (image && record) image = SGArtworkRenderLogo(image,SGArtworkReadDesign(record),&ink,&a,SGColorRGB(SGAccentRGB()),0);
                    if (image && a.trim && !CGRectIsEmpty(ink)) {
                        CGSize sz = image.size;
                        CGImageRef crop = CGImageCreateWithImageInRect(image.CGImage,
                            CGRectMake(ink.origin.x*sz.width,ink.origin.y*sz.height,ink.size.width*sz.width,ink.size.height*sz.height));
                        if (crop) { image = [UIImage imageWithCGImage:crop]; CGImageRelease(crop); }
                    }
                    [weak drawMark:image style:a];
                });
                return;
            }
            SGMarkPresent(uri,name,pin,^(NSDictionary *row,BOOL definitive) {
                if ([weak live:generation] && !edit.superseded) [weak drawMark:row[@"image"] style:SGMarkStyle(row)];
            });
        });
    });
}
@end

void SGNativeArtistMark(UIView *header, UIView *title) {
    static char key;
    SGNativeMark *view = objc_getAssociatedObject(header,&key);
    __block UILabel *label;
    if (title && header.window) SGForEachView(title, ^(UIView *node) {
        if (!label && [node isKindOfClass:UILabel.class] && [(UILabel *)node text].length) label = (UILabel *)node;
    });
    NSString *uri = label ? SGArtistIdentity(header) : nil;
    if (view && (!uri || view.label != label || ![view.uri isEqual:uri] || ![view.name isEqual:label.text])) {
        view.generation++;
        [view restore]; [view removeFromSuperview];
        objc_setAssociatedObject(header,&key,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        view = nil;
    }
    if (!uri) return;
    if (!view) {
        view = [[SGNativeMark alloc] initWithFrame:CGRectZero];
        view.uri = uri; view.name = label.text; view.label = label;
        objc_setAssociatedObject(header,&key,view,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [header addSubview:view];
        [view reload];
    }
    [view place];
}
