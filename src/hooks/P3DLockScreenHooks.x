#import "P3DHooks.h"
#import "P3DCompat.h"
#import "P3DPrefs.h"
#import "P3DSpatialStore.h"
#import "P3DParallaxContainerView.h"

// =============================================================================
// Pura3D LockScreen 3D Dynamic Spatial Wallpaper (com.apple.springboard)
// Compatible across ALL SpringBoard LockScreen generations:
//   - iOS 13 -> iOS 27.2 beta 2 : CSCoverSheetViewController
//   - iOS 10 -> iOS 12          : SBDashBoardViewController
//   - iOS 7  -> iOS 9           : SBLockScreenViewController
// Battery-Smart: pauses gyroscope & GPU instantly when screen locks/unlocks/dims!
// =============================================================================

@interface P3DLockScreenManager : NSObject
@property (nonatomic, strong, nullable) P3DParallaxContainerView *wallpaperView;
@property (nonatomic, weak, nullable) UIView *hostLockView;
@property (nonatomic, assign) BOOL lockScreenVisible;
@end

@implementation P3DLockScreenManager

+ (instancetype)shared {
    static P3DLockScreenManager *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[P3DLockScreenManager alloc] init];
    });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(reloadWallpaper)
                                                     name:P3DLockScreenWallpaperChangedNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(reloadWallpaper)
                                                     name:P3DPrefsDidChangeNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(handleScreenSleep)
                                                     name:@"SBScreenDimmedNotification"
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(handleScreenWake)
                                                     name:@"SBScreenUndimmedNotification"
                                                   object:nil];
    }
    return self;
}

- (void)attachToLockScreenView:(UIView *)view {
    if (!view) return;
    self.hostLockView = view;
    self.lockScreenVisible = YES;
    [self reloadWallpaper];
}

- (void)detachOrPause {
    self.lockScreenVisible = NO;
    [self.wallpaperView pauseMotion];
}

- (void)handleScreenSleep {
    [self.wallpaperView pauseMotion];
}

- (void)handleScreenWake {
    if (self.lockScreenVisible && self.wallpaperView && !self.wallpaperView.hidden) {
        if ([self shouldPauseForLowPower]) {
            [self.wallpaperView pauseMotion];
        } else {
            [self.wallpaperView recenterGyroReference];
            [self.wallpaperView startMotion];
        }
    }
}

- (BOOL)shouldPauseForLowPower {
    if (![P3DPrefs shared].lockScreenPauseOnLowPower) return NO;
    if (P3DIsAtLeastIOS(9.0)) {
        NSProcessInfo *pi = [NSProcessInfo processInfo];
        if ([pi respondsToSelector:@selector(isLowPowerModeEnabled)]) {
            return [[pi valueForKey:@"lowPowerModeEnabled"] boolValue];
        }
    }
    return NO;
}

- (void)reloadWallpaper {
    P3DOnMain(^{
        P3DPrefs *p = [P3DPrefs shared];
        if (!p.enabled || !p.enableLockScreen3DWallpaper || !self.hostLockView) {
            [self.wallpaperView pauseMotion];
            [self.wallpaperView removeFromSuperview];
            self.wallpaperView = nil;
            return;
        }

        UIImage *img = nil;
        UIImage *dep = nil;
        BOOL hasWall = [[P3DSpatialStore shared] loadLockScreenWallpaperImage:&img depthMap:&dep];
        if (!hasWall || !img || !dep) {
            [self.wallpaperView pauseMotion];
            [self.wallpaperView removeFromSuperview];
            self.wallpaperView = nil;
            return;
        }

        if (!self.wallpaperView) {
            self.wallpaperView = [[P3DParallaxContainerView alloc] initWithFrame:self.hostLockView.bounds];
            self.wallpaperView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            self.wallpaperView.userInteractionEnabled = NO;
            self.wallpaperView.interactiveTouchEnabled = NO;
            self.wallpaperView.aspectFill = YES;
            self.wallpaperView.motionMode = P3DMotionModeGyro;
        }

        self.wallpaperView.frame = self.hostLockView.bounds;
        [self.wallpaperView applyPrefs:p];
        self.wallpaperView.depthIntensity = p.lockScreenDepthIntensity;
        self.wallpaperView.motionMode = P3DMotionModeGyro;
        [self.wallpaperView loadImage:img depthMap:dep];

        if (self.wallpaperView.superview != self.hostLockView) {
            [self.wallpaperView removeFromSuperview];
            // Place at index 0 directly behind LockScreen clock, widgets, and notifications
            [self.hostLockView insertSubview:self.wallpaperView atIndex:0];
        }

        if (self.lockScreenVisible && ![self shouldPauseForLowPower]) {
            [self.wallpaperView startMotion];
        } else {
            [self.wallpaperView pauseMotion];
        }
    });
}

@end

// Runtime hooks across SpringBoard LockScreen generations (iOS 7 -> iOS 27.2 beta 2)
static IMP orig_LS_viewWillAppear = NULL;
static void hook_LS_viewWillAppear(UIViewController *self, SEL _cmd, BOOL animated) {
    if (orig_LS_viewWillAppear) {
        ((void (*)(id, SEL, BOOL))orig_LS_viewWillAppear)(self, _cmd, animated);
    }
    @try {
        [[P3DLockScreenManager shared] attachToLockScreenView:self.view];
    } @catch (NSException *ex) { (void)ex; }
}

static IMP orig_LS_viewDidDisappear = NULL;
static void hook_LS_viewDidDisappear(UIViewController *self, SEL _cmd, BOOL animated) {
    if (orig_LS_viewDidDisappear) {
        ((void (*)(id, SEL, BOOL))orig_LS_viewDidDisappear)(self, _cmd, animated);
    }
    @try {
        [[P3DLockScreenManager shared] detachOrPause];
    } @catch (NSException *ex) { (void)ex; }
}

void P3DInitLockScreenHooks(void) {
    if (!P3DIsSpringBoardProcess()) return;

    // Resolve the active LockScreen controller class for this iOS version
    NSArray<NSString *> *candidates = @[
        @"CSCoverSheetViewController",  // iOS 13 -> iOS 27.2 beta 2
        @"SBDashBoardViewController",   // iOS 10 -> iOS 12
        @"SBLockScreenViewController"   // iOS 7  -> iOS 9
    ];

    for (NSString *clsName in candidates) {
        Class cls = NSClassFromString(clsName);
        if (cls) {
            P3DHookMessageEx(cls, @selector(viewWillAppear:), (IMP)hook_LS_viewWillAppear, &orig_LS_viewWillAppear);
            P3DHookMessageEx(cls, @selector(viewDidDisappear:), (IMP)hook_LS_viewDidDisappear, &orig_LS_viewDidDisappear);
            break;
        }
    }
}
