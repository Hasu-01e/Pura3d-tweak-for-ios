#import "P3DHooks.h"
#import "P3DCompat.h"
#import "P3DPrefs.h"
#import "P3DSpatialStore.h"
#import "P3DStudioOverlayController.h"
#import "P3DSettingsSheetController.h"
#import "P3DScannerController.h"
#import <objc/message.h>

// =============================================================================
// Pura3D Photos Hooks (com.apple.mobileslideshow / Photos | iOS 7.0 -> iOS 27.2)
// Injects a sleek Pura 90 XMAGE "✦ 3D" pill onto any photo in iOS Photos!
// Supports extracting native PHAsset + hardware Portrait/LiDAR disparity data,
// with automatic visual UIImageView fallback for iOS 7-8 & future iOS 26-27 UI.
// =============================================================================

@interface P3DPhotosBridge : NSObject
@property (nonatomic, weak, nullable) UIViewController *activeViewerVC;
@property (nonatomic, strong, nullable) UIView *floatingDock;
@end

@implementation P3DPhotosBridge

+ (instancetype)shared {
    static P3DPhotosBridge *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[P3DPhotosBridge alloc] init];
    });
    return inst;
}

- (void)attachToPhotoViewer:(UIViewController *)vc {
    if (!vc || !vc.view || ![P3DPrefs shared].enabled || ![P3DPrefs shared].enablePhotos3DViewer) return;
    self.activeViewerVC = vc;

    P3DOnMain(^{
        UIView *host = vc.view;
        const NSInteger kDockTag = 9039102;
        UIView *existing = [host viewWithTag:kDockTag];
        if (existing) {
            [host bringSubviewToFront:existing];
            self.floatingDock = existing;
            return;
        }

        CGFloat w = host.bounds.size.width;
        CGFloat h = host.bounds.size.height;
        CGFloat dockW = 144.0;
        CGFloat dockH = 40.0;

        UIView *dock = P3DMakeGlassView(CGRectMake(w - dockW - 14.0, h - 168.0, dockW, dockH), 20.0);
        dock.tag = kDockTag;
        dock.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleTopMargin;

        UIButton *btn3D = [UIButton buttonWithType:UIButtonTypeSystem];
        btn3D.frame = CGRectMake(4, 4, 88, 32);
        btn3D.layer.cornerRadius = 16.0;
        btn3D.backgroundColor = P3DColorHex(0xFFD166, 0.94);
        [btn3D setTitle:@"✦ 3D Ảnh" forState:UIControlStateNormal];
        [btn3D setTitleColor:P3DColorHex(0x0B0E17, 1.0) forState:UIControlStateNormal];
        btn3D.titleLabel.font = [UIFont boldSystemFontOfSize:12.5];
        [btn3D addTarget:self action:@selector(openCurrentPhotoIn3D) forControlEvents:UIControlEventTouchUpInside];
        [dock addSubview:btn3D];

        UIButton *cfgBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        cfgBtn.frame = CGRectMake(96, 4, 42, 32);
        cfgBtn.layer.cornerRadius = 16.0;
        cfgBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.12];
        [cfgBtn setTitle:@"⚙" forState:UIControlStateNormal];
        [cfgBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        cfgBtn.titleLabel.font = [UIFont boldSystemFontOfSize:15.0];
        [cfgBtn addTarget:self action:@selector(openStudioMenu) forControlEvents:UIControlEventTouchUpInside];
        [dock addSubview:cfgBtn];

        UIPanGestureRecognizer *drag = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleDrag:)];
        [dock addGestureRecognizer:drag];

        [host addSubview:dock];
        self.floatingDock = dock;

        // If Auto-3D highlight is enabled and photo has Pura3D bundle or Portrait Depth, pulse the 3D pill
        if ([P3DPrefs shared].autoActivate3DInPhotos) {
            id asset = [self extractCurrentPHAssetFromVC:vc];
            BOOL has3DData = NO;
            if (asset) {
                @try {
                    NSString *aid = [asset valueForKey:@"localIdentifier"];
                    if (aid && [[P3DSpatialStore shared] recordForPhotoAssetIdentifier:aid]) {
                        has3DData = YES;
                    } else {
                        NSUInteger sub = [[asset valueForKey:@"mediaSubtypes"] unsignedIntegerValue];
                        if ((sub & (1UL << 4)) != 0) { // PHAssetMediaSubtypePhotoDepthEffect
                            has3DData = YES;
                        }
                    }
                } @catch (NSException *ex) { (void)ex; }
            }
            if (has3DData) {
                [btn3D setTitle:@"✦ 3D Sẵn sàng" forState:UIControlStateNormal];
                dock.layer.borderColor = P3DColorHex(0xFFD166, 0.95).CGColor;
                dock.layer.borderWidth = 1.4;
            }
        }
    });
}

