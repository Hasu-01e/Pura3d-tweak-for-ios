#import "P3DScannerController.h"
#import "P3DDepthEngine.h"
#import "P3DMeshBuilder.h"
#import "P3DModelViewerController.h"
#import "P3DSpatialStore.h"
#import "P3DPrefs.h"
#import "P3DCompat.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreMotion/CoreMotion.h>
#import <math.h>
#import <objc/message.h>

typedef NS_ENUM(NSInteger, P3DScanMode) {
    P3DScanModeOrbit360 = 0,
    P3DScanModeQuick3D  = 1,
    P3DScanModeLiDAR    = 2
};

static const int kP3DOrbitSectors = 18;

#pragma mark - Holographic 3D Scan Ring Overlay

@interface P3DScanRingView : UIView
@property (nonatomic, assign) uint32_t capturedMask; // Bitmask of captured 20-deg orbit sectors
@property (nonatomic, assign) CGFloat currentYawRad;
@property (nonatomic, assign) CGFloat laserPhase;
@property (nonatomic, assign) BOOL isScanning;
@end

@implementation P3DScanRingView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.userInteractionEnabled = NO;
    }
    return self;
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;

    CGPoint center = CGPointMake(rect.size.width * 0.5, rect.size.height * 0.48);
    CGFloat radius = MIN(rect.size.width, rect.size.height) * 0.34;

    // 1. Center holographic reticle frame
    CGRect box = CGRectMake(center.x - radius * 0.72, center.y - radius * 0.72, radius * 1.44, radius * 1.44);
    CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithRed:0.25 green:0.85 blue:1.0 alpha:0.35].CGColor);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextStrokeEllipseInRect(ctx, box);

    // 2. Animated holographic horizontal laser scan line inside reticle
    CGFloat ly = box.origin.y + (0.5 + 0.5 * sin(self.laserPhase * 2.6)) * box.size.height;
    CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithRed:0.15 green:0.92 blue:1.0 alpha:self.isScanning ? 0.88 : 0.42].CGColor);
    CGContextSetLineWidth(ctx, self.isScanning ? 2.4 : 1.3);
    CGContextMoveToPoint(ctx, box.origin.x + 12, ly);
    CGContextAddLineToPoint(ctx, CGRectGetMaxX(box) - 12, ly);
    CGContextStrokePath(ctx);

    // 3. 18-sector 360-degree orbit coverage ring (Pura 90 Object Scan guidance)
    CGFloat step = (CGFloat)(2.0 * M_PI / kP3DOrbitSectors);
    CGFloat gap = 0.055;
    for (int i = 0; i < kP3DOrbitSectors; i++) {
        CGFloat a0 = -M_PI_2 + i * step + gap;
        CGFloat a1 = -M_PI_2 + (i + 1) * step - gap;
        BOOL hit = ((self.capturedMask & (1u << i)) != 0);
        if (hit) {
            CGContextSetStrokeColorWithColor(ctx, P3DColorHex(0xFFD166, 0.96).CGColor);
            CGContextSetLineWidth(ctx, 6.0);
        } else {
            CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithWhite:1.0 alpha:0.26].CGColor);
            CGContextSetLineWidth(ctx, 3.2);
        }
        CGContextSetLineCap(ctx, kCGLineCapRound);
        CGContextAddArc(ctx, center.x, center.y, radius, a0, a1, 0);
        CGContextStrokePath(ctx);
    }

    // 4. Current live azimuth indicator dot
    CGFloat dotAngle = -M_PI_2 + self.currentYawRad;
    CGPoint dot = CGPointMake(center.x + cos(dotAngle) * (radius + 12.0),
                              center.y + sin(dotAngle) * (radius + 12.0));
    CGContextSetFillColorWithColor(ctx, P3DColorHex(0x36E2FF, 1.0).CGColor);
    CGContextFillEllipseInRect(ctx, CGRectMake(dot.x - 5, dot.y - 5, 10, 10));
}

@end

#pragma mark - P3DScannerController

