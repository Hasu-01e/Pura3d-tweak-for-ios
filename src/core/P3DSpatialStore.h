#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface P3DSpatialRecord : NSObject
@property (nonatomic, copy) NSString *recordID;
@property (nonatomic, copy, nullable) NSString *photoAssetLocalIdentifier;
@property (nonatomic, copy) NSString *imagePath;
@property (nonatomic, copy) NSString *depthPath;
@property (nonatomic, copy, nullable) NSString *meshPath;
@property (nonatomic, copy) NSString *depthSourceLabel; // e.g. "LiDAR", "AVDepth", "Vision", "Stereo", "Monocular"
@property (nonatomic, assign) NSTimeInterval createdAt;
@property (nonatomic, assign) CGFloat recommendedDepthStrength;
@end

/// Cross-process shared storage for Pura3D spatial photos, depth maps, 3D meshes, and LockScreen 3D wallpaper.
/// Works across Camera, Photos, and SpringBoard on Rootful, Rootless, and RootHide.
@interface P3DSpatialStore : NSObject

+ (instancetype)shared;

- (NSString *)vaultRootPath;
- (NSString *)exportsDirectoryPath;

/// Saves a 3D Dynamic Photo bundle (RGB + Depth + Metadata) and optionally associates a PHAsset identifier.
- (nullable P3DSpatialRecord *)saveSpatialPhoto:(UIImage *)image
                                       depthMap:(UIImage *)depthMap
                               depthSourceLabel:(NSString *)sourceLabel
                           photoAssetIdentifier:(nullable NSString *)assetID;

/// Looks up a previously saved 3D spatial bundle by PHAsset localIdentifier or approximate image hash.
- (nullable P3DSpatialRecord *)recordForPhotoAssetIdentifier:(nullable NSString *)assetID;
- (nullable P3DSpatialRecord *)mostRecentRecord;
- (NSArray<P3DSpatialRecord *> *)allRecords;

/// Saves and loads the active Pura 90 3D Dynamic LockScreen Wallpaper (RGB + Depth map).
- (BOOL)setLockScreenWallpaperImage:(UIImage *)image depthMap:(UIImage *)depthMap;
- (BOOL)loadLockScreenWallpaperImage:(UIImage * _Nullable * _Nullable)outImage
                            depthMap:(UIImage * _Nullable * _Nullable)outDepth;
- (void)clearLockScreenWallpaper;

/// Quick visual perceptual hash for matching photos across processes even without PHAsset ID (iOS 7 compatible).
+ (NSString *)quickFingerprintForImage:(UIImage *)image;

@end

NS_ASSUME_NONNULL_END
