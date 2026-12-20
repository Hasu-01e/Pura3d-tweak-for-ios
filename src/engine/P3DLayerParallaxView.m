#import "P3DLayerParallaxView.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

static const int kP3DPlaneCount = 4;

@interface P3DLayerParallaxView ()
@property (nonatomic, strong) UIView *stageView;
@property (nonatomic, strong) NSArray<UIImageView *> *planeViews;
@property (nonatomic, strong) CAGradientLayer *specularLayer;
@property (nonatomic, strong) UIImage *sourceImage;
@property (nonatomic, strong) NSArray<UIImage *> *planeImages;
@property (nonatomic, assign) CGPoint lastTilt;
@property (nonatomic, assign) CGFloat lastDolly;
@end

@implementation P3DLayerParallaxView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _depthIntensity = 1.05;
        _focusPlane = 0.55;
        _enableDynamicLighting = YES;
        self.backgroundColor = [UIColor colorWithRed:0.02 green:0.025 blue:0.04 alpha:1.0];
        self.clipsToBounds = YES;

        _stageView = [[UIView alloc] initWithFrame:self.bounds];
        _stageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:_stageView];

        NSMutableArray<UIImageView *> *views = [NSMutableArray arrayWithCapacity:kP3DPlaneCount];
        for (int i = 0; i < kP3DPlaneCount; i++) {
            UIImageView *iv = [[UIImageView alloc] initWithFrame:self.bounds];
            iv.contentMode = UIViewContentModeScaleAspectFit;
            iv.clipsToBounds = NO;
            [_stageView addSubview:iv];
            [views addObject:iv];
        }
        _planeViews = [views copy];

        _specularLayer = [CAGradientLayer layer];
        _specularLayer.colors = @[
            (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
            (id)[UIColor colorWithRed:0.85 green:0.95 blue:1.0 alpha:0.14].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor
        ];
        _specularLayer.locations = @[@0.0, @0.5, @1.0];
        _specularLayer.startPoint = CGPointMake(0.0, 0.0);
        _specularLayer.endPoint = CGPointMake(1.0, 1.0);
        [self.layer addSublayer:_specularLayer];
    }
    return self;
}

- (void)setAspectFill:(BOOL)aspectFill {
    _aspectFill = aspectFill;
    UIViewContentMode mode = aspectFill ? UIViewContentModeScaleAspectFill : UIViewContentModeScaleAspectFit;
    for (UIImageView *iv in self.planeViews) {
        iv.contentMode = mode;
    }
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.stageView.frame = self.bounds;
    // Slight overscan (1.08x) hides edges cleanly during tilt shifts
    CGRect expanded = CGRectInset(self.bounds, -self.bounds.size.width * 0.04, -self.bounds.size.height * 0.04);
    for (UIImageView *iv in self.planeViews) {
        iv.layer.transform = CATransform3DIdentity;
        iv.frame = expanded;
    }
    self.specularLayer.frame = self.bounds;
    [self renderWithTilt:self.lastTilt dolly:self.lastDolly];
}