@interface P3DScannerController () <AVCaptureVideoDataOutputSampleBufferDelegate>
@property (nonatomic, strong) AVCaptureSession *captureSession;
@property (nonatomic, strong) AVCaptureVideoPreviewLayer *previewLayer;
@property (nonatomic, strong) dispatch_queue_t videoQueue;
@property (nonatomic, strong, nullable) UIImage *latestVideoFrame;
@property (nonatomic, strong) id arSession; // ARSession on LiDAR Pro devices (weak-linked)
@property (nonatomic, strong) UIView *arPreviewView; // ARSCNView if LiDAR mode active
@property (nonatomic, strong) CMMotionManager *motionManager;
@property (nonatomic, strong) CADisplayLink *hudLink;

@property (nonatomic, strong) P3DScanRingView *ringView;
@property (nonatomic, strong) UISegmentedControl *modeSegment;
@property (nonatomic, strong) UILabel *telemetryLabel;
@property (nonatomic, strong) UILabel *hintLabel;
@property (nonatomic, strong) UIButton *captureButton;
@property (nonatomic, strong) UIButton *buildButton;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;

@property (nonatomic, assign) P3DScanMode scanMode;
@property (nonatomic, assign) BOOL isOrbitRecording;
@property (nonatomic, assign) double baseYaw;
@property (nonatomic, assign) BOOL hasBaseYaw;
@property (nonatomic, assign) NSTimeInterval lastAutoSampleTime;

@property (nonatomic, strong) NSMutableArray<UIImage *> *capturedFrames;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *capturedAngles;
@property (nonatomic, assign) uint32_t sectorMask;
@end

@implementation P3DScannerController

- (instancetype)init {
    self = [super init];
    if (self) {
        self.modalPresentationStyle = UIModalPresentationFullScreen;
        _capturedFrames = [NSMutableArray array];
        _capturedAngles = [NSMutableArray array];
        _scanMode = (P3DHasLiDARSupport() && [P3DPrefs shared].preferLiDARWhenAvailable) ? P3DScanModeLiDAR : P3DScanModeOrbit360;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];
    self.videoQueue = dispatch_queue_create("com.pura3d.scanner.video", DISPATCH_QUEUE_SERIAL);

    [self setupCameraFeed];
    [self setupHUD];
    [self startMotionAndHUD];
    [self applyCurrentScanMode];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.previewLayer.frame = self.view.bounds;
    self.arPreviewView.frame = self.view.bounds;
    self.ringView.frame = self.view.bounds;
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self teardownSensors];
}

- (void)teardownSensors {
    [self.hudLink invalidate];
    self.hudLink = nil;
    if (self.motionManager.isDeviceMotionActive) {
        [self.motionManager stopDeviceMotionUpdates];
    }
    if (self.captureSession.isRunning) {
        dispatch_async(self.videoQueue, ^{ [self.captureSession stopRunning]; });
    }
    if (self.arSession && [self.arSession respondsToSelector:NSSelectorFromString(@"pause")]) {
        ((void (*)(id, SEL))objc_msgSend)(self.arSession, NSSelectorFromString(@"pause"));
    }
}

- (void)setupCameraFeed {
    self.captureSession = [[AVCaptureSession alloc] init];
    if ([self.captureSession canSetSessionPreset:AVCaptureSessionPreset1280x720]) {
        self.captureSession.sessionPreset = AVCaptureSessionPreset1280x720;
    }

    AVCaptureDevice *cam = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
    if (cam) {
        NSError *err = nil;
        AVCaptureDeviceInput *input = [AVCaptureDeviceInput deviceInputWithDevice:cam error:&err];
        if (input && [self.captureSession canAddInput:input]) {
            [self.captureSession addInput:input];
        }
    }

    AVCaptureVideoDataOutput *output = [[AVCaptureVideoDataOutput alloc] init];
    output.videoSettings = @{ (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA) };
    output.alwaysDiscardsLateVideoFrames = YES;
    [output setSampleBufferDelegate:self queue:self.videoQueue];
    if ([self.captureSession canAddOutput:output]) {
        [self.captureSession addOutput:output];
    }

    self.previewLayer = [AVCaptureVideoPreviewLayer layerWithSession:self.captureSession];
    self.previewLayer.videoGravity = AVLayerVideoGravityResizeAspectFill;
    self.previewLayer.frame = self.view.bounds;
    [self.view.layer addSublayer:self.previewLayer];
}

