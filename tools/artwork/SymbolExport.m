#import <UIKit/UIKit.h>
@interface SymbolExport : UIResponder <UIApplicationDelegate, UIWindowSceneDelegate>
@property(nonatomic, strong) UIWindow *window;
@end
@implementation SymbolExport
- (UISceneConfiguration *)application:(UIApplication *)a
    configurationForConnectingSceneSession:(UISceneSession *)s
                                   options:(UISceneConnectionOptions *)o {
    UISceneConfiguration *c = [[UISceneConfiguration alloc] initWithName:nil sessionRole:s.role];
    c.delegateClass = [SymbolExport class];
    return c;
}
- (void)scene:(UIScene *)scene
    willConnectToSession:(UISceneSession *)s
                 options:(UISceneConnectionOptions *)o {
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    NSString *path = [NSBundle.mainBundle pathForResource:@"names" ofType:@"txt"];
    NSString *list = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    for (NSString *name in [list componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        if (!name.length)
            continue;
        NSArray<NSString *> *parts = [name componentsSeparatedByString:@"@"];
        UIImageSymbolWeight weight = UIImageSymbolWeightRegular;
        if (parts.count >= 2) {
            NSDictionary *weights = @{@"regular": @(UIImageSymbolWeightRegular),
                                      @"thin": @(UIImageSymbolWeightThin),
                                      @"light": @(UIImageSymbolWeightLight),
                                      @"medium": @(UIImageSymbolWeightMedium),
                                      @"semibold": @(UIImageSymbolWeightSemibold),
                                      @"bold": @(UIImageSymbolWeightBold)};
            if (!weights[parts[1]])
                continue;
            weight = [weights[parts[1]] integerValue];
        }
        UIImageSymbolScale scale = UIImageSymbolScaleDefault;
        if (parts.count >= 3) {
            NSDictionary *scales = @{@"small": @(UIImageSymbolScaleSmall),
                                     @"medium": @(UIImageSymbolScaleMedium),
                                     @"large": @(UIImageSymbolScaleLarge)};
            if (!scales[parts[2]])
                continue;
            scale = [scales[parts[2]] integerValue];
        }
        CGFloat pointSize = parts.count == 4 ? [parts[3] doubleValue] : 80;
        for (NSString *mode in @[ @"auto", @"mono", @"hierarchy", @"color", @"colorLight" ])
            @autoreleasepool {
                BOOL light = [mode isEqual:@"colorLight"];
                UITraitCollection *traits = [UITraitCollection
                    traitCollectionWithUserInterfaceStyle:light ? UIUserInterfaceStyleLight
                                                                : UIUserInterfaceStyleDark];
                [traits performAsCurrentTraitCollection:^{
                  UIImageSymbolConfiguration *config =
                      [UIImageSymbolConfiguration configurationWithPointSize:pointSize
                                                                      weight:weight scale:scale];
                  if ([mode isEqual:@"mono"])
                      config = [config
                          configurationByApplyingConfiguration:[UIImageSymbolConfiguration
                                                                   configurationPreferringMonochrome]];
                  if ([mode isEqual:@"hierarchy"])
                      config = [config configurationByApplyingConfiguration:
                                           [UIImageSymbolConfiguration
                                               configurationWithHierarchicalColor:UIColor.whiteColor]];
                  if ([mode hasPrefix:@"color"])
                      config = [config
                          configurationByApplyingConfiguration:[UIImageSymbolConfiguration
                                                                   configurationPreferringMulticolor]];
                  UIImage *image = [UIImage systemImageNamed:parts.firstObject withConfiguration:config];
                  if (!image)
                      return;
                  UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat];
                  f.scale = 2;
                  f.opaque = NO;
                  UIGraphicsImageRenderer *render = [[UIGraphicsImageRenderer alloc] initWithSize:image.size
                                                                                           format:f];
                  UIImageView *v = [[UIImageView alloc] initWithImage:image];

                  v.tintColor = light ? UIColor.blackColor : UIColor.whiteColor;
                  v.contentScaleFactor = 2;
                  v.overrideUserInterfaceStyle = light ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark;
                  [v layoutIfNeeded];
                  UIImage *glyph = [render imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
                    [v.layer renderInContext:ctx.CGContext];
                  }];
                  // Trim only transparent symbol margins so Qt can fit the artwork by its ink bounds.
                  CGImageRef cg = glyph.CGImage;
                  size_t w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
                  unsigned char *alpha = calloc(w * h, 1);
                  CGContextRef ctx =
                      CGBitmapContextCreate(alpha, w, h, 8, w, NULL, (CGBitmapInfo)kCGImageAlphaOnly);
                  CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cg);
                  int l = w, t = h, r = 0, b = 0;
                  for (int y = 0; y < h; y++)
                      for (int x = 0; x < w; x++)
                          if (alpha[y * w + x]) {
                              l = MIN(l, x);
                              r = MAX(r, x);
                              t = MIN(t, y);
                              b = MAX(b, y);
                          }
                  CGContextRelease(ctx);
                  free(alpha);
                  if (r <= l || b <= t)
                      return;
                  CGImageRef ink = CGImageCreateWithImageInRect(cg, CGRectMake(l, t, r - l + 1, b - t + 1));
                  glyph = [UIImage imageWithCGImage:ink];
                  CGImageRelease(ink);
                  [UIImagePNGRepresentation(glyph)
                      writeToFile:[NSTemporaryDirectory()
                                      stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%@.png",
                                                                                                mode, name]]
                       atomically:YES];
                }];
            }
    }
    [@"ready" writeToFile:[NSTemporaryDirectory() stringByAppendingPathComponent:@"complete"]
               atomically:YES
                 encoding:NSUTF8StringEncoding
                    error:nil];
}
@end
int main(int argc, char **argv) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(SymbolExport.class));
    }
}
