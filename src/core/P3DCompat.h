#ifndef P3D_COMPAT_H
#define P3D_COMPAT_H

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>

// =============================================================================
// Pura3D Jailbreak Scheme Path Resolution (Rootful / Rootless / RootHide)
// =============================================================================
#if defined(P3D_SCHEME_ROOTHIDE) || defined(THEOS_PACKAGE_SCHEME_ROOTHIDE)
    #if __has_include(<roothide.h>)
        #include <roothide.h>
        static inline NSString *P3DJBPath(NSString *path) {
            return jbroot(path);
        }
    #else
        static inline NSString *P3DJBPath(NSString *path) {
            return path;
        }
    #endif
    #define P3D_SCHEME_NAME @"RootHide"
#elif defined(P3D_SCHEME_ROOTLESS) || defined(THEOS_PACKAGE_SCHEME_ROOTLESS)
    #if __has_include(<rootless.h>)
        #include <rootless.h>
        static inline NSString *P3DJBPath(NSString *path) {
            return ROOT_PATH_NS(path);
        }
    #else
        static inline NSString *P3DJBPath(NSString *path) {
            if ([path hasPrefix:@"/var/jb"]) return path;
            return [@"/var/jb" stringByAppendingString:path];
        }
    #endif
    #define P3D_SCHEME_NAME @"Rootless"
#else
    static inline NSString *P3DJBPath(NSString *path) {
        return path;
    }
    #define P3D_SCHEME_NAME @"Rootful"
#endif

// =============================================================================
// Version & Hardware Capabilities (iOS 7.0 -> iOS 27.2 beta 1-2)
// =============================================================================
static inline double P3DSystemVersionDouble(void) {
    static double ver = 0.0;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *v = [[UIDevice currentDevice] systemVersion];
        ver = [v doubleValue];
    });
    return ver;
}

static inline BOOL P3DIsAtLeastIOS(double version) {
    return P3DSystemVersionDouble() >= version;
}

/// True on iOS 26.0 -> iOS 27.2 beta 2 where Apple's native Liquid Glass (`UIGlassEffect`) exists.
static inline BOOL P3DHasNativeLiquidGlass(void) {
    return NSClassFromString(@"UIGlassEffect") != nil;
}

/// Runtime Metal availability check (safe on iOS 7 where Metal.framework does not exist).
static inline BOOL P3DHasMetalSupport(void) {
    static BOOL supported = NO;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        if (!P3DIsAtLeastIOS(8.0)) {
            supported = NO;
            return;
        }
        typedef id (*P3DMTLCreateFn)(void);
        P3DMTLCreateFn createFn = (P3DMTLCreateFn)dlsym(RTLD_DEFAULT, "MTLCreateSystemDefaultDevice");
        if (createFn) {
            id dev = createFn();
            supported = (dev != nil);
        }
    });
    return supported;
}

/// Runtime ARKit LiDAR Scene Reconstruction check (iOS 13.4+ on Pro LiDAR iPhones).
static inline BOOL P3DHasLiDARSupport(void) {
    static BOOL hasLiDAR = NO;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        if (!P3DIsAtLeastIOS(13.4)) return;
        Class cfgCls = NSClassFromString(@"ARWorldTrackingConfiguration");
        SEL sel = NSSelectorFromString(@"supportsSceneReconstruction:");
        if (cfgCls && [cfgCls respondsToSelector:sel]) {
            NSMethodSignature *sig = [cfgCls methodSignatureForSelector:sel];
            if (sig) {
                NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
                [inv setTarget:cfgCls];
                [inv setSelector:sel];
                NSUInteger meshFlag = 1; // ARSceneReconstructionMesh
                [inv setArgument:&meshFlag atIndex:2];
                [inv invoke];
                BOOL result = NO;
                [inv getReturnValue:&result];
                hasLiDAR = result;
            }
        }
    });
    return hasLiDAR;
}

static inline NSString *P3DSystemSummary(void) {
    NSString *ver = [[UIDevice currentDevice] systemVersion] ?: @"Unknown";
    NSString *gpu = P3DHasMetalSupport() ? @"Metal POM" : @"3D Layer";
    NSString *scan = P3DHasLiDARSupport() ? @"LiDAR+Orbit" : @"Depth+Orbit";
    return [NSString stringWithFormat:@"iOS %@ · %@ · %@ · %@", ver, P3D_SCHEME_NAME, gpu, scan];
}

// =============================================================================
// Substrate / ElleKit / Obj-C Runtime Hook Helper (iOS 7.0 -> iOS 27.2)
// =============================================================================
typedef void (*P3DMSHookMessageExFn)(Class _class, SEL message, IMP hook, IMP *old);