- (void)startLiDARSessionIfAvailable {
    if (!P3DHasLiDARSupport()) return;
    Class arViewCls = NSClassFromString(@"ARSCNView");
    Class cfgCls = NSClassFromString(@"ARWorldTrackingConfiguration");
    if (!arViewCls || !cfgCls) return;

    if (!self.arPreviewView) {
        UIView *arV = [[arViewCls alloc] initWithFrame:self.view.bounds];
        arV.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self.view insertSubview:arV belowSubview:self.ringView];
        self.arPreviewView = arV;
        self.arSession = [arV valueForKey:@"session"];
    }
    self.arPreviewView.hidden = NO;

    id cfg = [[cfgCls alloc] init];
    SEL setRecon = NSSelectorFromString(@"setSceneReconstruction:");
    if ([cfg respondsToSelector:setRecon]) {
        ((void (*)(id, SEL, NSUInteger))objc_msgSend)(cfg, setRecon, 1); // ARSceneReconstructionMesh
    }
    if (self.arSession) {
        SEL runSel = NSSelectorFromString(@"runWithConfiguration:");
        if ([self.arSession respondsToSelector:runSel]) {
            ((void (*)(id, SEL, id))objc_msgSend)(self.arSession, runSel, cfg);
        }
    }
}

- (void)applyCurrentScanMode {
    if (self.scanMode == P3DScanModeLiDAR && P3DHasLiDARSupport()) {
        if (self.captureSession.isRunning) {
            dispatch_async(self.videoQueue, ^{ [self.captureSession stopRunning]; });
        }
        [self startLiDARSessionIfAvailable];
        self.hintLabel.text = @"Di chuyển chậm quanh vật thể để cảm biến LiDAR dựng lưới 3D thực";
        [self.captureButton setTitle:@"LiDAR" forState:UIControlStateNormal];
        self.buildButton.hidden = NO;
    } else {
        if (self.arSession && [self.arSession respondsToSelector:NSSelectorFromString(@"pause")]) {
            ((void (*)(id, SEL))objc_msgSend)(self.arSession, NSSelectorFromString(@"pause"));
        }
        self.arPreviewView.hidden = YES;
        if (!self.captureSession.isRunning) {
            dispatch_async(self.videoQueue, ^{ [self.captureSession startRunning]; });
        }
        if (self.scanMode == P3DScanModeQuick3D) {
            self.hintLabel.text = @"Đưa vật thể vào khung tròn rồi chạm Chụp để tạo mô hình 3D ngay";
            [self.captureButton setTitle:@"Chụp 3D" forState:UIControlStateNormal];
            self.buildButton.hidden = YES;
        } else {
            self.hintLabel.text = @"Chạm Bắt đầu rồi xoay quanh vật thể 360° cho đến khi vòng vàng đầy";
            [self.captureButton setTitle:(self.isOrbitRecording ? @"Dừng" : @"Quét 360°") forState:UIControlStateNormal];
            self.buildButton.hidden = (self.capturedFrames.count == 0);
        }
    }
}

