#import "P3DParallaxContainerView.h"
#import "P3DMetalParallaxView.h"
#import "P3DLayerParallaxView.h"
#import "P3DCompat.h"
#import <CoreMotion/CoreMotion.h>
#import <math.h>

@interface P3DParallaxContainerView () <UIGestureRecognizerDelegate>
@property (nonatomic, strong, nullable) P3DMetalParallaxView *metalView;
@property (nonatomic, strong, nullable) P3DLayerParallaxView *layerView;
@property (nonatomic, strong) CMMotionManager *motionManager;
@property (nonatomic, strong) CADisplayLink *displayLink;
@property (nonatomic, strong) UIPanGestureRecognizer *panGesture;
@property (nonatomic, strong, readwrite, nullable) UIImage *colorImage;
@property (nonatomic, strong, readwrite, nullable) UIImage *depthImage;

@property (nonatomic, assign) BOOL active;
@property (nonatomic, assign) BOOL hasGyroRef;
@property (nonatomic, assign) double refRoll;
@property (nonatomic, assign) double refPitch;
@property (nonatomic, assign) CGPoint currentTilt;
@property (nonatomic, assign) CGPoint targetTilt;
@property (nonatomic, assign) CGPoint touchTilt;
@property (nonatomic, assign) BOOL isDragging;
@property (nonatomic, assign) CGFloat currentDolly;
@property (nonatomic, assign) CFTimeInterval animPhase;
@property (nonatomic, assign) CFTimeInterval lastTickTime;
@end

@implementation P3DParallaxContainerView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor blackColor];
        self.clipsToBounds = YES;
        _interactiveTouchEnabled = YES;

        P3DPrefs *p = [P3DPrefs shared];
        _motionMode = p.defaultMotionMode;
        _depthIntensity = p.depthIntensity;
        _gyroSensitivity = p.gyroSensitivity;
        _focusPlane = p.focusPlane;
        _enableDynamicLighting = p.enableDynamicLighting;
        _enableDepthBokeh = p.enableDepthBokeh;
        _enableEdgeGlow = p.enableEdgeGlow;

        BOOL useMetal = [P3DMetalParallaxView isSupported] && (p.renderQuality != P3DRenderQualityLayer);
        if (useMetal) {
            _metalView = [[P3DMetalParallaxView alloc] initWithFrame:self.bounds];
            _metalView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            _metalView.ultraQuality = (p.renderQuality != P3DRenderQualitySmooth);
            [self addSubview:_metalView];
        } else {
            _layerView = [[P3DLayerParallaxView alloc] initWithFrame:self.bounds];
            _layerView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [self addSubview:_layerView];
        }

        _panGesture = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
        _panGesture.delegate = self;
        _panGesture.cancelsTouchesInView = NO;
        [self addGestureRecognizer:_panGesture];

        [self syncRendererProperties];
    }
    return self;
}

- (void)dealloc {
    [self pauseMotion];
}

- (BOOL)isUsingMetal {
    return (self.metalView != nil);
}

- (void)syncRendererProperties {
    if (self.metalView) {
        self.metalView.depthIntensity = self.depthIntensity;
        self.metalView.focusPlane = self.focusPlane;
        self.metalView.enableDynamicLighting = self.enableDynamicLighting;
        self.metalView.enableDepthBokeh = self.enableDepthBokeh;
        self.metalView.enableEdgeGlow = self.enableEdgeGlow;
        self.metalView.aspectFill = self.aspectFill;
        self.metalView.ultraQuality = ([P3DPrefs shared].renderQuality != P3DRenderQualitySmooth);
    }
    if (self.layerView) {
        self.layerView.depthIntensity = self.depthIntensity;
        self.layerView.focusPlane = self.focusPlane;
        self.layerView.enableDynamicLighting = self.enableDynamicLighting;
        self.layerView.aspectFill = self.aspectFill;
    }
}