- (void)handleDrag:(UIPanGestureRecognizer *)pan {
    UIView *v = pan.view;
    if (!v || !v.superview) return;
    CGPoint d = [pan translationInView:v.superview];
    CGPoint c = CGPointMake(v.center.x + d.x, v.center.y + d.y);
    CGRect b = v.superview.bounds;
    c.x = MAX(v.bounds.size.width * 0.5 + 8, MIN(b.size.width - v.bounds.size.width * 0.5 - 8, c.x));
    c.y = MAX(80, MIN(b.size.height - 96, c.y));
    v.center = c;
    [pan setTranslation:CGPointZero inView:v.superview];
}

/// Safely attempts to pull the active PHAsset from PUOneUpViewController across iOS 9 -> iOS 27.2.
- (id)extractCurrentPHAssetFromVC:(UIViewController *)vc {
    if (!vc) return nil;
    Class phAssetCls = NSClassFromString(@"PHAsset");
    if (!phAssetCls) return nil;

    NSArray<NSString *> *keyPaths = @[
        @"pu_currentAsset",
        @"currentAssetReference.asset",
        @"browsingSession.viewModel.currentAssetReference.asset",
        @"viewModel.currentAssetReference.asset"
    ];
    for (NSString *kp in keyPaths) {
        @try {
            id candidate = [vc valueForKeyPath:kp];
            if (candidate && [candidate isKindOfClass:phAssetCls]) {
                return candidate;
            }
            // Some iOS 16-27 builds wrap PHAsset inside PXDisplayAsset / PUDisplayAsset
            if (candidate && [candidate respondsToSelector:NSSelectorFromString(@"photoLibrary")]) {
                return candidate;
            }
        } @catch (NSException *ex) { (void)ex; }
    }
    return nil;
}

/// Universal visual fallback: finds the largest visible UIImageView inside the photo viewer hierarchy (iOS 7 -> iOS 27.2).
- (void)walkView:(UIView *)v depth:(int)depth bestArea:(CGFloat *)bestArea bestImage:(UIImage * __strong *)bestImg {
    if (!v || v.hidden || v.alpha < 0.05 || depth > 14) return;
    if ([v isKindOfClass:[UIImageView class]]) {
        UIImageView *iv = (UIImageView *)v;
        if (iv.image && iv.bounds.size.width >= 100 && iv.bounds.size.height >= 100) {
            CGFloat area = iv.bounds.size.width * iv.bounds.size.height;
            if (area > *bestArea) {
                *bestArea = area;
                *bestImg = iv.image;
            }
        }
    }
    if (v.layer.contents && v.bounds.size.width >= 150 && v.bounds.size.height >= 150) {
        CFTypeID cid = CFGetTypeID((__bridge CFTypeRef)v.layer.contents);
        if (cid == CGImageGetTypeID()) {
            CGFloat area = v.bounds.size.width * v.bounds.size.height;
            if (area > *bestArea) {
                *bestArea = area;
                *bestImg = [UIImage imageWithCGImage:(__bridge CGImageRef)v.layer.contents];
            }
        }
    }
    for (UIView *sub in v.subviews) {
        [self walkView:sub depth:depth + 1 bestArea:bestArea bestImage:bestImg];
    }
}

- (UIImage *)findLargestDisplayedImageInView:(UIView *)root {
    if (!root) return nil;
    UIImage *bestImg = nil;
    CGFloat bestArea = 0.0;
    [self walkView:root depth:0 bestArea:&bestArea bestImage:&bestImg];
    return bestImg;
}