- (void)setupHUD {
    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;

    self.ringView = [[P3DScanRingView alloc] initWithFrame:self.view.bounds];
    self.ringView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:self.ringView];

    // Top bar
    UIView *topBar = P3DMakeGlassView(CGRectMake(14, 48, w - 28, 52), 18.0);
    topBar.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin;
    [self.view addSubview:topBar];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(8, 8, 60, 36);
    [closeBtn setTitle:@"Đóng" forState:UIControlStateNormal];
    [closeBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:14.0];
    [closeBtn addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [topBar addSubview:closeBtn];

    self.telemetryLabel = [[UILabel alloc] initWithFrame:CGRectMake(72, 6, topBar.bounds.size.width - 144, 40)];
    self.telemetryLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.telemetryLabel.text = @"PURA 90 · 3D OBJECT SCANNER\n0/18 Góc · Sẵn sàng";
    self.telemetryLabel.textColor = [UIColor whiteColor];
    self.telemetryLabel.font = [UIFont boldSystemFontOfSize:12.0];
    self.telemetryLabel.textAlignment = NSTextAlignmentCenter;
    self.telemetryLabel.numberOfLines = 2;
    [topBar addSubview:self.telemetryLabel];

    UIButton *resetBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    resetBtn.frame = CGRectMake(topBar.bounds.size.width - 68, 8, 60, 36);
    resetBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [resetBtn setTitle:@"Xóa" forState:UIControlStateNormal];
    [resetBtn setTitleColor:P3DColorHex(0xFF7B7B, 1.0) forState:UIControlStateNormal];
    resetBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13.5];
    [resetBtn addTarget:self action:@selector(resetScan) forControlEvents:UIControlEventTouchUpInside];
    [topBar addSubview:resetBtn];

    // Hint pill
    self.hintLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, h - 224, w - 40, 36)];
    self.hintLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
    self.hintLabel.textColor = [UIColor whiteColor];
    self.hintLabel.font = [UIFont boldSystemFontOfSize:12.5];
    self.hintLabel.textAlignment = NSTextAlignmentCenter;
    self.hintLabel.numberOfLines = 2;
    self.hintLabel.shadowColor = [UIColor blackColor];
    self.hintLabel.shadowOffset = CGSizeMake(0, 1);
    [self.view addSubview:self.hintLabel];

    // Bottom Dock
    UIView *dock = P3DMakeGlassView(CGRectMake(14, h - 180, w - 28, 146), 24.0);
    dock.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
    [self.view addSubview:dock];

    NSArray *items = P3DHasLiDARSupport() ? @[@"Quét 360°", @"1-Chạm 3D", @"LiDAR Pro"] : @[@"Quét 360°", @"1-Chạm 3D"];
    self.modeSegment = [[UISegmentedControl alloc] initWithItems:items];
    self.modeSegment.frame = CGRectMake(12, 12, dock.bounds.size.width - 24, 30);
    self.modeSegment.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.modeSegment.selectedSegmentIndex = MIN((NSInteger)items.count - 1, (NSInteger)self.scanMode);
    self.modeSegment.tintColor = P3DColorHex(0xFFD166, 1.0);
    [self.modeSegment setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor whiteColor]} forState:UIControlStateNormal];
    [self.modeSegment addTarget:self action:@selector(modeChanged:) forControlEvents:UIControlEventValueChanged];
    [dock addSubview:self.modeSegment];

    self.captureButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.captureButton.frame = CGRectMake((dock.bounds.size.width - 82) * 0.5, 52, 82, 82);
    self.captureButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    self.captureButton.backgroundColor = P3DColorHex(0xFFD166, 0.94);
    [self.captureButton setTitleColor:P3DColorHex(0x0B0E17, 1.0) forState:UIControlStateNormal];
    self.captureButton.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
    self.captureButton.layer.cornerRadius = 41.0;
    self.captureButton.layer.borderWidth = 3.0;
    self.captureButton.layer.borderColor = [UIColor whiteColor].CGColor;
    [self.captureButton addTarget:self action:@selector(captureTapped) forControlEvents:UIControlEventTouchUpInside];
    [dock addSubview:self.captureButton];

    self.buildButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.buildButton.frame = CGRectMake(dock.bounds.size.width - 108, 70, 96, 44);
    self.buildButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    self.buildButton.backgroundColor = P3DColorHex(0x0A84FF, 0.92);
    [self.buildButton setTitle:@"Dựng 3D ➔" forState:UIControlStateNormal];
    [self.buildButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.buildButton.titleLabel.font = [UIFont boldSystemFontOfSize:13.5];
    self.buildButton.layer.cornerRadius = 14.0;
    self.buildButton.hidden = YES;
    [self.buildButton addTarget:self action:@selector(build3DModelTapped) forControlEvents:UIControlEventTouchUpInside];
    [dock addSubview:self.buildButton];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhiteLarge];
    self.spinner.center = CGPointMake(w * 0.5, h * 0.48);
    self.spinner.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    self.spinner.hidesWhenStopped = YES;
    [self.view addSubview:self.spinner];
}