static inline void P3DHookMessageEx(Class cls, SEL sel, IMP hook, IMP *orig) {
    if (!cls || !sel || !hook) return;
    static P3DMSHookMessageExFn fn = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        fn = (P3DMSHookMessageExFn)dlsym(RTLD_DEFAULT, "MSHookMessageEx");
        if (!fn) {
            fn = (P3DMSHookMessageExFn)dlsym(RTLD_DEFAULT, "LHHOOKMessageEx");
        }
    });
    if (fn) {
        fn(cls, sel, hook, orig);
        return;
    }
    Method method = class_getInstanceMethod(cls, sel);
    if (!method) return;
    IMP previous = method_getImplementation(method);
    if (orig) *orig = previous;
    if (!class_addMethod(cls, sel, hook, method_getTypeEncoding(method))) {
        method_setImplementation(method, hook);
    }
}

// =============================================================================
// Process Role Detection
// =============================================================================
static inline NSString *P3DProcessBundleID(void) {
    return [[NSBundle mainBundle] bundleIdentifier] ?: @"";
}

static inline BOOL P3DIsCameraProcess(void) {
    return [P3DProcessBundleID() isEqualToString:@"com.apple.camera"];
}

static inline BOOL P3DIsPhotosProcess(void) {
    NSString *bid = P3DProcessBundleID();
    return [bid isEqualToString:@"com.apple.mobileslideshow"] || [bid isEqualToString:@"com.apple.Photos"];
}

static inline BOOL P3DIsSpringBoardProcess(void) {
    return [P3DProcessBundleID() isEqualToString:@"com.apple.springboard"];
}

// =============================================================================
// UIKit Helpers (iOS 7.0 -> iOS 27.2 Scene & Liquid Glass Safe)
// =============================================================================
static inline void P3DOnMain(dispatch_block_t block) {
    if (!block) return;
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_async(dispatch_get_main_queue(), block);
    }
}

static inline UIWindow *P3DKeyWindow(void) {
    UIApplication *app = [UIApplication sharedApplication];
    if (!app) return nil;
    if ([app respondsToSelector:@selector(connectedScenes)]) {
        NSSet *scenes = [app performSelector:@selector(connectedScenes)];
        Class windowSceneClass = NSClassFromString(@"UIWindowScene");
        for (id scene in scenes) {
            if (windowSceneClass && [scene isKindOfClass:windowSceneClass]) {
                NSInteger state = [[scene valueForKey:@"activationState"] integerValue];
                if (state == 0 || state == 1) {
                    NSArray<UIWindow *> *windows = [scene valueForKey:@"windows"];
                    for (UIWindow *w in windows) {
                        if (w.isKeyWindow) return w;
                    }
                    if (windows.count > 0) return windows.firstObject;
                }
            }
        }
    }
    if (app.keyWindow) return app.keyWindow;
    if (app.windows.count > 0) return app.windows.firstObject;
    return nil;
}

static inline UIViewController *P3DTopViewController(void) {
    UIWindow *win = P3DKeyWindow();
    UIViewController *vc = win.rootViewController;
    while (vc) {
        if (vc.presentedViewController) {
            vc = vc.presentedViewController;
        } else if ([vc isKindOfClass:[UINavigationController class]]) {
            vc = [(UINavigationController *)vc visibleViewController];
        } else if ([vc isKindOfClass:[UITabBarController class]]) {
            vc = [(UITabBarController *)vc selectedViewController];
        } else {
            break;
        }
    }
    return vc;
}

static inline UIColor *P3DColorHex(uint32_t hex, CGFloat alpha) {
    return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0
                           green:((hex >> 8) & 0xFF) / 255.0
                            blue:(hex & 0xFF) / 255.0
                           alpha:alpha];
}

static inline void P3DHaptic(NSInteger style) {
    Class genClass = NSClassFromString(@"UIImpactFeedbackGenerator");
    if (!genClass) return;
    SEL initSel = NSSelectorFromString(@"initWithStyle:");
    id raw = [genClass alloc];
    if (![raw respondsToSelector:initSel]) return;
    id gen = ((id (*)(id, SEL, NSInteger))objc_msgSend)(raw, initSel, style);
    SEL impSel = NSSelectorFromString(@"impactOccurred");
    if (gen && [gen respondsToSelector:impSel]) {
        ((void (*)(id, SEL))objc_msgSend)(gen, impSel);
    }
}

