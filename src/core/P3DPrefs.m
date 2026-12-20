#import "P3DPrefs.h"
#import "P3DCompat.h"
#import <CoreFoundation/CoreFoundation.h>

NSString * const P3DPrefsDidChangeNotification = @"com.pura3d.tweak.prefsDidChange";
NSString * const P3DLockScreenWallpaperChangedNotification = @"com.pura3d.tweak.lockscreenWallpaperChanged";

static NSString * const kP3DPrefsDomain = @"com.pura3d.tweak";
static CFStringRef const kP3DDarwinPrefsNote = CFSTR("com.pura3d.tweak/prefsChanged");
static CFStringRef const kP3DDarwinWallpaperNote = CFSTR("com.pura3d.tweak/lockscreenChanged");

static void P3DDarwinPrefsCallback(CFNotificationCenterRef center,
                                   void *observer,
                                   CFStringRef name,
                                   const void *object,
                                   CFDictionaryRef userInfo) {
    (void)center; (void)observer; (void)object; (void)userInfo;
    [[P3DPrefs shared] reload];
    P3DOnMain(^{
        if (name && CFEqual(name, kP3DDarwinWallpaperNote)) {
            [[NSNotificationCenter defaultCenter] postNotificationName:P3DLockScreenWallpaperChangedNotification object:nil];
        } else {
            [[NSNotificationCenter defaultCenter] postNotificationName:P3DPrefsDidChangeNotification object:nil];
        }
    });
}

@interface P3DPrefs ()
@property (nonatomic, strong) NSMutableDictionary<NSString *, id> *cache;
@end

@implementation P3DPrefs

+ (instancetype)shared {
    static P3DPrefs *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[P3DPrefs alloc] init];
    });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _cache = [NSMutableDictionary dictionary];
        [self reload];
        CFNotificationCenterRef darwin = CFNotificationCenterGetDarwinNotifyCenter();
        CFNotificationCenterAddObserver(darwin, (__bridge const void *)self, P3DDarwinPrefsCallback, kP3DDarwinPrefsNote, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(darwin, (__bridge const void *)self, P3DDarwinPrefsCallback, kP3DDarwinWallpaperNote, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    }
    return self;
}

- (NSString *)plistFilePath {
    // Supports Rootful, Rootless (/var/jb/...), and RootHide (jbroot(...)) cleanly,
    // plus standard /var/mobile/Library/Preferences readable across SpringBoard/Camera/Photos.
    NSString *mobilePrefs = @"/var/mobile/Library/Preferences/com.pura3d.tweak.plist";
    if ([[NSFileManager defaultManager] isWritableFileAtPath:@"/var/mobile/Library/Preferences"]) {
        return mobilePrefs;
    }
    NSString *jbPrefs = P3DJBPath(@"/var/mobile/Library/Preferences/com.pura3d.tweak.plist");
    NSString *dir = [jbPrefs stringByDeletingLastPathComponent];
    if ([[NSFileManager defaultManager] isWritableFileAtPath:dir]) {
        return jbPrefs;
    }
    NSArray<NSString *> *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    return [(docs.firstObject ?: NSTemporaryDirectory()) stringByAppendingPathComponent:@"com.pura3d.tweak.plist"];
}

- (void)reload {
    NSMutableDictionary *merged = [NSMutableDictionary dictionary];

    // 1. Read from CFPreferences domain (works across sandboxed system apps & PreferenceLoader)
    CFPreferencesAppSynchronize((__bridge CFStringRef)kP3DPrefsDomain);
    CFArrayRef keys = CFPreferencesCopyKeyList((__bridge CFStringRef)kP3DPrefsDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (keys) {
        CFDictionaryRef dict = CFPreferencesCopyMultiple(keys, (__bridge CFStringRef)kP3DPrefsDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        if (dict) {
            [merged addEntriesFromDictionary:(__bridge NSDictionary *)dict];
            CFRelease(dict);
        }
        CFRelease(keys);
    }

    // 2. Overlay direct plist file if present (handles Rootless/RootHide pref bundle writes)
    NSDictionary *fileDict = [NSDictionary dictionaryWithContentsOfFile:[self plistFilePath]];
    if (fileDict) {
        [merged addEntriesFromDictionary:fileDict];
    }

    @synchronized (self) {
        self.cache = merged;
    }
}

- (void)synchronizeAndNotify {
    NSDictionary *snapshot = nil;
    @synchronized (self) {
        snapshot = [self.cache copy];
    }
    for (NSString *key in snapshot) {
        id val = snapshot[key];
        CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)val, (__bridge CFStringRef)kP3DPrefsDomain);
    }
    CFPreferencesAppSynchronize((__bridge CFStringRef)kP3DPrefsDomain);
    [snapshot writeToFile:[self plistFilePath] atomically:YES];

    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), kP3DDarwinPrefsNote, NULL, NULL, true);
    P3DOnMain(^{
        [[NSNotificationCenter defaultCenter] postNotificationName:P3DPrefsDidChangeNotification object:nil];
    });
}