- (void)applyPrefs:(P3DPrefs *)prefs {
    if (!prefs) return;
    self.depthIntensity = prefs.depthIntensity;
    self.gyroSensitivity = prefs.gyroSensitivity;
    self.focusPlane = prefs.focusPlane;
    self.enableDynamicLighting = prefs.enableDynamicLighting;
    self.enableDepthBokeh = prefs.enableDepthBokeh;
    self.enableEdgeGlow = prefs.enableEdgeGlow;
    [self syncRendererProperties];
}

- (void)setDepthIntensity:(CGFloat)depthIntensity {
    _depthIntensity = depthIntensity;
    [self syncRendererProperties];
}

- (void)setFocusPlane:(CGFloat)focusPlane {
    _focusPlane = focusPlane;
    [self syncRendererProperties];
}

- (void)setEnableDynamicLighting:(BOOL)enableDynamicLighting {
    _enableDynamicLighting = enableDynamicLighting;
    [self syncRendererProperties];
}

- (void)setEnableDepthBokeh:(BOOL)enableDepthBokeh {
    _enableDepthBokeh = enableDepthBokeh;
    [self syncRendererProperties];
}

- (void)setEnableEdgeGlow:(BOOL)enableEdgeGlow {
    _enableEdgeGlow = enableEdgeGlow;
    [self syncRendererProperties];
}

- (void)setAspectFill:(BOOL)aspectFill {
    _aspectFill = aspectFill;
    [self syncRendererProperties];
}

- (void)setInteractiveTouchEnabled:(BOOL)interactiveTouchEnabled {
    _interactiveTouchEnabled = interactiveTouchEnabled;
    self.panGesture.enabled = interactiveTouchEnabled;
}

- (void)loadImage:(UIImage *)image depthMap:(UIImage *)depthMap {
    self.colorImage = image;
    self.depthImage = depthMap;
    [self syncRendererProperties];
    if (self.metalView) {
        [self.metalView setImage:image depthMap:depthMap];
    } else {
        [self.layerView setImage:image depthMap:depthMap];
    }
    [self recenterGyroReference];
}

- (void)recenterGyroReference {
    self.hasGyroRef = NO;
}

