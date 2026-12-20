#import "P3DModelViewerController.h"
#import "P3DExporter.h"
#import "P3DCompat.h"
#import <SceneKit/SceneKit.h>
#import <math.h>
#import <objc/message.h>

typedef NS_ENUM(NSInteger, P3DViewerStyle) {
    P3DViewerStyleShaded    = 0,
    P3DViewerStyleHologram  = 1,
    P3DViewerStyleWireframe = 2,
    P3DViewerStylePoints    = 3
};

#pragma mark - iOS 7 Software 3D Projected Canvas Fallback

@interface P3DSoftware3DCanvas : UIView
@property (nonatomic, strong) P3DMesh *mesh;
@property (nonatomic, assign) CGFloat yaw;
@property (nonatomic, assign) CGFloat pitch;
@property (nonatomic, assign) CGFloat zoom;
@property (nonatomic, assign) P3DViewerStyle style;
@end

@implementation P3DSoftware3DCanvas

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _zoom = 1.0;
        self.backgroundColor = P3DColorHex(0x060913, 1.0);
    }
    return self;
}

- (void)drawRect:(CGRect)rect {
    if (!self.mesh || self.mesh.vertexCount == 0) return;
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;

    CGFloat w = rect.size.width;
    CGFloat h = rect.size.height;
    CGFloat scale = MIN(w, h) * 0.72 * self.zoom;
    float cy = cosf((float)self.yaw), sy = sinf((float)self.yaw);
    float cp = cosf((float)self.pitch), sp = sinf((float)self.pitch);

    const P3DVertex *verts = (const P3DVertex *)self.mesh.vertexData.bytes;
    NSUInteger step = MAX(1, self.mesh.vertexCount / 3600);

    for (NSUInteger i = 0; i < self.mesh.vertexCount; i += step) {
        float x = verts[i].x, y = verts[i].y, z = verts[i].z;
        float rx = x * cy + z * sy;
        float rz = -x * sy + z * cy;
        float ry = y * cp - rz * sp;
        float fz = y * sp + rz * cp;

        float depth = 2.4f - fz;
        if (depth < 0.25f) continue;
        float invD = 1.55f / depth;
        CGFloat sx = w * 0.5 + rx * scale * invD;
        CGFloat sy2 = h * 0.5 - ry * scale * invD;

        if (self.style == P3DViewerStyleHologram || self.style == P3DViewerStyleWireframe) {
            CGContextSetRGBFillColor(ctx, 0.22, 0.86, 1.0, 0.85);
        } else {
            CGContextSetRGBFillColor(ctx, verts[i].r / 255.0, verts[i].g / 255.0, verts[i].b / 255.0, 0.95);
        }
        CGFloat ptSize = (self.style == P3DViewerStylePoints) ? 2.6 : 3.2;
        CGContextFillRect(ctx, CGRectMake(sx - ptSize * 0.5, sy2 - ptSize * 0.5, ptSize, ptSize));
    }
}

@end

#pragma mark - P3DModelViewerController

@interface P3DModelViewerController ()
@property (nonatomic, strong) P3DMesh *mesh;
@property (nonatomic, strong, nullable) UIView *sceneView;      // SCNView on iOS 8+
@property (nonatomic, strong, nullable) id modelNode;           // SCNNode on iOS 8+
@property (nonatomic, strong, nullable) id meshMaterial;        // SCNMaterial on iOS 8+
@property (nonatomic, strong, nullable) P3DSoftware3DCanvas *softCanvas;
@property (nonatomic, strong, nullable) CADisplayLink *softLink;
@property (nonatomic, assign) P3DViewerStyle viewerStyle;
@property (nonatomic, assign) BOOL autoSpin;
@property (nonatomic, strong) UISegmentedControl *styleSegment;
@property (nonatomic, strong) UIButton *spinBtn;
@end

@implementation P3DModelViewerController

- (instancetype)initWithMesh:(P3DMesh *)mesh {
    self = [super init];
    if (self) {
        _mesh = mesh;
        _autoSpin = YES;
        _viewerStyle = P3DViewerStyleShaded;
        self.modalPresentationStyle = UIModalPresentationFullScreen;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = P3DColorHex(0x060913, 1.0);

    if (P3DIsAtLeastIOS(8.0) && NSClassFromString(@"SCNView") != nil) {
        [self setupSceneKitViewer];
    } else {
        [self setupSoftwareViewer];
    }
    [self setupOverlayChrome];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.softLink invalidate];
    self.softLink = nil;
}