- (void)startMotionAndHUD {
    self.motionManager = [[CMMotionManager alloc] init];
    if (self.motionManager.isDeviceMotionAvailable) {
        self.motionManager.deviceMotionUpdateInterval = 1.0 / 30.0;
        [self.motionManager startDeviceMotionUpdates];
    }
    self.hudLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(tickHUD:)];
    [self.hudLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

- (void)tickHUD:(CADisplayLink *)link {
    self.ringView.laserPhase += 0.04;
    self.ringView.isScanning = self.isOrbitRecording || (self.scanMode == P3DScanModeLiDAR);

    double relYaw = 0.0;
    CMDeviceMotion *dm = self.motionManager.deviceMotion;
    if (dm && dm.attitude) {
        double yaw = dm.attitude.yaw;
        if (!self.hasBaseYaw) {
            self.baseYaw = yaw;
            self.hasBaseYaw = YES;
        }
        relYaw = yaw - self.baseYaw;
        while (relYaw < 0) relYaw += 2.0 * M_PI;
        while (relYaw >= 2.0 * M_PI) relYaw -= 2.0 * M_PI;
    }
    self.ringView.currentYawRad = relYaw;
    self.ringView.capturedMask = self.sectorMask;
    [self.ringView setNeedsDisplay];

    // Auto-capture keyframes as user orbits around the object in 360° mode
    if (self.scanMode == P3DScanModeOrbit360 && self.isOrbitRecording) {
        int sector = ((int)floor(relYaw / (2.0 * M_PI) * kP3DOrbitSectors)) % kP3DOrbitSectors;
        NSTimeInterval now = CACurrentMediaTime();
        if (((self.sectorMask & (1u << sector)) == 0) && (now - self.lastAutoSampleTime > 0.35)) {
            UIImage *frame = nil;
            @synchronized (self) { frame = self.latestVideoFrame; }
            if (frame) {
                self.sectorMask |= (1u << sector);
                self.lastAutoSampleTime = now;
                [self.capturedFrames addObject:frame];
                [self.capturedAngles addObject:@(relYaw)];
                P3DHaptic(0);
                [self updateTelemetry];
                self.buildButton.hidden = NO;
                if (self.capturedFrames.count >= kP3DOrbitSectors) {
                    self.isOrbitRecording = NO;
                    [self build3DModelTapped];
                }
            }
        }
    }
}

- (void)updateTelemetry {
    NSUInteger cnt = self.capturedFrames.count;
    NSInteger pct = (NSInteger)MIN(100, round((double)cnt / (double)kP3DOrbitSectors * 100.0));
    self.telemetryLabel.text = [NSString stringWithFormat:@"PURA 90 · 3D OBJECT SCANNER\n%lu/%d Góc (%ld%%) · %@",
                                (unsigned long)cnt, kP3DOrbitSectors, (long)pct,
                                self.isOrbitRecording ? @"ĐANG QUÉT" : @"SẴN SÀNG"];
}

- (void)modeChanged:(UISegmentedControl *)seg {
    P3DHaptic(0);
    self.isOrbitRecording = NO;
    self.scanMode = (P3DScanMode)seg.selectedSegmentIndex;
    [self applyCurrentScanMode];
}

- (void)resetScan {
    P3DHaptic(0);
    self.isOrbitRecording = NO;
    self.sectorMask = 0;
    self.hasBaseYaw = NO;
    [self.capturedFrames removeAllObjects];
    [self.capturedAngles removeAllObjects];
    [self updateTelemetry];
    [self applyCurrentScanMode];
}

- (void)captureTapped {
    P3DHaptic(1);
    if (self.scanMode == P3DScanModeLiDAR) {
        [self build3DModelTapped];
        return;
    }

    if (self.scanMode == P3DScanModeQuick3D) {
        UIImage *frame = nil;
        @synchronized (self) { frame = self.latestVideoFrame; }
        if (!frame) {
            P3DShowToast(@"Đang khởi tạo camera… thử lại sau 1 giây.");
            return;
        }
        [self.capturedFrames removeAllObjects];
        [self.capturedAngles removeAllObjects];
        [self.capturedFrames addObject:frame];
        [self.capturedAngles addObject:@0.0];
        [self build3DModelTapped];
        return;
    }

    // Orbit 360° toggle OR manual sector sample
    if (!self.isOrbitRecording) {
        self.isOrbitRecording = YES;
        self.hasBaseYaw = NO;
        [self.captureButton setTitle:@"Dừng" forState:UIControlStateNormal];
        self.captureButton.backgroundColor = P3DColorHex(0xFF453A, 0.94);
        [self.captureButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        // Immediately capture sector 0 so user sees instant feedback
        UIImage *frame = nil;
        @synchronized (self) { frame = self.latestVideoFrame; }
        if (frame && self.capturedFrames.count == 0) {
            self.sectorMask |= 1u;
            [self.capturedFrames addObject:frame];
            [self.capturedAngles addObject:@0.0];
            self.buildButton.hidden = NO;
        }
    } else {
        self.isOrbitRecording = NO;
        [self.captureButton setTitle:@"Quét 360°" forState:UIControlStateNormal];
        self.captureButton.backgroundColor = P3DColorHex(0xFFD166, 0.94);
        [self.captureButton setTitleColor:P3DColorHex(0x0B0E17, 1.0) forState:UIControlStateNormal];
    }
    [self updateTelemetry];
}

- (void)build3DModelTapped {
    self.isOrbitRecording = NO;
    [self.spinner startAnimating];
    self.buildButton.enabled = NO;
    self.captureButton.enabled = NO;

    P3DScanMode mode = self.scanMode;
    NSArray<UIImage *> *framesCopy = [self.capturedFrames copy];
    NSArray<NSNumber *> *anglesCopy = [self.capturedAngles copy];
    id sessionRef = self.arSession;
    UIImage *fallbackFrame = nil;
    @synchronized (self) { fallbackFrame = self.latestVideoFrame; }

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        P3DMesh *mesh = nil;

        if (mode == P3DScanModeLiDAR && sessionRef) {
            id curFrame = [sessionRef valueForKey:@"currentFrame"];
            NSArray *anchors = [curFrame valueForKey:@"anchors"];
            mesh = [P3DMeshBuilder buildMeshFromARMeshAnchors:anchors fallbackImage:fallbackFrame];
        }

        if (!mesh && framesCopy.count > 0) {
            NSMutableArray<UIImage *> *depthMaps = [NSMutableArray arrayWithCapacity:framesCopy.count];
            for (UIImage *f in framesCopy) {
                P3DDepthResult *dr = [[P3DDepthEngine shared] synthesizeMonocularDepthForImage:f];
                if (dr.depthImage) {
                    [depthMaps addObject:dr.depthImage];
                }
            }
            if (framesCopy.count == 1 && depthMaps.count == 1) {
                P3DPrefs *p = [P3DPrefs shared];
                mesh = [P3DMeshBuilder buildReliefMeshFromImage:framesCopy.firstObject
                                                       depthMap:depthMaps.firstObject
                                                 gridResolution:p.meshResolution
                                                    reliefScale:p.meshReliefScale
                                                 closeBackShell:p.closeBackShell];
            } else if (depthMaps.count >= 2) {
                mesh = [P3DMeshBuilder buildMultiViewOrbitMeshFromFrames:framesCopy
                                                               depthMaps:depthMaps
                                                            azimuthRads:anglesCopy];
            }
        }

        P3DOnMain(^{
            [self.spinner stopAnimating];
            self.buildButton.enabled = YES;
            self.captureButton.enabled = YES;
            if (!mesh) {
                P3DShowToast(@"Chưa đủ dữ liệu góc quét. Hãy di chuyển thêm quanh vật thể!");
                return;
            }
            P3DModelViewerController *viewer = [[P3DModelViewerController alloc] initWithMesh:mesh];
            [self presentViewController:viewer animated:YES completion:nil];
        });
    });
}