/// Creates a Pura 90 XMAGE glass pill background that adapts cleanly from iOS 7 -> iOS 27.2 Liquid Glass.
static inline UIView *P3DMakeGlassView(CGRect frame, CGFloat cornerRadius) {
    UIView *container = [[UIView alloc] initWithFrame:frame];
    container.layer.cornerRadius = cornerRadius;
    container.clipsToBounds = YES;
    container.layer.borderWidth = 0.85;
    container.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;

    if (P3DHasNativeLiquidGlass()) {
        Class glassCls = NSClassFromString(@"UIGlassEffect");
        Class vevCls = NSClassFromString(@"UIVisualEffectView");
        if (glassCls && vevCls) {
            id effect = nil;
            SEL styleSel = NSSelectorFromString(@"effectWithStyle:");
            if ([glassCls respondsToSelector:styleSel]) {
                NSMethodSignature *sig = [glassCls methodSignatureForSelector:styleSel];
                NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
                [inv setTarget:glassCls];
                [inv setSelector:styleSel];
                NSInteger st = 0; // Regular glass
                [inv setArgument:&st atIndex:2];
                [inv invoke];
                __unsafe_unretained id tmp = nil;
                [inv getReturnValue:&tmp];
                effect = tmp;
            } else {
                effect = [[glassCls alloc] init];
            }
            if (effect) {
                SEL initEffSel = NSSelectorFromString(@"initWithEffect:");
                UIView *vev = ((id (*)(id, SEL, id))objc_msgSend)([vevCls alloc], initEffSel, effect);
                vev.frame = container.bounds;
                vev.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
                vev.userInteractionEnabled = NO;
                [container addSubview:vev];
                container.backgroundColor = [UIColor colorWithRed:0.06 green:0.07 blue:0.11 alpha:0.30];
                return container;
            }
        }
    }

    if (P3DIsAtLeastIOS(8.0)) {
        Class blurCls = NSClassFromString(@"UIBlurEffect");
        Class vevCls = NSClassFromString(@"UIVisualEffectView");
        SEL effSel = NSSelectorFromString(@"effectWithStyle:");
        SEL initEffSel = NSSelectorFromString(@"initWithEffect:");
        if (blurCls && vevCls && [blurCls respondsToSelector:effSel]) {
            // UIBlurEffectStyleDark = 2 (available iOS 8 -> iOS 27.2)
            id blur = ((id (*)(Class, SEL, NSInteger))objc_msgSend)(blurCls, effSel, 2);
            UIView *vev = ((id (*)(id, SEL, id))objc_msgSend)([vevCls alloc], initEffSel, blur);
            vev.frame = container.bounds;
            vev.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            vev.userInteractionEnabled = NO;
            [container addSubview:vev];
            container.backgroundColor = [UIColor colorWithRed:0.05 green:0.06 blue:0.10 alpha:0.42];
            return container;
        }
    }

    // iOS 7 dark translucent glass fallback
    container.backgroundColor = [UIColor colorWithRed:0.07 green:0.08 blue:0.12 alpha:0.84];
    return container;
}

static inline void P3DShowToast(NSString *message) {
    if (message.length == 0) return;
    P3DOnMain(^{
        UIWindow *win = P3DKeyWindow();
        if (!win) return;
        const NSInteger kTag = 8839012;
        [[win viewWithTag:kTag] removeFromSuperview];

        UIView *pill = P3DMakeGlassView(CGRectZero, 16.0);
        pill.tag = kTag;
        pill.userInteractionEnabled = NO;

        UILabel *lbl = [[UILabel alloc] init];
        lbl.text = message;
        lbl.textColor = [UIColor whiteColor];
        lbl.font = [UIFont boldSystemFontOfSize:13.0];
        lbl.textAlignment = NSTextAlignmentCenter;
        lbl.numberOfLines = 2;

        CGFloat maxW = MIN(win.bounds.size.width - 44.0, 330.0);
        CGSize fit = [lbl sizeThatFits:CGSizeMake(maxW - 28.0, 80.0)];
        CGFloat w = MIN(maxW, fit.width + 28.0);
        CGFloat h = MAX(36.0, fit.height + 16.0);
        pill.frame = CGRectMake((win.bounds.size.width - w) * 0.5,
                                win.bounds.size.height - h - 104.0,
                                w, h);
        lbl.frame = CGRectInset(pill.bounds, 12.0, 6.0);
        [pill addSubview:lbl];

        pill.alpha = 0.0;
        pill.transform = CGAffineTransformMakeScale(0.92, 0.92);
        [win addSubview:pill];

        [UIView animateWithDuration:0.22 animations:^{
            pill.alpha = 1.0;
            pill.transform = CGAffineTransformIdentity;
        } completion:^(BOOL finished) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [UIView animateWithDuration:0.25 animations:^{
                    pill.alpha = 0.0;
                } completion:^(BOOL done) {
                    [pill removeFromSuperview];
                }];
            });
        }];
    });
}

#endif /* P3D_COMPAT_H */
