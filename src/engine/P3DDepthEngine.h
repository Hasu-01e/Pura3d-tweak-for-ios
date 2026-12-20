#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <CoreVideo/CoreVideo.h>

NS_ASSUME_NONNULL_BEGIN

@interface P3DDepthResult : NSObject
@property (nonatomic, strong) UIImage *normalizedImage;
@property (nonatomic, strong) UIImage *depthImage;       // 8-bit grayscale (255 = near, 0 = far)
@property (nonatomic, strong) NSData *floatDepthData;    // float[width * height] in [0.0, 1.0]
@property (nonatomic, assign) NSInteger width;
@property (nonatomic, assign) NSInteger height;
@property (nonatomic, copy) NSString *sourceLabel;
@property (nonatomic, assign) CGFloat confidence;
@end

/// Multi-tier depth acquisition & synthesis engine (iOS 7.0 -> iOS 27.2 beta 2).
/// Tier 1: Hardware Disparity / LiDAR / Portrait Matte (AVDepthData / CGImageSource Auxiliary Data)
/// Tier 2: Apple Vision Subject Segmentation + Depth Fusion (iOS 13+ / 15+ / 17+ weak-linked)
/// Tier 3: Multi-View Stereo Optical Flow Disparity (micro-sweep / Live Photo pair)
/// Tier 4: Pure C/Accelerate Focus-Sharpness + Color-Saliency + Spatial-Prior Monocular Depth (iOS 7+)
@interface P3DDepthEngine : NSObject

+ (instancetype)shared;

/// Normalizes EXIF image orientation into an upright bitmap suitable for GPU/3D mapping.
+ (UIImage *)uprightImage:(UIImage *)image maxDimension:(CGFloat)maxDim;

/// Main asynchronous entry point: automatically picks the highest-accuracy depth tier available.
- (void)computeDepthForImage:(UIImage *)image
                rawImageData:(nullable NSData *)rawImageData
              secondaryImage:(nullable UIImage *)secondaryFrame
                  completion:(void (^)(P3DDepthResult * _Nullable result))completion;

/// Synchronous hardware extraction from encoded HEIC/JPEG with Portrait/LiDAR auxiliary depth data.
- (nullable P3DDepthResult *)extractAuxiliaryDepthFromImage:(UIImage *)image rawData:(NSData *)rawData;

/// Converts a live CVPixelBuffer (AVDepthData disparity/depth or ARFrame sceneDepth) into a P3DDepthResult.
- (nullable P3DDepthResult *)depthResultFromPixelBuffer:(CVPixelBufferRef)pixelBuffer
                                            pairedImage:(UIImage *)image
                                            sourceLabel:(NSString *)sourceLabel
                                            isDisparity:(BOOL)isDisparity;

/// Reconstructs depth from a micro-sweep stereo image pair (single-camera 3D Dynamic Capture).
- (nullable P3DDepthResult *)estimateDepthFromPrimary:(UIImage *)primary secondary:(UIImage *)secondary;

/// Universal monocular depth synthesizer (works on every iPhone from iOS 7.0 -> iOS 27.2).
- (nullable P3DDepthResult *)synthesizeMonocularDepthForImage:(UIImage *)image;

@end

NS_ASSUME_NONNULL_END
