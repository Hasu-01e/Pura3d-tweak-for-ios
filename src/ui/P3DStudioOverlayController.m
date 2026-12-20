#import "P3DStudioOverlayController.h"
#import "P3DDepthEngine.h"
#import "P3DParallaxContainerView.h"
#import "P3DMeshBuilder.h"
#import "P3DModelViewerController.h"
#import "P3DExporter.h"
#import "P3DPrefs.h"
#import "P3DCompat.h"

@interface P3DStudioOverlayController ()
@property (nonatomic, strong, nullable) UIImage *inputImage;
@property (nonatomic, strong, nullable) NSData *inputRawData;
@property (nonatomic, strong, nullable) UIImage *secondaryImage;
@property (nonatomic, copy, nullable) NSString *assetID;
@property (nonatomic, strong, nullable) P3DSpatialRecord *existingRecord;

@property (nonatomic, strong, nullable) UIImage *resolvedImage;
@property (nonatomic, strong, nullable) UIImage *resolvedDepthMap;
@property (nonatomic, copy) NSString *depthSourceLabel;

@property (nonatomic, strong) P3DParallaxContainerView *parallaxView;
@property (nonatomic, strong) UIImageView *depthPeekView;
@property (nonatomic, strong) UILabel *badgeLabel;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UISegmentedControl *modeSegment;
@property (nonatomic, strong) UISlider *depthSlider;
@property (nonatomic, strong) UISlider *focusSlider;
@property (nonatomic, strong) UILabel *depthValueLabel;
@property (nonatomic, strong) UIButton *lightBtn;
@property (nonatomic, strong) UIButton *bokehBtn;
@property (nonatomic, strong) UIButton *peekBtn;
@property (nonatomic, assign) BOOL peekingDepth;
@end

@implementation P3DStudioOverlayController

- (instancetype)initWithImage:(UIImage *)image
                 rawImageData:(NSData *)rawData
               secondaryImage:(UIImage *)secondaryFrame
         photoAssetIdentifier:(NSString *)assetID {
    self = [super init];
    if (self) {
        _inputImage = image;
        _inputRawData = rawData;
        _secondaryImage = secondaryFrame;
        _assetID = [assetID copy];
        _depthSourceLabel = @"Đang phân tích chiều sâu…";
        self.modalPresentationStyle = UIModalPresentationFullScreen;
    }
    return self;
}

- (instancetype)initWithSpatialRecord:(P3DSpatialRecord *)record {
    self = [super init];
    if (self) {
        _existingRecord = record;
        _depthSourceLabel = record.depthSourceLabel ?: @"Pura3D Spatial";
        self.modalPresentationStyle = UIModalPresentationFullScreen;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = P3DColorHex(0x05070E, 1.0);

    self.parallaxView = [[P3DParallaxContainerView alloc] initWithFrame:self.view.bounds];
    self.parallaxView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.parallaxView.aspectFill = NO;
    [self.view addSubview:self.parallaxView];

    self.depthPeekView = [[UIImageView alloc] initWithFrame:self.view.bounds];
    self.depthPeekView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.depthPeekView.contentMode = UIViewContentModeScaleAspectFit;
    self.depthPeekView.backgroundColor = [UIColor blackColor];
    self.depthPeekView.alpha = 0.0;
    self.depthPeekView.userInteractionEnabled = NO;
    [self.view addSubview:self.depthPeekView];

    [self setupChrome];
    [self loadDepthAndRender];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.parallaxView startMotion];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.parallaxView pauseMotion];
}

