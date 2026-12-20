#import "P3DHooks.h"
#import "P3DCompat.h"
#import "P3DPrefs.h"
#import "P3DDepthEngine.h"
#import "P3DSpatialStore.h"
#import "P3DStudioOverlayController.h"
#import "P3DSettingsSheetController.h"
#import "P3DScannerController.h"
#import <objc/message.h>

// =============================================================================
// Pura3D Camera Controller (com.apple.camera | iOS 7.0 -> iOS 27.2 beta 2)
// Injects Pura 90 XMAGE Floating Pill: [ ✦ 3D Dynamic | ⬡ 3D Scan | ⚙ ]
// Automatically intercepts new captures while 3D Dynamic is armed, extracts
// hardware disparity or synthesizes depth, and pops an instant 3D preview pill!
// =============================================================================

@interface P3DCameraBridge : NSObject
@property (nonatomic, assign) BOOL dynamic3DArmed;
@property (nonatomic, strong, nullable) UIView *capsuleView;
@property (nonatomic, strong, nullable) UIButton *dynamicBtn;
@property (nonatomic, strong, nullable) UIView *armedBanner;
@property (nonatomic, strong, nullable) UIButton *previewChip;
@property (nonatomic, strong, nullable) P3DSpatialRecord *latestCapturedRecord;
@property (nonatomic, copy, nullable) NSString *lastProcessedAssetID;
@property (nonatomic, assign) BOOL observingPhotoLib;
@end

@implementation P3DCameraBridge

+ (instancetype)shared {
    static P3DCameraBridge *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[P3DCameraBridge alloc] init];
    });
    return inst;
}

- (void)attachHUDToView:(UIView *)hostView {
    if (!hostView || ![P3DPrefs shared].enabled || ![P3DPrefs shared].enableCameraMode) return;
    P3DOnMain(^{
        if (self.capsuleView && self.capsuleView.superview == hostView) {
            [hostView bringSubviewToFront:self.capsuleView];
            return;
        }
        [self.capsuleView removeFromSuperview];
        [self.armedBanner removeFromSuperview];

        CGFloat w = hostView.bounds.size.width;
        CGFloat pillW = 248.0;
        CGFloat pillH = 40.0;
        CGFloat topY = P3DIsAtLeastIOS(11.0) ? 58.0 : 28.0;

        UIView *capsule = P3DMakeGlassView(CGRectMake((w - pillW) * 0.5, topY, pillW, pillH), 20.0);
        capsule.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleBottomMargin;
        capsule.tag = 9039001;

        UIButton *dynBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        dynBtn.frame = CGRectMake(6, 4, 108, 32);
        dynBtn.layer.cornerRadius = 16.0;
        dynBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12.0];
        [dynBtn setTitle:@"✦ 3D Dynamic" forState:UIControlStateNormal];
        [dynBtn addTarget:self action:@selector(toggle3DDynamic) forControlEvents:UIControlEventTouchUpInside];
        [capsule addSubview:dynBtn];
        self.dynamicBtn = dynBtn;

        UIButton *scanBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        scanBtn.frame = CGRectMake(118, 4, 84, 32);
        scanBtn.layer.cornerRadius = 16.0;
        scanBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.12];
        scanBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12.0];
        [scanBtn setTitle:@"⬡ 3D Scan" forState:UIControlStateNormal];
        [scanBtn setTitleColor:P3DColorHex(0x6CE5FF, 1.0) forState:UIControlStateNormal];
        [scanBtn addTarget:self action:@selector(open3DScanner) forControlEvents:UIControlEventTouchUpInside];
        [capsule addSubview:scanBtn];

        UIButton *cfgBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        cfgBtn.frame = CGRectMake(206, 4, 36, 32);
        cfgBtn.layer.cornerRadius = 16.0;
        cfgBtn.titleLabel.font = [UIFont boldSystemFontOfSize:15.0];
        [cfgBtn setTitle:@"⚙" forState:UIControlStateNormal];
        [cfgBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        [cfgBtn addTarget:self action:@selector(openSettings) forControlEvents:UIControlEventTouchUpInside];
        [capsule addSubview:cfgBtn];

        // Allow dragging capsule anywhere along viewfinder so it never blocks native iOS Camera buttons
        UIPanGestureRecognizer *drag = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleCapsuleDrag:)];
        [capsule addGestureRecognizer:drag];

        [hostView addSubview:capsule];
        self.capsuleView = capsule;

        // Subtle XMAGE active badge directly below capsule when armed
        UIView *banner = P3DMakeGlassView(CGRectMake((w - 190) * 0.5, topY + 46, 190, 24), 12.0);
        banner.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleBottomMargin;
        banner.userInteractionEnabled = NO;
        banner.alpha = 0.0;
        UILabel *bl = [[UILabel alloc] initWithFrame:banner.bounds];
        bl.text = @"XMAGE 3D · Đang sẵn sàng chụp";
        bl.textColor = P3DColorHex(0xFFD166, 1.0);
        bl.font = [UIFont boldSystemFontOfSize:10.5];
        bl.textAlignment = NSTextAlignmentCenter;
        [banner addSubview:bl];
        [hostView addSubview:banner];
        self.armedBanner = banner;

        [self refreshCapsuleVisuals];
        [self ensurePhotoLibraryObserver];
    });
}

