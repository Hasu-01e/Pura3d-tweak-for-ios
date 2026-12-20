#import <UIKit/UIKit.h>
#import "P3DPrefs.h"

NS_ASSUME_NONNULL_BEGIN

/// Unified Huawei Pura 90 3D Dynamic Photo Player View.
/// Automatically selects Metal POM GPU shader (iOS 8 -> 27.2) or CoreAnimation 4-Plane slicer (iOS 7),
/// drives CoreMotion gyroscope/attitude with smooth spring interpolation, touch-drag inspect,
/// and built-in Orbit / Wiggle / Dolly-Zoom animation loops.
@interface P3DParallaxContainerView : UIView

@property (nonatomic, assign) P3DMotionMode motionMode;
@property (nonatomic, assign) CGFloat depthIntensity;
@property (nonatomic, assign) CGFloat gyroSensitivity;
@property (nonatomic, assign) CGFloat focusPlane;
@property (nonatomic, assign) BOOL enableDynamicLighting;
@property (nonatomic, assign) BOOL enableDepthBokeh;
@property (nonatomic, assign) BOOL enableEdgeGlow;
@property (nonatomic, assign) BOOL aspectFill;
@property (nonatomic, assign) BOOL interactiveTouchEnabled;
@property (nonatomic, readonly) BOOL isUsingMetal;
@property (nonatomic, readonly, nullable) UIImage *colorImage;
@property (nonatomic, readonly, nullable) UIImage *depthImage;

- (void)loadImage:(UIImage *)image depthMap:(UIImage *)depthMap;
- (void)applyPrefs:(P3DPrefs *)prefs;
- (void)recenterGyroReference;
- (void)startMotion;
- (void)pauseMotion;

/// Renders a single frame at custom normalized tilt (-1..1) and dolly (0..1) for MP4 video export.
- (nullable UIImage *)snapshotFrameAtTilt:(CGPoint)tilt dolly:(CGFloat)dolly size:(CGSize)size;

@end

NS_ASSUME_NONNULL_END