- (void)setupChrome {
    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;

    // Top Pura 90 XMAGE Glass Bar
    UIView *topBar = P3DMakeGlassView(CGRectMake(14, 46, w - 28, 52), 18.0);
    topBar.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin;
    [self.view addSubview:topBar];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(8, 8, 60, 36);
    [closeBtn setTitle:@"Đóng" forState:UIControlStateNormal];
    [closeBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:14.0];
    [closeBtn addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [topBar addSubview:closeBtn];

    self.badgeLabel = [[UILabel alloc] initWithFrame:CGRectMake(72, 6, topBar.bounds.size.width - 144, 40)];
    self.badgeLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.badgeLabel.text = [NSString stringWithFormat:@"✦ PURA 90 · 3D DYNAMIC\n%@", self.depthSourceLabel];
    self.badgeLabel.textColor = [UIColor whiteColor];
    self.badgeLabel.font = [UIFont boldSystemFontOfSize:12.0];
    self.badgeLabel.textAlignment = NSTextAlignmentCenter;
    self.badgeLabel.numberOfLines = 2;
    [topBar addSubview:self.badgeLabel];

    self.peekBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.peekBtn.frame = CGRectMake(topBar.bounds.size.width - 70, 8, 62, 36);
    self.peekBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [self.peekBtn setTitle:@"Depth" forState:UIControlStateNormal];
    [self.peekBtn setTitleColor:P3DColorHex(0x6CE5FF, 1.0) forState:UIControlStateNormal];
    self.peekBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
    [self.peekBtn addTarget:self action:@selector(toggleDepthPeek) forControlEvents:UIControlEventTouchUpInside];
    [topBar addSubview:self.peekBtn];

    // Bottom XMAGE Studio Controls
    CGFloat dockH = 212.0;
    UIView *dock = P3DMakeGlassView(CGRectMake(12, h - dockH - 22, w - 24, dockH), 24.0);
    dock.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
    [self.view addSubview:dock];

    CGFloat innerW = dock.bounds.size.width - 24.0;

    // Row 1: Motion Preset Segment
    self.modeSegment = [[UISegmentedControl alloc] initWithItems:@[@"Gyro", @"Orbit", @"Wiggle", @"Dolly", @"Chạm"]];
    self.modeSegment.frame = CGRectMake(12, 12, innerW, 30);
    self.modeSegment.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.modeSegment.selectedSegmentIndex = (NSInteger)self.parallaxView.motionMode;
    self.modeSegment.tintColor = P3DColorHex(0xFFD166, 1.0);
    [self.modeSegment setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor whiteColor],
                                               NSFontAttributeName: [UIFont boldSystemFontOfSize:11.5]}
                                    forState:UIControlStateNormal];
    [self.modeSegment addTarget:self action:@selector(motionModeChanged:) forControlEvents:UIControlEventValueChanged];
    [dock addSubview:self.modeSegment];

    // Row 2: Depth Strength Slider
    self.depthValueLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 48, 124, 24)];
    self.depthValueLabel.text = [NSString stringWithFormat:@"Chiều sâu: %.1fx", self.parallaxView.depthIntensity];
    self.depthValueLabel.textColor = [UIColor colorWithWhite:0.92 alpha:1.0];
    self.depthValueLabel.font = [UIFont boldSystemFontOfSize:12.0];
    [dock addSubview:self.depthValueLabel];

    self.depthSlider = [[UISlider alloc] initWithFrame:CGRectMake(140, 46, innerW - 128, 28)];
    self.depthSlider.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.depthSlider.minimumValue = 0.2;
    self.depthSlider.maximumValue = 2.5;
    self.depthSlider.value = (float)self.parallaxView.depthIntensity;
    self.depthSlider.minimumTrackTintColor = P3DColorHex(0xFFD166, 1.0);
    [self.depthSlider addTarget:self action:@selector(depthSliderChanged:) forControlEvents:UIControlEventValueChanged];
    [dock addSubview:self.depthSlider];

    // Row 3: Focus Plane Slider
    UILabel *focusLbl = [[UILabel alloc] initWithFrame:CGRectMake(14, 78, 124, 24)];
    focusLbl.text = @"Mặt phẳng nét:";
    focusLbl.textColor = [UIColor colorWithWhite:0.85 alpha:1.0];
    focusLbl.font = [UIFont systemFontOfSize:12.0];
    [dock addSubview:focusLbl];

    self.focusSlider = [[UISlider alloc] initWithFrame:CGRectMake(140, 76, innerW - 128, 28)];
    self.focusSlider.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.focusSlider.minimumValue = 0.05;
    self.focusSlider.maximumValue = 0.95;
    self.focusSlider.value = (float)self.parallaxView.focusPlane;
    self.focusSlider.minimumTrackTintColor = P3DColorHex(0x36C5FF, 1.0);
    [self.focusSlider addTarget:self action:@selector(focusSliderChanged:) forControlEvents:UIControlEventValueChanged];
    [dock addSubview:self.focusSlider];

    // Row 4: Effect Chips (Light, Bokeh, Recenter)
    CGFloat chipW = (innerW - 16.0) / 3.0;
    self.lightBtn = [self makeChipButton:@"☀ Ánh sáng 3D" frame:CGRectMake(12, 114, chipW, 34) active:self.parallaxView.enableDynamicLighting];
    [self.lightBtn addTarget:self action:@selector(toggleLight) forControlEvents:UIControlEventTouchUpInside];
    [dock addSubview:self.lightBtn];

    self.bokehBtn = [self makeChipButton:@"◎ Bokeh sâu" frame:CGRectMake(12 + chipW + 8, 114, chipW, 34) active:self.parallaxView.enableDepthBokeh];
    [self.bokehBtn addTarget:self action:@selector(toggleBokeh) forControlEvents:UIControlEventTouchUpInside];
    [dock addSubview:self.bokehBtn];

    UIButton *recenterBtn = [self makeChipButton:@"⌖ Tâm Gyro" frame:CGRectMake(12 + (chipW + 8) * 2, 114, chipW, 34) active:NO];
    [recenterBtn addTarget:self action:@selector(recenterTapped) forControlEvents:UIControlEventTouchUpInside];
    [dock addSubview:recenterBtn];

    // Row 5: Action Buttons (3D Model, Export MP4, 3D LockScreen Wallpaper)
    UIButton *meshBtn = [self makeActionButton:@"🧊 Mô hình 3D" color:P3DColorHex(0x6E56CF, 0.92) frame:CGRectMake(12, 158, chipW, 40)];
    [meshBtn addTarget:self action:@selector(open3DModelTapped) forControlEvents:UIControlEventTouchUpInside];
    [dock addSubview:meshBtn];

    UIButton *mp4Btn = [self makeActionButton:@"🎬 Xuất MP4" color:P3DColorHex(0x0A84FF, 0.92) frame:CGRectMake(12 + chipW + 8, 158, chipW, 40)];
    [mp4Btn addTarget:self action:@selector(exportMP4Tapped) forControlEvents:UIControlEventTouchUpInside];
    [dock addSubview:mp4Btn];

    UIButton *wallBtn = [self makeActionButton:@"🔒 Nền Khóa 3D" color:P3DColorHex(0xD9822B, 0.94) frame:CGRectMake(12 + (chipW + 8) * 2, 158, chipW, 40)];
    [wallBtn addTarget:self action:@selector(setLockScreenTapped) forControlEvents:UIControlEventTouchUpInside];
    [dock addSubview:wallBtn];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhiteLarge];
    self.spinner.center = CGPointMake(w * 0.5, h * 0.44);
    self.spinner.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    self.spinner.hidesWhenStopped = YES;
    [self.view addSubview:self.spinner];
}

