#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Metal GPU Parallax Occlusion Mapping (POM) 3D Dynamic Photo Renderer (iOS 8.0 -> iOS 27.2).
/// Compiles its MSL shader at runtime — zero precompiled metallib required across toolchains.
@interface P3DMetalParallaxView : UIView

@property (nonatomic, assign) CGFloat depthIntensity;
@property (nonatomic, assign) CGFloat focusPlane;
@property (nonatomic, assign) BOOL enableDynamicLighting;
@property (nonatomic, assign) BOOL enableDepthBokeh;
@property (nonatomic, assign) BOOL enableEdgeGlow;
@property (nonatomic, assign) BOOL ultraQuality;
@property (nonatomic, assign) BOOL aspectFill; // YES for LockScreen wallpaper, NO (aspectFit) for Photos viewer

+ (BOOL)isSupported;

- (void)setImage:(UIImage *)image depthMap:(UIImage *)depthMap;
- (void)renderWithTilt:(CGPoint)tilt dolly:(CGFloat)dolly;

/// Renders an offscreen 3D frame at the requested tilt & dolly for 60fps MP4 export.
- (nullable UIImage *)snapshotFrameAtTilt:(CGPoint)tilt dolly:(CGFloat)dolly size:(CGSize)size;

@end

NS_ASSUME_NONNULL_END