- (BOOL)boolForKey:(NSString *)key defaultValue:(BOOL)def {
    @synchronized (self) {
        id v = self.cache[key];
        return v ? [v boolValue] : def;
    }
}

- (CGFloat)floatForKey:(NSString *)key defaultValue:(CGFloat)def {
    @synchronized (self) {
        id v = self.cache[key];
        return v ? (CGFloat)[v doubleValue] : def;
    }
}

- (NSInteger)intForKey:(NSString *)key defaultValue:(NSInteger)def {
    @synchronized (self) {
        id v = self.cache[key];
        return v ? [v integerValue] : def;
    }
}

- (NSString *)stringForKey:(NSString *)key {
    @synchronized (self) {
        id v = self.cache[key];
        return [v isKindOfClass:[NSString class]] ? v : nil;
    }
}

- (void)setObject:(nullable id)val forKey:(NSString *)key {
    @synchronized (self) {
        if (val) {
            self.cache[key] = val;
        } else {
            [self.cache removeObjectForKey:key];
            CFPreferencesSetAppValue((__bridge CFStringRef)key, NULL, (__bridge CFStringRef)kP3DPrefsDomain);
        }
    }
}

#pragma mark - Accessors

- (BOOL)enabled { return [self boolForKey:@"enabled" defaultValue:YES]; }
- (void)setEnabled:(BOOL)v { [self setObject:@(v) forKey:@"enabled"]; }

- (BOOL)enableCameraMode { return [self boolForKey:@"enableCameraMode" defaultValue:YES]; }
- (void)setEnableCameraMode:(BOOL)v { [self setObject:@(v) forKey:@"enableCameraMode"]; }

- (BOOL)enablePhotos3DViewer { return [self boolForKey:@"enablePhotos3DViewer" defaultValue:YES]; }
- (void)setEnablePhotos3DViewer:(BOOL)v { [self setObject:@(v) forKey:@"enablePhotos3DViewer"]; }

- (BOOL)autoActivate3DInPhotos { return [self boolForKey:@"autoActivate3DInPhotos" defaultValue:YES]; }
- (void)setAutoActivate3DInPhotos:(BOOL)v { [self setObject:@(v) forKey:@"autoActivate3DInPhotos"]; }

- (BOOL)enableLockScreen3DWallpaper { return [self boolForKey:@"enableLockScreen3DWallpaper" defaultValue:YES]; }
- (void)setEnableLockScreen3DWallpaper:(BOOL)v { [self setObject:@(v) forKey:@"enableLockScreen3DWallpaper"]; }

- (CGFloat)depthIntensity { return MAX(0.15, MIN(2.5, [self floatForKey:@"depthIntensity" defaultValue:1.05])); }
- (void)setDepthIntensity:(CGFloat)v { [self setObject:@(v) forKey:@"depthIntensity"]; }

- (CGFloat)gyroSensitivity { return MAX(0.25, MIN(2.5, [self floatForKey:@"gyroSensitivity" defaultValue:1.15])); }
- (void)setGyroSensitivity:(CGFloat)v { [self setObject:@(v) forKey:@"gyroSensitivity"]; }

- (CGFloat)smoothingFactor { return MAX(0.04, MIN(0.45, [self floatForKey:@"smoothingFactor" defaultValue:0.14])); }
- (void)setSmoothingFactor:(CGFloat)v { [self setObject:@(v) forKey:@"smoothingFactor"]; }

- (CGFloat)focusPlane { return MAX(0.0, MIN(1.0, [self floatForKey:@"focusPlane" defaultValue:0.55])); }
- (void)setFocusPlane:(CGFloat)v { [self setObject:@(v) forKey:@"focusPlane"]; }

- (P3DMotionMode)defaultMotionMode { return (P3DMotionMode)[self intForKey:@"defaultMotionMode" defaultValue:P3DMotionModeGyro]; }
- (void)setDefaultMotionMode:(P3DMotionMode)v { [self setObject:@(v) forKey:@"defaultMotionMode"]; }