- (NSArray<UIImage *> *)sliceImage:(UIImage *)image withDepth:(UIImage *)depthMap {
    if (!image.CGImage || !depthMap.CGImage) return @[];
    size_t w = CGImageGetWidth(image.CGImage);
    size_t h = CGImageGetHeight(image.CGImage);
    const size_t maxDim = 960;
    if (w > maxDim || h > maxDim) {
        double r = (double)maxDim / (double)MAX(w, h);
        w = (size_t)MAX(32, floor(w * r));
        h = (size_t)MAX(32, floor(h * r));
    }

    size_t count = w * h;
    uint8_t *rgba = (uint8_t *)calloc(count * 4, 1);
    uint8_t *depth = (uint8_t *)calloc(count, 1);
    if (!rgba || !depth) { free(rgba); free(depth); return @[]; }

    CGColorSpaceRef rgbCS = CGColorSpaceCreateDeviceRGB();
    CGContextRef rgbCtx = CGBitmapContextCreate(rgba, w, h, 8, w * 4, rgbCS, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGContextDrawImage(rgbCtx, CGRectMake(0, 0, w, h), image.CGImage);
    CGContextRelease(rgbCtx);

    CGColorSpaceRef grayCS = CGColorSpaceCreateDeviceGray();
    CGContextRef gCtx = CGBitmapContextCreate(depth, w, h, 8, w, grayCS, kCGImageAlphaNone);
    CGContextDrawImage(gCtx, CGRectMake(0, 0, w, h), depthMap.CGImage);
    CGContextRelease(gCtx);
    CGColorSpaceRelease(grayCS);

    // 4 overlapping depth bands: plane 0 is full opaque base background so zero holes ever appear!
    const float bandMin[kP3DPlaneCount] = { 0.00f, 0.28f, 0.54f, 0.76f };
    const float feather = 0.14f;

    NSMutableArray<UIImage *> *slices = [NSMutableArray arrayWithCapacity:kP3DPlaneCount];
    uint8_t *outBuf = (uint8_t *)malloc(count * 4);
    if (outBuf) {
        for (int p = 0; p < kP3DPlaneCount; p++) {
            for (size_t i = 0; i < count; i++) {
                float d = (float)depth[i] / 255.0f;
                float a = 1.0f;
                if (p > 0) {
                    float t = (d - (bandMin[p] - feather)) / feather;
                    if (t < 0.0f) t = 0.0f;
                    if (t > 1.0f) t = 1.0f;
                    a = t * t * (3.0f - 2.0f * t);
                }
                size_t o = i * 4;
                outBuf[o + 0] = (uint8_t)(rgba[o + 0] * a);
                outBuf[o + 1] = (uint8_t)(rgba[o + 1] * a);
                outBuf[o + 2] = (uint8_t)(rgba[o + 2] * a);
                outBuf[o + 3] = (uint8_t)(255.0f * a);
            }
            CGContextRef pCtx = CGBitmapContextCreate(outBuf, w, h, 8, w * 4, rgbCS, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
            CGImageRef cg = pCtx ? CGBitmapContextCreateImage(pCtx) : NULL;
            if (pCtx) CGContextRelease(pCtx);
            if (cg) {
                [slices addObject:[UIImage imageWithCGImage:cg scale:1.0 orientation:UIImageOrientationUp]];
                CGImageRelease(cg);
            }
        }
        free(outBuf);
    }

    CGColorSpaceRelease(rgbCS);
    free(rgba);
    free(depth);
    return slices;
}

- (void)setImage:(UIImage *)image depthMap:(UIImage *)depthMap {
    self.sourceImage = image;
    self.planeImages = [self sliceImage:image withDepth:depthMap];
    for (int i = 0; i < kP3DPlaneCount; i++) {
        self.planeViews[i].image = (i < (int)self.planeImages.count) ? self.planeImages[i] : nil;
    }
    [self renderWithTilt:self.lastTilt dolly:self.lastDolly];
}

- (void)renderWithTilt:(CGPoint)tilt dolly:(CGFloat)dolly {
    self.lastTilt = tilt;
    self.lastDolly = dolly;
    if (self.planeViews.count < kP3DPlaneCount) return;

    CGFloat w = MAX(1.0, self.bounds.size.width);
    CGFloat h = MAX(1.0, self.bounds.size.height);
    CGFloat maxShift = MIN(w, h) * 0.048 * self.depthIntensity;

    const CGFloat planeDepth[kP3DPlaneCount] = { 0.12, 0.42, 0.72, 0.96 };

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (int i = 0; i < kP3DPlaneCount; i++) {
        CGFloat rel = planeDepth[i] - self.focusPlane;
        CGFloat tx = tilt.x * maxShift * rel;
        CGFloat ty = tilt.y * maxShift * rel;
        CGFloat scale = 1.0 + dolly * (0.04 + planeDepth[i] * 0.14 * self.depthIntensity);

        CATransform3D t = CATransform3DIdentity;
        t.m34 = -1.0 / 640.0;
        t = CATransform3DTranslate(t, tx, ty, 0.0);
        t = CATransform3DRotate(t, -tilt.x * 0.075 * self.depthIntensity, 0.0, 1.0, 0.0);
        t = CATransform3DRotate(t,  tilt.y * 0.075 * self.depthIntensity, 1.0, 0.0, 0.0);
        t = CATransform3DScale(t, scale, scale, 1.0);
        self.planeViews[i].layer.transform = t;
    }

    self.specularLayer.hidden = !self.enableDynamicLighting;
    if (self.enableDynamicLighting) {
        CGFloat mag = MIN(1.0, hypot(tilt.x, tilt.y));
        self.specularLayer.opacity = (float)(mag * 0.65);
        self.specularLayer.startPoint = CGPointMake(0.5 - tilt.x * 0.45, 0.5 - tilt.y * 0.45);
        self.specularLayer.endPoint   = CGPointMake(0.5 + tilt.x * 0.45, 0.5 + tilt.y * 0.45);
    }
    [CATransaction commit];
}

- (UIImage *)snapshotFrameAtTilt:(CGPoint)tilt dolly:(CGFloat)dolly size:(CGSize)size {
    if (self.planeImages.count == 0) return self.sourceImage;
    CGFloat w = MAX(32.0, floor(size.width));
    CGFloat h = MAX(32.0, floor(size.height));
    CGFloat maxShift = MIN(w, h) * 0.048 * self.depthIntensity;
    const CGFloat planeDepth[kP3DPlaneCount] = { 0.12, 0.42, 0.72, 0.96 };

    UIGraphicsBeginImageContextWithOptions(CGSizeMake(w, h), YES, 1.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    [[UIColor blackColor] setFill];
    CGContextFillRect(ctx, CGRectMake(0, 0, w, h));

    for (NSUInteger i = 0; i < self.planeImages.count && i < (NSUInteger)kP3DPlaneCount; i++) {
        UIImage *img = self.planeImages[i];
        CGFloat rel = planeDepth[i] - self.focusPlane;
        CGFloat tx = tilt.x * maxShift * rel;
        CGFloat ty = tilt.y * maxShift * rel;
        CGFloat scale = 1.06 + dolly * (0.04 + planeDepth[i] * 0.14 * self.depthIntensity);

        CGFloat imgAspect = img.size.width / MAX(1.0, img.size.height);
        CGFloat viewAspect = w / h;
        CGFloat dw = w, dh = h;
        if (self.aspectFill ? (viewAspect > imgAspect) : (viewAspect < imgAspect)) {
            dh = w / imgAspect;
        } else {
            dw = h * imgAspect;
        }
        dw *= scale;
        dh *= scale;
        CGRect rect = CGRectMake((w - dw) * 0.5 + tx, (h - dh) * 0.5 + ty, dw, dh);
        [img drawInRect:rect];
    }
    UIImage *frame = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return frame;
}

@end