- (void)setupSceneKitViewer {
    Class scnViewCls = NSClassFromString(@"SCNView");
    Class scnSceneCls = NSClassFromString(@"SCNScene");
    Class scnNodeCls = NSClassFromString(@"SCNNode");
    Class scnCamCls = NSClassFromString(@"SCNCamera");
    Class scnLightCls = NSClassFromString(@"SCNLight");
    if (!scnViewCls || !scnSceneCls || !scnNodeCls) {
        [self setupSoftwareViewer];
        return;
    }

    SCNView *sv = [[scnViewCls alloc] initWithFrame:self.view.bounds];
    sv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    sv.backgroundColor = P3DColorHex(0x060913, 1.0);
    sv.allowsCameraControl = YES;
    sv.autoenablesDefaultLighting = NO;
    sv.antialiasingMode = SCNAntialiasingModeMultisampling4X;
    [self.view addSubview:sv];
    self.sceneView = sv;

    SCNScene *scene = [scnSceneCls scene];
    sv.scene = scene;

    // Studio Camera
    SCNNode *camNode = [scnNodeCls node];
    camNode.camera = [scnCamCls camera];
    camNode.camera.zNear = 0.05;
    camNode.camera.zFar = 50.0;
    camNode.position = SCNVector3Make(0, 0, 1.85);
    [scene.rootNode addChildNode:camNode];

    // 3-Point Pura XMAGE Studio Lighting (Key, Rim Cyan, Ambient)
    SCNNode *keyNode = [scnNodeCls node];
    keyNode.light = [scnLightCls light];
    keyNode.light.type = SCNLightTypeOmni;
    keyNode.light.color = [UIColor colorWithWhite:1.0 alpha:1.0];
    keyNode.position = SCNVector3Make(1.8, 2.2, 2.4);
    [scene.rootNode addChildNode:keyNode];

    SCNNode *rimNode = [scnNodeCls node];
    rimNode.light = [scnLightCls light];
    rimNode.light.type = SCNLightTypeOmni;
    rimNode.light.color = P3DColorHex(0x4CC9FF, 1.0);
    rimNode.position = SCNVector3Make(-2.0, -1.2, 1.5);
    [scene.rootNode addChildNode:rimNode];

    SCNNode *ambNode = [scnNodeCls node];
    ambNode.light = [scnLightCls light];
    ambNode.light.type = SCNLightTypeAmbient;
    ambNode.light.color = [UIColor colorWithWhite:0.42 alpha:1.0];
    [scene.rootNode addChildNode:ambNode];

    [self rebuildSceneKitMeshNode];
}

