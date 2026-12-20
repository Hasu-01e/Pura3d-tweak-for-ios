#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Universal iOS 7.0 -> iOS 27.2 CoreAnimation 4-Plane Depth-Sliced 3D Parallax View.
/// Used automatically on iOS 7 (no Metal) or whenever user selects CoreAnimation Layer mode.
@interface P3DLayerParallaxView : UIView

@property (nonatomic, assign) CGFloat depthIntensity;
@property (nonatomic, assign) CGFloat focusPlane;
@property (nonatomic, assign) BOOL enableDynamicLighting;
@property (nonatomic, assign) BOOL aspectFill;

- (void)setImage:(UIImage *)image depthMap:(UIImage *)depthMap;
- (void)renderWithTilt:(CGPoint)tilt dolly:(CGFloat)dolly;
- (nullable UIImage *)snapshotFrameAtTilt:(CGPoint)tilt dolly:(CGFloat)dolly size:(CGSize)size;

@end

NS_ASSUME_NONNULL_END