- (void)startMotion {
    if (self.active) return;
    self.active = YES;
    self.lastTickTime = CACurrentMediaTime();
    self.hasGyroRef = NO;

    if (!self.motionManager) {
        self.motionManager = [[CMMotionManager alloc] init];
    }
    if (self.motionManager.isDeviceMotionAvailable && !self.motionManager.isDeviceMotionActive) {
        self.motionManager.deviceMotionUpdateInterval = 1.0 / 60.0;
        [self.motionManager startDeviceMotionUpdates];
    }

    if (!self.displayLink) {
        self.displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
        [self.displayLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    }
}

- (void)pauseMotion {
    self.active = NO;
    if (self.displayLink) {
        [self.displayLink invalidate];
        self.displayLink = nil;
    }
    if (self.motionManager.isDeviceMotionActive) {
        [self.motionManager stopDeviceMotionUpdates];
    }
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    if (!self.interactiveTouchEnabled) return;
    if (pan.state == UIGestureRecognizerStateBegan || pan.state == UIGestureRecognizerStateChanged) {
        self.isDragging = YES;
        CGPoint t = [pan translationInView:self];
        CGFloat normX = MAX(-1.25, MIN(1.25, t.x / MAX(80.0, self.bounds.size.width * 0.35)));
        CGFloat normY = MAX(-1.25, MIN(1.25, t.y / MAX(80.0, self.bounds.size.height * 0.35)));
        self.touchTilt = CGPointMake(normX, normY);
    } else {
        self.isDragging = NO;
        if (self.motionMode != P3DMotionModeTouch) {
            self.touchTilt = CGPointZero;
        }
    }
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    return (self.motionMode != P3DMotionModeTouch);
}

- (void)tick:(CADisplayLink *)link {
    if (!self.active) return;
    CFTimeInterval now = CACurrentMediaTime();
    CFTimeInterval dt = MIN(0.05, MAX(0.001, now - self.lastTickTime));
    self.lastTickTime = now;
    self.animPhase += dt;

    CGFloat invert = [P3DPrefs shared].invertParallaxAxis ? -1.0 : 1.0;
    CGFloat targetDolly = 0.0;

    if (self.isDragging || self.motionMode == P3DMotionModeTouch) {
        self.targetTilt = CGPointMake(self.touchTilt.x * invert, self.touchTilt.y * invert);
    } else if (self.motionMode == P3DMotionModeOrbit) {
        double a = self.animPhase * 1.45;
        self.targetTilt = CGPointMake(cos(a) * 0.88 * invert, sin(a) * 0.62 * invert);
        targetDolly = 0.12 + 0.10 * sin(a * 0.5);
    } else if (self.motionMode == P3DMotionModeWiggle) {
        double a = self.animPhase * 2.15;
        self.targetTilt = CGPointMake(sin(a) * 0.95 * invert, sin(a * 2.0) * 0.16 * invert);
    } else if (self.motionMode == P3DMotionModeDollyZoom) {
        double a = self.animPhase * 1.3;
        targetDolly = 0.5 * (1.0 - cos(a)); // Smooth 0 -> 1 -> 0 Vertigo zoom pulse
        self.targetTilt = CGPointMake(sin(a * 0.5) * 0.25 * invert, cos(a * 0.5) * 0.14 * invert);
    } else {
        // P3DMotionModeGyro: Pura 90 live tilt perspective shift
        CMDeviceMotion *dm = self.motionManager.deviceMotion;
        if (dm && dm.attitude) {
            double roll = dm.attitude.roll;
            double pitch = dm.attitude.pitch;
            if (!self.hasGyroRef) {
                self.refRoll = roll;
                self.refPitch = pitch;
                self.hasGyroRef = YES;
            }
            // Gentle auto-recenter drift so holding the phone in a new posture never pins to one edge
            double dRoll = roll - self.refRoll;
            double dPitch = pitch - self.refPitch;
            // Wrap angle delta into [-pi, pi]
            if (dRoll > M_PI) dRoll -= 2.0 * M_PI;
            if (dRoll < -M_PI) dRoll += 2.0 * M_PI;
            if (dPitch > M_PI) dPitch -= 2.0 * M_PI;
            if (dPitch < -M_PI) dPitch += 2.0 * M_PI;

            self.refRoll += dRoll * dt * 0.18;
            self.refPitch += dPitch * dt * 0.18;

            CGFloat sens = self.gyroSensitivity * 2.1;
            CGFloat tx = MAX(-1.15, MIN(1.15, dRoll * sens)) * invert;
            CGFloat ty = MAX(-1.15, MIN(1.15, dPitch * sens)) * invert;
            self.targetTilt = CGPointMake(tx, ty);
        } else {
            // Subtle breathing ambient drift if gyroscope unavailable (e.g. simulator)
            double a = self.animPhase * 0.9;
            self.targetTilt = CGPointMake(sin(a) * 0.42, cos(a * 0.7) * 0.28);
        }
    }

    // Critically damped smooth interpolation
    CGFloat alpha = MIN(1.0, [P3DPrefs shared].smoothingFactor * (dt * 60.0));
    self.currentTilt = CGPointMake(
        self.currentTilt.x + (self.targetTilt.x - self.currentTilt.x) * alpha,
        self.currentTilt.y + (self.targetTilt.y - self.currentTilt.y) * alpha
    );
    self.currentDolly += (targetDolly - self.currentDolly) * alpha;

    if (self.metalView) {
        [self.metalView renderWithTilt:self.currentTilt dolly:self.currentDolly];
    } else {
        [self.layerView renderWithTilt:self.currentTilt dolly:self.currentDolly];
    }
}

- (UIImage *)snapshotFrameAtTilt:(CGPoint)tilt dolly:(CGFloat)dolly size:(CGSize)size {
    if (self.metalView) {
        return [self.metalView snapshotFrameAtTilt:tilt dolly:dolly size:size];
    }
    return [self.layerView snapshotFrameAtTilt:tilt dolly:dolly size:size];
}

@end
