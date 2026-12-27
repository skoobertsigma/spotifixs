#import "SGMarks.h"
#import <WebKit/WebKit.h>

// Reject active content before passing a static, self-contained SVG image
// to an isolated WebKit renderer. Only the resulting RGBA pixels are saved.
@interface SGMarkSVG : NSObject <NSXMLParserDelegate>
@property (nonatomic) NSUInteger nodes, depth;
@property (nonatomic, strong) WKWebView *renderer;
@property (nonatomic, copy) void (^reply)(UIImage *);
@end

@implementation SGMarkSVG
- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)element namespaceURI:(NSString *)ns
    qualifiedName:(NSString *)qualified attributes:(NSDictionary<NSString *,NSString *> *)attributes {
    NSArray *shapes = @[@"svg",@"g",@"path",@"rect",@"circle",@"ellipse",@"polygon",@"polyline",@"line",
        @"title",@"desc",@"defs",@"linearGradient",@"radialGradient",@"stop",@"clipPath"];
    if ((!_nodes && ![element isEqual:@"svg"]) || ![shapes containsObject:element] ||
        ++_nodes > 2000 || ++_depth > 40) { [parser abortParsing]; return; }
    for (NSString *key in attributes) {
        NSString *attr = key.lowercaseString, *v = attributes[key].lowercaseString;
        if ([attr hasPrefix:@"on"] || [attr containsString:@"href"] || [attr isEqual:@"base"] ||
            [attr hasSuffix:@":base"] || [v containsString:@"url"] || [v containsString:@"@"] ||
            [v containsString:@"\\"] || [v containsString:@"/*"] || [v containsString:@"javascript:"]) {
            [parser abortParsing]; return;
        }
    }
}
- (void)parser:(NSXMLParser *)parser didEndElement:(NSString *)element namespaceURI:(NSString *)ns qualifiedName:(NSString *)q {
    _depth--;
}
- (void)parser:(NSXMLParser *)parser foundProcessingInstructionWithTarget:(NSString *)target data:(NSString *)data {
    [parser abortParsing];
}
- (void)finish:(UIImage *)image {
    if (!_reply) return;
    void (^reply)(UIImage *) = _reply;
    _reply = nil; _renderer = nil;
    dispatch_async(SGMarkQueue(), ^{ reply(image); });
}
- (void)render:(NSData *)data {
    WKWebViewConfiguration *configuration = [WKWebViewConfiguration new];
    configuration.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
    _renderer = [[WKWebView alloc] initWithFrame:CGRectMake(0,0,1,1) configuration:configuration];
    NSString *script = @"const img = new Image(); img.src = 'data:image/svg+xml;base64,'+encoded;"
        "await img.decode(); const w=img.naturalWidth, h=img.naturalHeight;"
        "if(!w || !h || w>16384 || h>16384) return null;"
        "const canvas=document.createElement('canvas'), ratio=1024/Math.max(w,h);"
        "canvas.width=Math.round(w*ratio); canvas.height=Math.round(h*ratio);"
        "canvas.getContext('2d').drawImage(img,0,0,canvas.width,canvas.height);"
        "return canvas.toDataURL('image/png').split(',')[1];";
    [_renderer callAsyncJavaScript:script arguments:@{@"encoded":[data base64EncodedStringWithOptions:0]} inFrame:nil
        inContentWorld:WKContentWorld.defaultClientWorld completionHandler:^(id value, NSError *error) {
            if (![value isKindOfClass:NSString.class]) { [self finish:nil]; return; }
            dispatch_async(SGMarkQueue(), ^{
                UIImage *image = SGMarkDecode([[NSData alloc] initWithBase64EncodedString:value options:0], NO, NULL);
                dispatch_async(dispatch_get_main_queue(), ^{ [self finish:image]; });
            });
        }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 6*NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [self finish:nil]; });
}
@end

void SGMarkReadUpload(NSData *data, void (^done)(UIImage *)) {
    if (data.length >= 8 && !memcmp(data.bytes,"\x89PNG\r\n\x1a\n",8)) { done(SGMarkDecode(data,NO,NULL)); return; }
    if (!data.length || data.length > 512*1024) { done(nil); return; }
    NSString *source = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!source || ![source containsString:@"<svg"] || [source containsString:@"<!DOCTYPE"] ||
        [source containsString:@"<!ENTITY"] || [source rangeOfString:@"\0"].length) { done(nil); return; }
    SGMarkSVG *svg = [SGMarkSVG new];
    NSXMLParser *parser = [[NSXMLParser alloc] initWithData:data];
    parser.shouldResolveExternalEntities = NO;
    parser.delegate = svg;
    if (![parser parse] || !svg.nodes || svg.depth) { done(nil); return; }
    svg.reply = done;
    dispatch_async(dispatch_get_main_queue(), ^{ [svg render:data]; });
}