- (UIButton *)makeChipButton:(NSString *)title frame:(CGRect)frame active:(BOOL)active {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.frame = frame;
    btn.layer.cornerRadius = 10.0;
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:11.5];
    [btn setTitle:title forState:UIControlStateNormal];
    [self styleChip:btn active:active];
    return btn;
}

- (void)styleChip:(UIButton *)btn active:(BOOL)active {
    btn.backgroundColor = active ? P3DColorHex(0x36C5FF, 0.28) : [UIColor colorWithWhite:1.0 alpha:0.10];
    btn.layer.borderWidth = 1.0;
    btn.layer.borderColor = active ? P3DColorHex(0x6CE5FF, 0.85).CGColor : [UIColor colorWithWhite:1.0 alpha:0.16].CGColor;
    [btn setTitleColor:(active ? P3DColorHex(0x9CEBFF, 1.0) : [UIColor whiteColor]) forState:UIControlStateNormal];
}

- (UIButton *)makeActionButton:(NSString *)title color:(UIColor *)color frame:(CGRect)frame {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.frame = frame;
    btn.backgroundColor = color;
    btn.layer.cornerRadius = 13.0;
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:12.0];
    return btn;
}

- (void)loadDepthAndRender {
    if (self.existingRecord) {
        UIImage *img = [UIImage imageWithContentsOfFile:self.existingRecord.imagePath];
        UIImage *dep = [UIImage imageWithContentsOfFile:self.existingRecord.depthPath];
        if (img && dep) {
            self.resolvedImage = img;
            self.resolvedDepthMap = dep;
            self.depthSourceLabel = self.existingRecord.depthSourceLabel ?: @"Pura3D Spatial";
            [self applyResolvedMedia];
            return;
        }
    }

    if (!self.inputImage) return;
    [self.spinner startAnimating];

    // Check cached spatial bundle first if assetID matches
    if (self.assetID.length > 0) {
        P3DSpatialRecord *cached = [[P3DSpatialStore shared] recordForPhotoAssetIdentifier:self.assetID];
        if (cached) {
            UIImage *cImg = [UIImage imageWithContentsOfFile:cached.imagePath];
            UIImage *cDep = [UIImage imageWithContentsOfFile:cached.depthPath];
            if (cImg && cDep) {
                self.resolvedImage = cImg;
                self.resolvedDepthMap = cDep;
                self.depthSourceLabel = cached.depthSourceLabel ?: @"Pura3D Cached";
                [self.spinner stopAnimating];
                [self applyResolvedMedia];
                return;
            }
        }
    }

    __weak typeof(self) weakSelf = self;
    [[P3DDepthEngine shared] computeDepthForImage:self.inputImage
                                     rawImageData:self.inputRawData
                                   secondaryImage:self.secondaryImage
                                       completion:^(P3DDepthResult *result) {
        [weakSelf.spinner stopAnimating];
        if (!result) {
            P3DShowToast(@"Không thể trích xuất bản đồ chiều sâu cho ảnh này.");
            return;
        }
        weakSelf.resolvedImage = result.normalizedImage;
        weakSelf.resolvedDepthMap = result.depthImage;
        weakSelf.depthSourceLabel = result.sourceLabel ?: @"Monocular 3D";
        [weakSelf applyResolvedMedia];

        // Persist spatial pair in background vault so re-opening is instantaneous
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
            [[P3DSpatialStore shared] saveSpatialPhoto:result.normalizedImage
                                              depthMap:result.depthImage
                                      depthSourceLabel:result.sourceLabel
                                  photoAssetIdentifier:weakSelf.assetID];
        });
    }];
}