- (P3DRenderQuality)renderQuality { return (P3DRenderQuality)[self intForKey:@"renderQuality" defaultValue:P3DRenderQualityAuto]; }
- (void)setRenderQuality:(P3DRenderQuality)v { [self setObject:@(v) forKey:@"renderQuality"]; }

- (BOOL)enableDynamicLighting { return [self boolForKey:@"enableDynamicLighting" defaultValue:YES]; }
- (void)setEnableDynamicLighting:(BOOL)v { [self setObject:@(v) forKey:@"enableDynamicLighting"]; }

- (BOOL)enableDepthBokeh { return [self boolForKey:@"enableDepthBokeh" defaultValue:YES]; }
- (void)setEnableDepthBokeh:(BOOL)v { [self setObject:@(v) forKey:@"enableDepthBokeh"]; }

- (BOOL)enableEdgeGlow { return [self boolForKey:@"enableEdgeGlow" defaultValue:YES]; }
- (void)setEnableEdgeGlow:(BOOL)v { [self setObject:@(v) forKey:@"enableEdgeGlow"]; }

- (BOOL)invertParallaxAxis { return [self boolForKey:@"invertParallaxAxis" defaultValue:NO]; }
- (void)setInvertParallaxAxis:(BOOL)v { [self setObject:@(v) forKey:@"invertParallaxAxis"]; }

- (NSInteger)meshResolution {
    NSInteger r = [self intForKey:@"meshResolution" defaultValue:112];
    return MAX(48, MIN(192, r));
}
- (void)setMeshResolution:(NSInteger)v { [self setObject:@(v) forKey:@"meshResolution"]; }

- (CGFloat)meshReliefScale { return MAX(0.08, MIN(1.0, [self floatForKey:@"meshReliefScale" defaultValue:0.34])); }
- (void)setMeshReliefScale:(CGFloat)v { [self setObject:@(v) forKey:@"meshReliefScale"]; }

- (BOOL)preferLiDARWhenAvailable { return [self boolForKey:@"preferLiDARWhenAvailable" defaultValue:YES]; }
- (void)setPreferLiDARWhenAvailable:(BOOL)v { [self setObject:@(v) forKey:@"preferLiDARWhenAvailable"]; }

- (BOOL)closeBackShell { return [self boolForKey:@"closeBackShell" defaultValue:YES]; }
- (void)setCloseBackShell:(BOOL)v { [self setObject:@(v) forKey:@"closeBackShell"]; }

- (BOOL)exportAnimatedVideo60FPS { return [self boolForKey:@"exportAnimatedVideo60FPS" defaultValue:YES]; }
- (void)setExportAnimatedVideo60FPS:(BOOL)v { [self setObject:@(v) forKey:@"exportAnimatedVideo60FPS"]; }

- (CGFloat)lockScreenDepthIntensity { return MAX(0.2, MIN(2.0, [self floatForKey:@"lockScreenDepthIntensity" defaultValue:0.88])); }
- (void)setLockScreenDepthIntensity:(CGFloat)v { [self setObject:@(v) forKey:@"lockScreenDepthIntensity"]; }

- (BOOL)lockScreenPauseOnLowPower { return [self boolForKey:@"lockScreenPauseOnLowPower" defaultValue:YES]; }
- (void)setLockScreenPauseOnLowPower:(BOOL)v { [self setObject:@(v) forKey:@"lockScreenPauseOnLowPower"]; }

- (NSString *)lockScreenAssetID { return [self stringForKey:@"lockScreenAssetID"]; }
- (void)setLockScreenAssetID:(NSString *)v {
    [self setObject:v forKey:@"lockScreenAssetID"];
    [self synchronizeAndNotify];
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), kP3DDarwinWallpaperNote, NULL, NULL, true);
}

- (void)resetToDefaults {
    @synchronized (self) {
        [self.cache removeAllObjects];
    }
    [[NSFileManager defaultManager] removeItemAtPath:[self plistFilePath] error:nil];
    CFArrayRef keys = CFPreferencesCopyKeyList((__bridge CFStringRef)kP3DPrefsDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (keys) {
        for (NSString *k in (__bridge NSArray *)keys) {
            CFPreferencesSetAppValue((__bridge CFStringRef)k, NULL, (__bridge CFStringRef)kP3DPrefsDomain);
        }
        CFRelease(keys);
    }
    CFPreferencesAppSynchronize((__bridge CFStringRef)kP3DPrefsDomain);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), kP3DDarwinPrefsNote, NULL, NULL, true);
    P3DOnMain(^{
        [[NSNotificationCenter defaultCenter] postNotificationName:P3DPrefsDidChangeNotification object:nil];
    });
}

@end