- (void)handleCapsuleDrag:(UIPanGestureRecognizer *)pan {
    UIView *v = pan.view;
    if (!v || !v.superview) return;
    CGPoint delta = [pan translationInView:v.superview];
    CGPoint next = CGPointMake(v.center.x + delta.x, v.center.y + delta.y);
    CGRect b = v.superview.bounds;
    next.x = MAX(v.bounds.size.width * 0.5 + 8, MIN(b.size.width - v.bounds.size.width * 0.5 - 8, next.x));
    next.y = MAX(48, MIN(b.size.height - 140, next.y));
    v.center = next;
    [pan setTranslation:CGPointZero inView:v.superview];
    if (self.armedBanner) {
        self.armedBanner.center = CGPointMake(next.x, next.y + 34.0);
    }
}

- (void)refreshCapsuleVisuals {
    if (!self.dynamicBtn) return;
    if (self.dynamic3DArmed) {
        self.dynamicBtn.backgroundColor = P3DColorHex(0xFFD166, 0.94);
        [self.dynamicBtn setTitleColor:P3DColorHex(0x0B0E17, 1.0) forState:UIControlStateNormal];
        [self.dynamicBtn setTitle:@"✦ 3D ON" forState:UIControlStateNormal];
        self.armedBanner.alpha = 1.0;
    } else {
        self.dynamicBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.12];
        [self.dynamicBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        [self.dynamicBtn setTitle:@"✦ 3D Dynamic" forState:UIControlStateNormal];
        self.armedBanner.alpha = 0.0;
    }
}

- (void)toggle3DDynamic {
    P3DHaptic(1);
    self.dynamic3DArmed = !self.dynamic3DArmed;
    [self refreshCapsuleVisuals];
    P3DShowToast(self.dynamic3DArmed
                 ? @"✦ Đã bật chụp 3D Dynamic (Pura 90) — Chụp ảnh bất kỳ để tạo chiều sâu 3D!"
                 : @"Đã tắt chế độ chụp 3D Dynamic.");
}

- (void)open3DScanner {
    P3DHaptic(1);
    UIViewController *top = P3DTopViewController();
    if (!top) return;
    P3DScannerController *scanner = [[P3DScannerController alloc] init];
    [top presentViewController:scanner animated:YES completion:nil];
}