#pragma mark - AVCaptureVideoDataOutputSampleBufferDelegate

- (void)captureOutput:(AVCaptureOutput *)output didOutputSampleBuffer:(CMSampleBufferRef)sampleBuffer fromConnection:(AVCaptureConnection *)connection {
    CVImageBufferRef pb = CMSampleBufferGetImageBuffer(sampleBuffer);
    if (!pb) return;
    CVPixelBufferLockBaseAddress(pb, kCVPixelBufferLock_ReadOnly);
    size_t w = CVPixelBufferGetWidth(pb);
    size_t h = CVPixelBufferGetHeight(pb);
    size_t bpr = CVPixelBufferGetBytesPerRow(pb);
    void *base = CVPixelBufferGetBaseAddress(pb);
    UIImage *img = nil;
    if (base && w > 16 && h > 16) {
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(base, w, h, 8, bpr, cs,
                                                 kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst);
        CGColorSpaceRelease(cs);
        CGImageRef cg = ctx ? CGBitmapContextCreateImage(ctx) : NULL;
        if (ctx) CGContextRelease(ctx);
        if (cg) {
            img = [UIImage imageWithCGImage:cg scale:1.0 orientation:UIImageOrientationRight];
            CGImageRelease(cg);
        }
    }
    CVPixelBufferUnlockBaseAddress(pb, kCVPixelBufferLock_ReadOnly);

    if (img) {
        @synchronized (self) {
            self.latestVideoFrame = [P3DDepthEngine uprightImage:img maxDimension:720.0];
        }
    }
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