- (void)rebuildSceneKitMeshNode {
    if (!self.sceneView || !self.mesh) return;
    SCNView *sv = (SCNView *)self.sceneView;
    if (self.modelNode) {
        [(SCNNode *)self.modelNode removeFromParentNode];
    }

    Class srcCls = NSClassFromString(@"SCNGeometrySource");
    Class elemCls = NSClassFromString(@"SCNGeometryElement");
    Class geomCls = NSClassFromString(@"SCNGeometry");
    Class matCls = NSClassFromString(@"SCNMaterial");
    Class nodeCls = NSClassFromString(@"SCNNode");
    Class actCls = NSClassFromString(@"SCNAction");
    if (!srcCls || !elemCls || !geomCls || !matCls || !nodeCls) return;

    NSUInteger vCount = self.mesh.vertexCount;
    const P3DVertex *verts = (const P3DVertex *)self.mesh.vertexData.bytes;

    NSMutableData *posData = [NSMutableData dataWithLength:vCount * sizeof(float) * 3];
    NSMutableData *nrmData = [NSMutableData dataWithLength:vCount * sizeof(float) * 3];
    NSMutableData *uvData  = [NSMutableData dataWithLength:vCount * sizeof(float) * 2];
    NSMutableData *colData = [NSMutableData dataWithLength:vCount * sizeof(float) * 3];

    float *pPtr = (float *)posData.mutableBytes;
    float *nPtr = (float *)nrmData.mutableBytes;
    float *tPtr = (float *)uvData.mutableBytes;
    float *cPtr = (float *)colData.mutableBytes;

    for (NSUInteger i = 0; i < vCount; i++) {
        pPtr[i * 3 + 0] = verts[i].x;  pPtr[i * 3 + 1] = verts[i].y;  pPtr[i * 3 + 2] = verts[i].z;
        nPtr[i * 3 + 0] = verts[i].nx; nPtr[i * 3 + 1] = verts[i].ny; nPtr[i * 3 + 2] = verts[i].nz;
        tPtr[i * 2 + 0] = verts[i].u;  tPtr[i * 2 + 1] = verts[i].v;
        cPtr[i * 3 + 0] = verts[i].r / 255.0f;
        cPtr[i * 3 + 1] = verts[i].g / 255.0f;
        cPtr[i * 3 + 2] = verts[i].b / 255.0f;
    }

    SCNGeometrySource *posSrc = [srcCls geometrySourceWithData:posData
                                                      semantic:SCNGeometrySourceSemanticVertex
                                                   vectorCount:vCount
                                               floatComponents:YES
                                           componentsPerVector:3
                                             bytesPerComponent:sizeof(float)
                                                    dataOffset:0
                                                    dataStride:sizeof(float) * 3];

    SCNGeometrySource *nrmSrc = [srcCls geometrySourceWithData:nrmData
                                                      semantic:SCNGeometrySourceSemanticNormal
                                                   vectorCount:vCount
                                               floatComponents:YES
                                           componentsPerVector:3
                                             bytesPerComponent:sizeof(float)
                                                    dataOffset:0
                                                    dataStride:sizeof(float) * 3];

    SCNGeometrySource *uvSrc  = [srcCls geometrySourceWithData:uvData
                                                      semantic:SCNGeometrySourceSemanticTexcoord
                                                   vectorCount:vCount
                                               floatComponents:YES
                                           componentsPerVector:2
                                             bytesPerComponent:sizeof(float)
                                                    dataOffset:0
                                                    dataStride:sizeof(float) * 2];

    SCNGeometrySource *colSrc = [srcCls geometrySourceWithData:colData
                                                      semantic:SCNGeometrySourceSemanticColor
                                                   vectorCount:vCount
                                               floatComponents:YES
                                           componentsPerVector:3
                                             bytesPerComponent:sizeof(float)
                                                    dataOffset:0
                                                    dataStride:sizeof(float) * 3];

    SCNGeometryElement *elem = nil;
    if (self.viewerStyle == P3DViewerStylePoints) {
        NSMutableData *ptIdx = [NSMutableData dataWithLength:vCount * sizeof(uint32_t)];
        uint32_t *pi = (uint32_t *)ptIdx.mutableBytes;
        for (NSUInteger i = 0; i < vCount; i++) pi[i] = (uint32_t)i;
        elem = [elemCls geometryElementWithData:ptIdx
                                  primitiveType:SCNGeometryPrimitiveTypePoint
                                 primitiveCount:vCount
                                  bytesPerIndex:sizeof(uint32_t)];
        if ([elem respondsToSelector:NSSelectorFromString(@"setPointSize:")]) {
            [elem setValue:@3.2 forKey:@"pointSize"];
        }
    } else {
        elem = [elemCls geometryElementWithData:self.mesh.indexData
                                  primitiveType:SCNGeometryPrimitiveTypeTriangles
                                 primitiveCount:self.mesh.triangleCount
                                  bytesPerIndex:sizeof(uint32_t)];
    }

    SCNGeometry *geom = [geomCls geometryWithSources:@[posSrc, nrmSrc, uvSrc, colSrc] elements:@[elem]];
    SCNMaterial *mat = [matCls material];
    mat.doubleSided = YES;

    if (self.viewerStyle == P3DViewerStyleHologram) {
        mat.diffuse.contents = P3DColorHex(0x1BD8FF, 0.78);
        mat.emission.contents = P3DColorHex(0x0B84FF, 0.45);
        mat.specular.contents = [UIColor whiteColor];
        mat.transparency = 0.88;
        if ([mat respondsToSelector:NSSelectorFromString(@"setFillMode:")]) {
            [mat setValue:@0 forKey:@"fillMode"];
        }
    } else if (self.viewerStyle == P3DViewerStyleWireframe) {
        mat.diffuse.contents = P3DColorHex(0x4EE8FF, 1.0);
        mat.emission.contents = P3DColorHex(0x16B3FF, 0.55);
        if ([mat respondsToSelector:NSSelectorFromString(@"setFillMode:")]) {
            // SCNFillModeLines = 1 (iOS 11+)
            [mat setValue:@1 forKey:@"fillMode"];
        }
    } else if (self.viewerStyle == P3DViewerStylePoints) {
        mat.diffuse.contents = [UIColor whiteColor];
        mat.lightingModelName = SCNLightingModelConstant;
    } else {
        mat.diffuse.contents = self.mesh.textureImage ?: [UIColor whiteColor];
        mat.specular.contents = [UIColor colorWithWhite:0.35 alpha:1.0];
        mat.shininess = 0.35;
    }

    geom.materials = @[mat];
    self.meshMaterial = mat;

    SCNNode *node = [nodeCls nodeWithGeometry:geom];
    [sv.scene.rootNode addChildNode:node];
    self.modelNode = node;

    if (self.autoSpin && actCls) {
        SCNAction *rot = [actCls rotateByX:0 y:M_PI * 2.0 z:0 duration:11.0];
        [node runAction:[actCls repeatActionForever:rot] forKey:@"pura3d_spin"];
    }
}