- (void)applyResolvedMedia {
    [self.parallaxView loadImage:self.resolvedImage depthMap:self.resolvedDepthMap];
    self.depthPeekView.image = self.resolvedDepthMap;
    NSString *rendererTag = self.parallaxView.isUsingMetal ? @"Metal POM" : @"3D Layer";
    self.badgeLabel.text = [NSString stringWithFormat:@"✦ PURA 90 · 3D DYNAMIC\n%@ · %@",
                            self.depthSourceLabel, rendererTag];
    [self.parallaxView startMotion];
}

#pragma mark - Controls

- (void)motionModeChanged:(UISegmentedControl *)seg {
    P3DHaptic(0);
    self.parallaxView.motionMode = (P3DMotionMode)seg.selectedSegmentIndex;
    [self.parallaxView recenterGyroReference];
}

- (void)depthSliderChanged:(UISlider *)slider {
    self.parallaxView.depthIntensity = slider.value;
    self.depthValueLabel.text = [NSString stringWithFormat:@"Chiều sâu: %.1fx", slider.value];
}

- (void)focusSliderChanged:(UISlider *)slider {
    self.parallaxView.focusPlane = slider.value;
}

- (void)toggleLight {
    P3DHaptic(0);
    self.parallaxView.enableDynamicLighting = !self.parallaxView.enableDynamicLighting;
    [self styleChip:self.lightBtn active:self.parallaxView.enableDynamicLighting];
}

- (void)toggleBokeh {
    P3DHaptic(0);
    self.parallaxView.enableDepthBokeh = !self.parallaxView.enableDepthBokeh;
    [self styleChip:self.bokehBtn active:self.parallaxView.enableDepthBokeh];
}

- (void)recenterTapped {
    P3DHaptic(0);
    [self.parallaxView recenterGyroReference];
    P3DShowToast(@"Đã định tâm lại cảm biến con quay hồi chuyển.");
}

- (void)toggleDepthPeek {
    P3DHaptic(0);
    self.peekingDepth = !self.peekingDepth;
    [UIView animateWithDuration:0.22 animations:^{
        self.depthPeekView.alpha = self.peekingDepth ? 1.0 : 0.0;
    }];
    [self.peekBtn setTitle:(self.peekingDepth ? @"Ảnh 3D" : @"Depth") forState:UIControlStateNormal];
}