- (void)openCurrentPhotoIn3D {
    P3DHaptic(1);
    UIViewController *vc = self.activeViewerVC ?: P3DTopViewController();
    if (!vc) return;

    // 1. Prefer real PHAsset raw data (enables Tier 1 Hardware Portrait/LiDAR Depth extraction!)
    id phAsset = [self extractCurrentPHAssetFromVC:vc];
    Class imgMgrCls = NSClassFromString(@"PHImageManager");
    Class reqOptCls = NSClassFromString(@"PHImageRequestOptions");
    if (phAsset && imgMgrCls && reqOptCls && P3DIsAtLeastIOS(8.0)) {
        NSString *assetID = nil;
        @try { assetID = [phAsset valueForKey:@"localIdentifier"]; } @catch (NSException *ex) { (void)ex; }

        // If already cached in Pura3D vault, open immediately!
        if (assetID.length > 0) {
            P3DSpatialRecord *cached = [[P3DSpatialStore shared] recordForPhotoAssetIdentifier:assetID];
            if (cached) {
                P3DStudioOverlayController *studio = [[P3DStudioOverlayController alloc] initWithSpatialRecord:cached];
                [vc presentViewController:studio animated:YES completion:nil];
                return;
            }
        }

        id mgr = ((id (*)(Class, SEL))objc_msgSend)(imgMgrCls, NSSelectorFromString(@"defaultManager"));
        id opts = [[reqOptCls alloc] init];
        [opts setValue:@NO forKey:@"synchronous"];
        [opts setValue:@YES forKey:@"networkAccessAllowed"];

        SEL dataSel = NSSelectorFromString(@"requestImageDataForAsset:options:resultHandler:");
        if (mgr && [mgr respondsToSelector:dataSel]) {
            void (^handler)(NSData *, NSString *, UIImageOrientation, NSDictionary *) =
            ^(NSData *data, NSString *uti, UIImageOrientation orient, NSDictionary *info) {
                UIImage *img = data ? [UIImage imageWithData:data] : nil;
                P3DOnMain(^{
                    if (img) {
                        P3DStudioOverlayController *studio = [[P3DStudioOverlayController alloc] initWithImage:img
                                                                                                  rawImageData:data
                                                                                                secondaryImage:nil
                                                                                          photoAssetIdentifier:assetID];
                        [vc presentViewController:studio animated:YES completion:nil];
                    } else {
                        [self openVisualFallbackFromVC:vc];
                    }
                });
            };
            ((void (*)(id, SEL, id, id, id))objc_msgSend)(mgr, dataSel, phAsset, opts, handler);
            return;
        }
    }

    // 2. Universal fallback (iOS 7-8 or refactored Photos tile views)
    [self openVisualFallbackFromVC:vc];
}

- (void)openVisualFallbackFromVC:(UIViewController *)vc {
    UIImage *img = [self findLargestDisplayedImageInView:vc.view];
    if (!img) {
        // Last-resort snapshot of current photo viewport (excluding our floating pill)
        self.floatingDock.hidden = YES;
        UIGraphicsBeginImageContextWithOptions(vc.view.bounds.size, YES, [UIScreen mainScreen].scale);
        [vc.view drawViewHierarchyInRect:vc.view.bounds afterScreenUpdates:NO];
        img = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        self.floatingDock.hidden = NO;
    }
    if (!img) {
        P3DShowToast(@"Hãy mở toàn màn hình một bức ảnh trước khi bật 3D!");
        return;
    }
    P3DStudioOverlayController *studio = [[P3DStudioOverlayController alloc] initWithImage:img
                                                                              rawImageData:nil
                                                                            secondaryImage:nil
                                                                      photoAssetIdentifier:nil];
    [vc presentViewController:studio animated:YES completion:nil];
}

- (void)openStudioMenu {
    P3DHaptic(0);
    UIViewController *vc = self.activeViewerVC ?: P3DTopViewController();
    if (!vc) return;
    P3DSettingsSheetController *settings = [[P3DSettingsSheetController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:settings];
    [vc presentViewController:nav animated:YES completion:nil];
}

@end

// Runtime hooks across Photos app generations (iOS 7 -> iOS 27.2 beta 2)
static IMP orig_PUOneUp_viewDidAppear = NULL;
static void hook_PUOneUp_viewDidAppear(UIViewController *self, SEL _cmd, BOOL animated) {
    if (orig_PUOneUp_viewDidAppear) {
        ((void (*)(id, SEL, BOOL))orig_PUOneUp_viewDidAppear)(self, _cmd, animated);
    }
    @try {
        [[P3DPhotosBridge shared] attachToPhotoViewer:self];
    } @catch (NSException *ex) { (void)ex; }
}

static IMP orig_PLBrowser_viewDidAppear = NULL;
static void hook_PLBrowser_viewDidAppear(UIViewController *self, SEL _cmd, BOOL animated) {
    if (orig_PLBrowser_viewDidAppear) {
        ((void (*)(id, SEL, BOOL))orig_PLBrowser_viewDidAppear)(self, _cmd, animated);
    }
    @try {
        [[P3DPhotosBridge shared] attachToPhotoViewer:self];
    } @catch (NSException *ex) { (void)ex; }
}

void P3DInitPhotosHooks(void) {
    if (!P3DIsPhotosProcess()) return;

    // iOS 9 -> iOS 27.2 One-Up Photo Viewer
    Class oneUpCls = NSClassFromString(@"PUOneUpViewController");
    if (oneUpCls) {
        P3DHookMessageEx(oneUpCls, @selector(viewDidAppear:), (IMP)hook_PUOneUp_viewDidAppear, &orig_PUOneUp_viewDidAppear);
    }

    // iOS 7 -> iOS 8 Legacy Photo Browser
    Class legacyCls = NSClassFromString(@"PLPhotoBrowserController");
    if (legacyCls) {
        P3DHookMessageEx(legacyCls, @selector(viewDidAppear:), (IMP)hook_PLBrowser_viewDidAppear, &orig_PLBrowser_viewDidAppear);
    }
}