- (void)setupSoftwareViewer {
    self.softCanvas = [[P3DSoftware3DCanvas alloc] initWithFrame:self.view.bounds];
    self.softCanvas.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.softCanvas.mesh = self.mesh;
    [self.view addSubview:self.softCanvas];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleSoftPan:)];
    [self.softCanvas addGestureRecognizer:pan];
    UIPinchGestureRecognizer *pinch = [[UIPinchGestureRecognizer alloc] initWithTarget:self action:@selector(handleSoftPinch:)];
    [self.softCanvas addGestureRecognizer:pinch];

    self.softLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(tickSoftware:)];
    [self.softLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

- (void)handleSoftPan:(UIPanGestureRecognizer *)pan {
    CGPoint t = [pan translationInView:self.softCanvas];
    self.softCanvas.yaw += t.x * 0.012;
    self.softCanvas.pitch = MAX(-1.2, MIN(1.2, self.softCanvas.pitch + t.y * 0.012));
    [pan setTranslation:CGPointZero inView:self.softCanvas];
    [self.softCanvas setNeedsDisplay];
}

- (void)handleSoftPinch:(UIPinchGestureRecognizer *)pinch {
    self.softCanvas.zoom = MAX(0.4, MIN(3.0, self.softCanvas.zoom * pinch.scale));
    pinch.scale = 1.0;
    [self.softCanvas setNeedsDisplay];
}

- (void)tickSoftware:(CADisplayLink *)link {
    if (self.autoSpin) {
        self.softCanvas.yaw += 0.014;
        [self.softCanvas setNeedsDisplay];
    }
}

- (void)setupOverlayChrome {
    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;
    CGFloat topY = 48.0;

    // Header bar
    UIView *header = P3DMakeGlassView(CGRectMake(14, topY, w - 28, 52), 18.0);
    header.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin;
    [self.view addSubview:header];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(8, 8, 66, 36);
    [closeBtn setTitle:@"Đóng" forState:UIControlStateNormal];
    [closeBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:14.0];
    [closeBtn addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:closeBtn];

    UILabel *titleLbl = [[UILabel alloc] initWithFrame:CGRectMake(76, 6, header.bounds.size.width - 152, 20)];
    titleLbl.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    titleLbl.text = self.mesh.modeLabel ?: @"Pura 90 3D Model";
    titleLbl.textColor = [UIColor whiteColor];
    titleLbl.font = [UIFont boldSystemFontOfSize:14.0];
    titleLbl.textAlignment = NSTextAlignmentCenter;
    [header addSubview:titleLbl];

    UILabel *subLbl = [[UILabel alloc] initWithFrame:CGRectMake(76, 26, header.bounds.size.width - 152, 18)];
    subLbl.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    subLbl.text = [NSString stringWithFormat:@"%lu đỉnh · %lu tam giác",
                   (unsigned long)self.mesh.vertexCount, (unsigned long)self.mesh.triangleCount];
    subLbl.textColor = P3DColorHex(0x8DD8FF, 0.95);
    subLbl.font = [UIFont systemFontOfSize:11.5];
    subLbl.textAlignment = NSTextAlignmentCenter;
    [header addSubview:subLbl];

    UIButton *exportBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    exportBtn.frame = CGRectMake(header.bounds.size.width - 74, 8, 66, 36);
    exportBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [exportBtn setTitle:@"Xuất 3D" forState:UIControlStateNormal];
    [exportBtn setTitleColor:P3DColorHex(0xFFD166, 1.0) forState:UIControlStateNormal];
    exportBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13.5];
    [exportBtn addTarget:self action:@selector(exportTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:exportBtn];

    // Bottom Dock
    UIView *dock = P3DMakeGlassView(CGRectMake(14, h - 122, w - 28, 92), 20.0);
    dock.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
    [self.view addSubview:dock];

    self.styleSegment = [[UISegmentedControl alloc] initWithItems:@[@"Thực tế", @"Hologram", @"Lưới", @"Đám mây"]];
    self.styleSegment.frame = CGRectMake(12, 12, dock.bounds.size.width - 24, 32);
    self.styleSegment.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.styleSegment.selectedSegmentIndex = 0;
    self.styleSegment.tintColor = P3DColorHex(0x36C5FF, 1.0);
    [self.styleSegment setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor whiteColor]} forState:UIControlStateNormal];
    [self.styleSegment addTarget:self action:@selector(styleChanged:) forControlEvents:UIControlEventValueChanged];
    [dock addSubview:self.styleSegment];

    self.spinBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.spinBtn.frame = CGRectMake(12, 50, dock.bounds.size.width - 24, 32);
    self.spinBtn.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [self.spinBtn setTitle:@"⟳ Đang xoay 360° (Chạm để dừng)" forState:UIControlStateNormal];
    [self.spinBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.spinBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
    self.spinBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    self.spinBtn.layer.cornerRadius = 10.0;
    [self.spinBtn addTarget:self action:@selector(toggleSpin) forControlEvents:UIControlEventTouchUpInside];
    [dock addSubview:self.spinBtn];
}