- (void)open3DModelTapped {
    if (!self.resolvedImage || !self.resolvedDepthMap) return;
    P3DHaptic(1);
    [self.spinner startAnimating];
    UIImage *img = self.resolvedImage;
    UIImage *dep = self.resolvedDepthMap;
    P3DPrefs *p = [P3DPrefs shared];
    CGFloat depthMult = self.parallaxView.depthIntensity / 1.05;

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        P3DMesh *mesh = [P3DMeshBuilder buildReliefMeshFromImage:img
                                                        depthMap:dep
                                                  gridResolution:p.meshResolution
                                                     reliefScale:p.meshReliefScale * depthMult
                                                  closeBackShell:p.closeBackShell];
        P3DOnMain(^{
            [self.spinner stopAnimating];
            if (!mesh) {
                P3DShowToast(@"Không thể dựng mô hình 3D từ ảnh này.");
                return;
            }
            P3DModelViewerController *vc = [[P3DModelViewerController alloc] initWithMesh:mesh];
            [self presentViewController:vc animated:YES completion:nil];
        });
    });
}

- (void)exportMP4Tapped {
    if (!self.resolvedImage || !self.resolvedDepthMap) return;
    P3DHaptic(1);
    [self.spinner startAnimating];
    P3DShowToast(@"Đang kết xuất Video 3D Dynamic MP4…");

    CGFloat aspect = self.resolvedImage.size.width / MAX(1.0, self.resolvedImage.size.height);
    CGSize outSize = (aspect >= 1.0) ? CGSizeMake(1080, round(1080.0 / aspect)) : CGSizeMake(round(1080.0 * aspect), 1080);
    NSInteger fps = [P3DPrefs shared].exportAnimatedVideo60FPS ? 60 : 30;
    P3DMotionMode exportMode = (self.parallaxView.motionMode == P3DMotionModeGyro || self.parallaxView.motionMode == P3DMotionModeTouch)
        ? P3DMotionModeOrbit : self.parallaxView.motionMode;

    [P3DExporter exportAnimatedMP4FromParallaxView:self.parallaxView
                                              mode:exportMode
                                          duration:4.0
                                               fps:fps
                                        outputSize:outSize
                                          progress:nil
                                        completion:^(NSURL *videoURL, NSError *error) {
        [self.spinner stopAnimating];
        if (!videoURL) {
            P3DShowToast(@"Xuất video 3D thất bại.");
            return;
        }
        [P3DExporter saveVideoToPhotoLibrary:videoURL completion:^(BOOL success, NSError *saveErr) {
            P3DShowToast(success ? @"Đã lưu Video 3D Dynamic vào Thư viện Ảnh!" : @"Đã xuất MP4 vào bộ nhớ Pura3D.");
            UIActivityViewController *avc = [[UIActivityViewController alloc] initWithActivityItems:@[videoURL] applicationActivities:nil];
            if ([avc respondsToSelector:@selector(popoverPresentationController)]) {
                id pop = [avc valueForKey:@"popoverPresentationController"];
                if (pop) {
                    [pop setValue:self.view forKey:@"sourceView"];
                    [pop setValue:[NSValue valueWithCGRect:CGRectMake(self.view.bounds.size.width * 0.5, self.view.bounds.size.height - 90, 20, 20)] forKey:@"sourceRect"];
                }
            }
            [self presentViewController:avc animated:YES completion:nil];
        }];
    }];
}

- (void)setLockScreenTapped {
    if (!self.resolvedImage || !self.resolvedDepthMap) return;
    P3DHaptic(1);
    BOOL ok = [[P3DSpatialStore shared] setLockScreenWallpaperImage:self.resolvedImage depthMap:self.resolvedDepthMap];
    if (ok) {
        [P3DPrefs shared].enableLockScreen3DWallpaper = YES;
        [[P3DPrefs shared] synchronizeAndNotify];
        P3DShowToast(@"✦ Đã đặt làm Hình nền Màn hình khóa 3D (không cần Respring)!");
    } else {
        P3DShowToast(@"Không thể lưu hình nền 3D Khóa (kiểm tra quyền ghi).");
    }
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
