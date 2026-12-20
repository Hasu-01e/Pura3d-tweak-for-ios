#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, P3DMotionMode) {
    P3DMotionModeGyro      = 0, // Live CoreMotion tilt parallax (Pura 90 default)
    P3DMotionModeOrbit     = 1, // Circular holographic 3D orbit loop
    P3DMotionModeWiggle    = 2, // Stereoscopic horizontal sway
    P3DMotionModeDollyZoom = 3, // Cinematic Vertigo 3D zoom shift
    P3DMotionModeTouch     = 4, // Direct finger-drag 3D inspection
};

typedef NS_ENUM(NSInteger, P3DRenderQuality) {
    P3DRenderQualityAuto   = 0, // Metal POM on iOS 8+, Multi-Layer 3D on iOS 7
    P3DRenderQualityUltra  = 1, // 20-step POM + Specular Normals + Chromatic Depth Bokeh
    P3DRenderQualitySmooth = 2, // 12-step POM (60/120Hz battery friendly)
    P3DRenderQualityLayer  = 3, // CoreAnimation 4-plane depth slicer (universal fallback)
};

FOUNDATION_EXPORT NSString * const P3DPrefsDidChangeNotification;
FOUNDATION_EXPORT NSString * const P3DLockScreenWallpaperChangedNotification;

@interface P3DPrefs : NSObject

+ (instancetype)shared;
- (void)reload;
- (void)synchronizeAndNotify;

// Master & Surface Toggles
@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) BOOL enableCameraMode;
@property (nonatomic, assign) BOOL enablePhotos3DViewer;
@property (nonatomic, assign) BOOL autoActivate3DInPhotos;
@property (nonatomic, assign) BOOL enableLockScreen3DWallpaper;

// Pura 90 3D Dynamic Depth & Motion Tuning
@property (nonatomic, assign) CGFloat depthIntensity;       // 0.2 -> 2.5 (default 1.0)
@property (nonatomic, assign) CGFloat gyroSensitivity;      // 0.3 -> 2.5 (default 1.15)
@property (nonatomic, assign) CGFloat smoothingFactor;      // 0.05 -> 0.45 (default 0.14)
@property (nonatomic, assign) CGFloat focusPlane;           // 0.0 -> 1.0 (default 0.55)
@property (nonatomic, assign) P3DMotionMode defaultMotionMode;
@property (nonatomic, assign) P3DRenderQuality renderQuality;
@property (nonatomic, assign) BOOL enableDynamicLighting;   // Pura 90 light/shadow normal sheen
@property (nonatomic, assign) BOOL enableDepthBokeh;        // XMAGE background depth blur
@property (nonatomic, assign) BOOL enableEdgeGlow;          // Subtle XMAGE holographic rim
@property (nonatomic, assign) BOOL invertParallaxAxis;

// 3D Scanner & Modeling Tuning
@property (nonatomic, assign) NSInteger meshResolution;     // 64, 96, 128, 160 (default 112)
@property (nonatomic, assign) CGFloat meshReliefScale;      // 0.1 -> 1.0 (default 0.32)
@property (nonatomic, assign) BOOL preferLiDARWhenAvailable;
@property (nonatomic, assign) BOOL closeBackShell;          // Watertight back cap for 3D printing/AR
@property (nonatomic, assign) BOOL exportAnimatedVideo60FPS;

// LockScreen Wallpaper Tuning
@property (nonatomic, assign) CGFloat lockScreenDepthIntensity; // default 0.85
@property (nonatomic, assign) BOOL lockScreenPauseOnLowPower;
@property (nonatomic, copy, nullable) NSString *lockScreenAssetID;

- (void)resetToDefaults;

@end

NS_ASSUME_NONNULL_END