- (void)openSettings {
    P3DHaptic(0);
    UIViewController *top = P3DTopViewController();
    if (!top) return;
    P3DSettingsSheetController *vc = [[P3DSettingsSheetController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    [top presentViewController:nav animated:YES completion:nil];
}

- (void)ensurePhotoLibraryObserver {
    if (self.observingPhotoLib || !P3DIsAtLeastIOS(8.0)) return;
    Class phLibCls = NSClassFromString(@"PHPhotoLibrary");
    if (!phLibCls) return;
    id lib = ((id (*)(Class, SEL))objc_msgSend)(phLibCls, NSSelectorFromString(@"sharedPhotoLibrary"));
    SEL regSel = NSSelectorFromString(@"registerChangeObserver:");
    if (lib && [lib respondsToSelector:regSel]) {
        ((void (*)(id, SEL, id))objc_msgSend)(lib, regSel, self);
        self.observingPhotoLib = YES;
    }
}

/// PHPhotoLibraryChangeObserver callback: triggers right when Camera finishes writing a new photo!
- (void)photoLibraryDidChange:(id)changeInstance {
    if (!self.dynamic3DArmed || ![P3DPrefs shared].enabled) return;
    Class assetCls = NSClassFromString(@"PHAsset");
    Class optCls = NSClassFromString(@"PHFetchOptions");
    Class imgMgrCls = NSClassFromString(@"PHImageManager");
    if (!assetCls || !optCls || !imgMgrCls) return;

    id opts = [[optCls alloc] init];
    [opts setValue:@[[NSSortDescriptor sortDescriptorWithKey:@"creationDate" ascending:NO]] forKey:@"sortDescriptors"];
    if ([opts respondsToSelector:NSSelectorFromString(@"setFetchLimit:")]) {
        [opts setValue:@1 forKey:@"fetchLimit"];
    }

    SEL fetchSel = NSSelectorFromString(@"fetchAssetsWithMediaType:options:");
    if (![assetCls respondsToSelector:fetchSel]) return;
    id fetchRes = ((id (*)(Class, SEL, NSInteger, id))objc_msgSend)(assetCls, fetchSel, 1 /* Image */, opts);
    id latestAsset = (fetchRes && [fetchRes respondsToSelector:@selector(firstObject)])
        ? ((id (*)(id, SEL))objc_msgSend)(fetchRes, @selector(firstObject)) : nil;
    if (!latestAsset) return;

    NSString *localID = [latestAsset valueForKey:@"localIdentifier"];
    NSDate *creationDate = [latestAsset valueForKey:@"creationDate"];
    if (!localID || [localID isEqualToString:self.lastProcessedAssetID]) return;
    if (creationDate && fabs([creationDate timeIntervalSinceNow]) > 15.0) return;

    self.lastProcessedAssetID = localID;
    [self processNewlyCapturedPHAsset:latestAsset localIdentifier:localID];
}

- (void)processNewlyCapturedPHAsset:(id)asset localIdentifier:(NSString *)assetID {
    Class imgMgrCls = NSClassFromString(@"PHImageManager");
    Class reqOptCls = NSClassFromString(@"PHImageRequestOptions");
    if (!imgMgrCls || !reqOptCls) return;

    id mgr = ((id (*)(Class, SEL))objc_msgSend)(imgMgrCls, NSSelectorFromString(@"defaultManager"));
    id reqOpts = [[reqOptCls alloc] init];
    [reqOpts setValue:@NO forKey:@"synchronous"];
    [reqOpts setValue:@YES forKey:@"networkAccessAllowed"];

    SEL dataSel = NSSelectorFromString(@"requestImageDataForAsset:options:resultHandler:");
    if ([mgr respondsToSelector:dataSel]) {
        void (^handler)(NSData *, NSString *, UIImageOrientation, NSDictionary *) =
        ^(NSData *data, NSString *uti, UIImageOrientation orient, NSDictionary *info) {
            if (!data) return;
            UIImage *img = [UIImage imageWithData:data];
            if (!img) return;
            [[P3DDepthEngine shared] computeDepthForImage:img rawImageData:data secondaryImage:nil completion:^(P3DDepthResult *result) {
                if (!result) return;
                P3DSpatialRecord *rec = [[P3DSpatialStore shared] saveSpatialPhoto:result.normalizedImage
                                                                          depthMap:result.depthImage
                                                                  depthSourceLabel:result.sourceLabel
                                                              photoAssetIdentifier:assetID];
                if (rec) {
                    self.latestCapturedRecord = rec;
                    [self showInstant3DPreviewChipForRecord:rec];
                }
            }];
        };
        ((void (*)(id, SEL, id, id, id))objc_msgSend)(mgr, dataSel, asset, reqOpts, handler);
    }
}

- (void)showInstant3DPreviewChipForRecord:(P3DSpatialRecord *)rec {
    P3DOnMain(^{
        UIView *host = self.capsuleView.superview ?: P3DKeyWindow();
        if (!host) return;
        [self.previewChip removeFromSuperview];

        UIButton *chip = [UIButton buttonWithType:UIButtonTypeSystem];
        chip.frame = CGRectMake(host.bounds.size.width - 154, host.bounds.size.height - 235, 140, 42);
        chip.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleTopMargin;
        chip.backgroundColor = P3DColorHex(0xFFD166, 0.95);
        chip.layer.cornerRadius = 21.0;
        chip.layer.shadowColor = [UIColor blackColor].CGColor;
        chip.layer.shadowOpacity = 0.4;
        chip.layer.shadowRadius = 8.0;
        [chip setTitle:@"✦ Xem ảnh 3D ➔" forState:UIControlStateNormal];
        [chip setTitleColor:P3DColorHex(0x0B0E17, 1.0) forState:UIControlStateNormal];
        chip.titleLabel.font = [UIFont boldSystemFontOfSize:12.5];
        [chip addTarget:self action:@selector(openLatestCaptured3D) forControlEvents:UIControlEventTouchUpInside];
        [host addSubview:chip];
        self.previewChip = chip;

        P3DHaptic(1);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (self.previewChip == chip) {
                [UIView animateWithDuration:0.3 animations:^{ chip.alpha = 0.0; } completion:^(BOOL f) { [chip removeFromSuperview]; }];
            }
        });
    });
}

