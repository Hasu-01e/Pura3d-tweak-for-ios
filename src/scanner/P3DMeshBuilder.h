#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef struct {
    float x, y, z;
    float nx, ny, nz;
    float u, v;
    uint8_t r, g, b, a;
} P3DVertex;

@interface P3DMesh : NSObject
@property (nonatomic, strong) NSData *vertexData;    // Array of P3DVertex
@property (nonatomic, strong) NSData *indexData;     // Array of uint32_t triangle indices
@property (nonatomic, assign) NSUInteger vertexCount;
@property (nonatomic, assign) NSUInteger triangleCount;
@property (nonatomic, strong, nullable) UIImage *textureImage;
@property (nonatomic, copy) NSString *modeLabel;
@end

/// 3D Object Modeling & Mesh Reconstruction Engine (iOS 7.0 -> iOS 27.2).
/// Supports:
///   1. Single-shot 2.5D/3D High-Resolution Relief Sculpture Mesh (with optional watertight back shell)
///   2. Multi-View 360° Orbit Volumetric Mesh (works on ALL iPhones without LiDAR)
///   3. Real Hardware LiDAR ARMeshAnchor Geometry Extraction (iOS 13.4+ Pro iPhones)
@interface P3DMeshBuilder : NSObject

+ (nullable P3DMesh *)buildReliefMeshFromImage:(UIImage *)image
                                      depthMap:(UIImage *)depthMap
                                gridResolution:(NSInteger)resolution
                                   reliefScale:(CGFloat)reliefScale
                                closeBackShell:(BOOL)closeBackShell;

+ (nullable P3DMesh *)buildMultiViewOrbitMeshFromFrames:(NSArray<UIImage *> *)frames
                                              depthMaps:(NSArray<UIImage *> *)depthMaps
                                           azimuthRads:(NSArray<NSNumber *> *)angles;

/// Extracts real LiDAR mesh geometry from an array of ARMeshAnchor objects (runtime-safe, weak-linked).
+ (nullable P3DMesh *)buildMeshFromARMeshAnchors:(NSArray *)anchors
                                   fallbackImage:(nullable UIImage *)fallbackImage;

@end

NS_ASSUME_NONNULL_END
