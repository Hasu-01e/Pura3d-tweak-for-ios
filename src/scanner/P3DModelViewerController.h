#import <UIKit/UIKit.h>
#import "P3DMeshBuilder.h"

NS_ASSUME_NONNULL_BEGIN

/// Interactive 3D Object & Mesh Viewer (SceneKit on iOS 8 -> iOS 27.2, CoreGraphics 3D projection on iOS 7).
/// Supports Textured Shaded, Hologram Cyan, Wireframe, Point Cloud, Auto-Turntable, and OBJ/PLY/USDZ Export.
@interface P3DModelViewerController : UIViewController

- (instancetype)initWithMesh:(P3DMesh *)mesh;

@end

NS_ASSUME_NONNULL_END
