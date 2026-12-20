#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "P3DMeshBuilder.h"
#import "P3DParallaxContainerView.h"
#import "P3DPrefs.h"

NS_ASSUME_NONNULL_BEGIN

/// Universal 3D Model & Animated 3D Dynamic Video Exporter (iOS 7.0 -> iOS 27.2).
/// Exports: Wavefront OBJ+MTL+PNG, Stanford PLY, Apple USDZ (iOS 12+ ModelIO), and 60fps H.264 MP4!
@interface P3DExporter : NSObject

/// Exports mesh to Wavefront .obj (alongside .mtl + texture.png) and returns the .obj file URL.
+ (nullable NSURL *)exportOBJFromMesh:(P3DMesh *)mesh baseName:(NSString *)baseName;

/// Exports colored point-cloud + triangulated mesh to Stanford .ply format.
+ (nullable NSURL *)exportPLYFromMesh:(P3DMesh *)mesh baseName:(NSString *)baseName;

/// Exports mesh to Apple AR Quick Look .usdz (iOS 12+ via weak-linked ModelIO, falls back to .obj on iOS 7-11).
+ (nullable NSURL *)exportUSDZFromMesh:(P3DMesh *)mesh baseName:(NSString *)baseName;

/// Renders a smooth 3D Dynamic Photo animation (Orbit / Wiggle / DollyZoom) to an H.264 .mp4 video.
+ (void)exportAnimatedMP4FromParallaxView:(P3DParallaxContainerView *)parallaxView
                                     mode:(P3DMotionMode)mode
                                 duration:(NSTimeInterval)duration
                                      fps:(NSInteger)fps
                               outputSize:(CGSize)outputSize
                                 progress:(nullable void (^)(CGFloat progress))progressBlock
                               completion:(void (^)(NSURL * _Nullable videoURL, NSError * _Nullable error))completion;

/// Saves an exported MP4 video into the iOS Photos Camera Roll safely (iOS 7 -> iOS 27.2).
+ (void)saveVideoToPhotoLibrary:(NSURL *)videoURL completion:(void (^)(BOOL success, NSError * _Nullable error))completion;

@end

NS_ASSUME_NONNULL_END