- (void)openLatestCaptured3D {
    if (!self.latestCapturedRecord) return;
    P3DHaptic(0);
    UIViewController *top = P3DTopViewController();
    if (!top) return;
    P3DStudioOverlayController *studio = [[P3DStudioOverlayController alloc] initWithSpatialRecord:self.latestCapturedRecord];
    [top presentViewController:studio animated:YES completion:nil];
}

@end

// Runtime hooks across Camera generations (iOS 7 -> iOS 27.2 beta 2)
static IMP orig_CAMViewfinder_viewDidAppear = NULL;
static void hook_CAMViewfinder_viewDidAppear(UIViewController *self, SEL _cmd, BOOL animated) {
    if (orig_CAMViewfinder_viewDidAppear) {
        ((void (*)(id, SEL, BOOL))orig_CAMViewfinder_viewDidAppear)(self, _cmd, animated);
    }
    @try {
        [[P3DCameraBridge shared] attachHUDToView:self.view];
    } @catch (NSException *ex) { (void)ex; }
}

static IMP orig_PLCameraView_didMoveToWindow = NULL;
static void hook_PLCameraView_didMoveToWindow(UIView *self, SEL _cmd) {
    if (orig_PLCameraView_didMoveToWindow) {
        ((void (*)(id, SEL))orig_PLCameraView_didMoveToWindow)(self, _cmd);
    }
    @try {
        if (self.window) {
            [[P3DCameraBridge shared] attachHUDToView:self];
        }
    } @catch (NSException *ex) { (void)ex; }
}

void P3DInitCameraHooks(void) {
    if (!P3DIsCameraProcess()) return;

    // iOS 9 -> iOS 27.2 Camera Viewfinder Controller
    Class vfCls = NSClassFromString(@"CAMViewfinderViewController");
    if (vfCls) {
        P3DHookMessageEx(vfCls, @selector(viewDidAppear:), (IMP)hook_CAMViewfinder_viewDidAppear, &orig_CAMViewfinder_viewDidAppear);
        return;
    }

    // iOS 7 -> iOS 8 Legacy Camera View fallback
    Class legacyCam = NSClassFromString(@"CAMCameraView") ?: NSClassFromString(@"PLCameraView");
    if (legacyCam) {
        P3DHookMessageEx(legacyCam, @selector(didMoveToWindow), (IMP)hook_PLCameraView_didMoveToWindow, &orig_PLCameraView_didMoveToWindow);
    }
}