- (void)styleChanged:(UISegmentedControl *)seg {
    P3DHaptic(0);
    self.viewerStyle = (P3DViewerStyle)seg.selectedSegmentIndex;
    if (self.sceneView) {
        [self rebuildSceneKitMeshNode];
    } else if (self.softCanvas) {
        self.softCanvas.style = self.viewerStyle;
        [self.softCanvas setNeedsDisplay];
    }
}

- (void)toggleSpin {
    P3DHaptic(0);
    self.autoSpin = !self.autoSpin;
    [self.spinBtn setTitle:(self.autoSpin ? @"⟳ Đang xoay 360° (Chạm để dừng)" : @"▶ Tiếp tục xoay 360°")
                  forState:UIControlStateNormal];
    if (self.modelNode) {
        SCNNode *node = (SCNNode *)self.modelNode;
        if (self.autoSpin) {
            Class actCls = NSClassFromString(@"SCNAction");
            SCNAction *rot = [actCls rotateByX:0 y:M_PI * 2.0 z:0 duration:11.0];
            [node runAction:[actCls repeatActionForever:rot] forKey:@"pura3d_spin"];
        } else {
            [node removeActionForKey:@"pura3d_spin"];
        }
    }
}

- (void)exportTapped {
    P3DHaptic(1);
    if (!NSClassFromString(@"UIAlertController")) {
        // iOS 7 direct OBJ export fallback (no UIAlertController on iOS 7)
        [self runExportFormat:1];
        return;
    }
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Xuất mô hình 3D (Pura3D)"
                                                                   message:@"Chọn định dạng để lưu & chia sẻ mô hình 3D"
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"Xuất Apple AR (.usdz / AR Quick Look)"
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *a) {
        [weakSelf runExportFormat:0];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Xuất Wavefront 3D (.obj + .mtl + Texture)"
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *a) {
        [weakSelf runExportFormat:1];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Xuất Point Cloud & Mesh (.ply)"
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *a) {
        [weakSelf runExportFormat:2];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.sourceView = self.view;
        sheet.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width - 80, 70, 40, 40);
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)runExportFormat:(NSInteger)fmt {
    P3DShowToast(@"Đang xuất tệp mô hình 3D…");
    NSString *stem = [NSString stringWithFormat:@"Pura3D_Scan_%.0f", [[NSDate date] timeIntervalSince1970]];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSURL *url = nil;
        if (fmt == 0) url = [P3DExporter exportUSDZFromMesh:self.mesh baseName:stem];
        else if (fmt == 1) url = [P3DExporter exportOBJFromMesh:self.mesh baseName:stem];
        else url = [P3DExporter exportPLYFromMesh:self.mesh baseName:stem];

        P3DOnMain(^{
            if (!url) {
                P3DShowToast(@"Không thể xuất tệp 3D.");
                return;
            }
            P3DShowToast([NSString stringWithFormat:@"Đã lưu: %@", url.lastPathComponent]);
            UIActivityViewController *avc = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
            if ([avc respondsToSelector:@selector(popoverPresentationController)]) {
                id pop = [avc valueForKey:@"popoverPresentationController"];
                if (pop) {
                    [pop setValue:self.view forKey:@"sourceView"];
                    [pop setValue:[NSValue valueWithCGRect:CGRectMake(self.view.bounds.size.width * 0.5, 100, 10, 10)] forKey:@"sourceRect"];
                }
            }
            [self presentViewController:avc animated:YES completion:nil];
        });
    });
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
