#import <UIKit/UIKit.h>
#import "P3DSpatialStore.h"

NS_ASSUME_NONNULL_BEGIN

/// Fullscreen Huawei Pura 90 XMAGE 3D Dynamic Photo Studio.
/// Live Metal POM / 3D Layer parallax viewer with depth tuning, motion presets,
/// instant 3D relief model conversion, 60fps MP4 export, and 1-tap 3D LockScreen Wallpaper!
@interface P3DStudioOverlayController : UIViewController

- (instancetype)initWithImage:(UIImage *)image
                 rawImageData:(nullable NSData *)rawData
               secondaryImage:(nullable UIImage *)secondaryFrame
         photoAssetIdentifier:(nullable NSString *)assetID;

- (instancetype)initWithSpatialRecord:(P3DSpatialRecord *)record;

@end

NS_ASSUME_NONNULL_END
