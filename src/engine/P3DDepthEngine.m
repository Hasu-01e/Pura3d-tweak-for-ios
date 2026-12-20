#import "P3DDepthEngine.h"
#import "P3DCompat.h"
#import <ImageIO/ImageIO.h>
#import <Accelerate/Accelerate.h>
#import <math.h>
#import <objc/message.h>

@protocol P3DVisionHandlerProto <NSObject>
- (instancetype)initWithCGImage:(CGImageRef)image options:(NSDictionary *)options;
- (BOOL)performRequests:(NSArray *)requests error:(NSError **)error;
@end

@implementation P3DDepthResult
@end

static inline float p3d_clampf(float v, float lo, float hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

/// Converts IEEE-754 half-precision float16 bits to float32 cleanly on all CPUs (armv7/arm64/arm64e).
static inline float p3d_half_to_float(uint16_t h) {
    uint32_t sign = (uint32_t)(h & 0x8000u) << 16;
    uint32_t exp  = (h & 0x7C00u) >> 10;
    uint32_t frac = (h & 0x03FFu);
    uint32_t bits = 0;
    if (exp == 0) {
        if (frac == 0) {
            bits = sign;
        } else {
            exp = 1;
            while ((frac & 0x0400u) == 0) {
                frac <<= 1;
                exp--;
            }
            frac &= 0x03FFu;
            bits = sign | ((exp + (127 - 15)) << 23) | (frac << 13);
        }
    } else if (exp == 31) {
        bits = sign | 0x7F800000u | (frac << 13);
    } else {
        bits = sign | ((exp + (127 - 15)) << 23) | (frac << 13);
    }
    float out = 0.0f;
    memcpy(&out, &bits, sizeof(float));
    return out;
}

/// Edge-preserving cross-bilateral smoothing guided by RGB luminance so depth snaps to silhouettes.
static void p3d_guided_smooth(const float *src, const float *guideLuma, float *dst, int w, int h, int radius, float sigmaRange) {
    const float inv2SigS = 1.0f / (2.0f * (float)(radius * radius) * 0.45f + 1e-4f);
    const float inv2SigR = 1.0f / (2.0f * sigmaRange * sigmaRange + 1e-5f);

    for (int y = 0; y < h; y++) {
        int y0 = y - radius; if (y0 < 0) y0 = 0;
        int y1 = y + radius; if (y1 >= h) y1 = h - 1;
        for (int x = 0; x < w; x++) {
            int x0 = x - radius; if (x0 < 0) x0 = 0;
            int x1 = x + radius; if (x1 >= w) x1 = w - 1;

            int cIdx = y * w + x;
            float centerL = guideLuma[cIdx];
            float sumW = 0.0f;
            float sumV = 0.0f;

            for (int ny = y0; ny <= y1; ny++) {
                float dy = (float)(ny - y);
                float wy = dy * dy;
                int rowOff = ny * w;
                for (int nx = x0; nx <= x1; nx++) {
                    float dx = (float)(nx - x);
                    int nIdx = rowOff + nx;
                    float dl = guideLuma[nIdx] - centerL;
                    float weight = expf(-(dx * dx + wy) * inv2SigS - (dl * dl) * inv2SigR);
                    sumW += weight;
                    sumV += weight * src[nIdx];
                }
            }
            dst[cIdx] = (sumW > 1e-6f) ? (sumV / sumW) : src[cIdx];
        }
    }
}

/// Soft foreground dilation reduces disocclusion edge stretching during steep 3D tilts.
static void p3d_soft_dilate_foreground(const float *src, float *dst, int w, int h, int radius) {
    for (int y = 0; y < h; y++) {
        int y0 = y - radius; if (y0 < 0) y0 = 0;
        int y1 = y + radius; if (y1 >= h) y1 = h - 1;
        for (int x = 0; x < w; x++) {
            int x0 = x - radius; if (x0 < 0) x0 = 0;
            int x1 = x + radius; if (x1 >= w) x1 = w - 1;
            float maxVal = src[y * w + x];
            for (int ny = y0; ny <= y1; ny++) {
                int row = ny * w;
                for (int nx = x0; nx <= x1; nx++) {
                    float v = src[row + nx];
                    if (v > maxVal) maxVal = v;
                }
            }
            // Blend 35% max-dilation + 65% original to preserve crispness while avoiding black gaps
            dst[y * w + x] = src[y * w + x] * 0.65f + maxVal * 0.35f;
        }
    }
}

/// Percentile-robust normalization into [0.04, 0.98] for rich 3D dynamic relief.
static void p3d_normalize_robust(float *buf, int count) {
    if (count <= 0) return;
    int hist[256] = {0};
    float minV = 1e30f, maxV = -1e30f;
    for (int i = 0; i < count; i++) {
        float v = buf[i];
        if (!isfinite(v)) continue;
        if (v < minV) minV = v;
        if (v > maxV) maxV = v;
    }
    if (maxV - minV < 1e-5f) {
        for (int i = 0; i < count; i++) buf[i] = 0.5f;
        return;
    }
    float invSpan = 255.0f / (maxV - minV);
    for (int i = 0; i < count; i++) {
        float v = isfinite(buf[i]) ? buf[i] : minV;
        int b = (int)((v - minV) * invSpan);
        if (b < 0) b = 0;
        if (b > 255) b = 255;
        hist[b]++;
    }
    int loThresh = (int)(count * 0.02f);
    int hiThresh = (int)(count * 0.98f);
    int acc = 0, loBin = 0, hiBin = 255;
    for (int b = 0; b < 256; b++) {
        acc += hist[b];
        if (acc >= loThresh) { loBin = b; break; }
    }
    acc = 0;
    for (int b = 0; b < 256; b++) {
        acc += hist[b];
        if (acc >= hiThresh) { hiBin = b; break; }
    }
    float lo = minV + (loBin / 255.0f) * (maxV - minV);
    float hi = minV + (hiBin / 255.0f) * (maxV - minV);
    float denom = (hi - lo > 1e-5f) ? (hi - lo) : (maxV - minV);
    for (int i = 0; i < count; i++) {
        float v = isfinite(buf[i]) ? buf[i] : lo;
        float n = p3d_clampf((v - lo) / denom, 0.0f, 1.0f);
        // Smooth S-curve contrast for vivid Pura 90 foreground separation
        float s = n * n * (3.0f - 2.0f * n);
        buf[i] = p3d_clampf(0.03f + 0.94f * (0.45f * n + 0.55f * s), 0.0f, 1.0f);
    }
}

static UIImage *p3d_grayscale_image_from_float(const float *buf, int w, int h) {
    uint8_t *bytes = (uint8_t *)malloc((size_t)(w * h));
    if (!bytes) return nil;
    for (int i = 0; i < w * h; i++) {
        bytes[i] = (uint8_t)(p3d_clampf(buf[i], 0.0f, 1.0f) * 255.0f + 0.5f);
    }
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceGray();
    CGContextRef ctx = CGBitmapContextCreate(bytes, (size_t)w, (size_t)h, 8, (size_t)w, cs, kCGImageAlphaNone);
    CGColorSpaceRelease(cs);
    CGImageRef cgImg = ctx ? CGBitmapContextCreateImage(ctx) : NULL;
    if (ctx) CGContextRelease(ctx);
    free(bytes);
    if (!cgImg) return nil;
    UIImage *img = [UIImage imageWithCGImage:cgImg scale:1.0 orientation:UIImageOrientationUp];
    CGImageRelease(cgImg);
    return img;
}

static BOOL p3d_extract_rgba_buffer(UIImage *image, int targetW, int targetH, uint8_t *outRGBA) {
    if (!image || !image.CGImage || !outRGBA) return NO;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(outRGBA, (size_t)targetW, (size_t)targetH, 8, (size_t)(targetW * 4), cs,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!ctx) return NO;
    CGContextSetInterpolationQuality(ctx, kCGInterpolationMedium);
    CGContextDrawImage(ctx, CGRectMake(0, 0, targetW, targetH), image.CGImage);
    CGContextRelease(ctx);
    return YES;
}

@interface P3DDepthEngine ()
@property (nonatomic, strong) dispatch_queue_t workerQueue;
@end

@implementation P3DDepthEngine

+ (instancetype)shared {
    static P3DDepthEngine *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[P3DDepthEngine alloc] init];
    });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _workerQueue = dispatch_queue_create("com.pura3d.depth.engine", DISPATCH_QUEUE_CONCURRENT);
    }
    return self;
}

+ (UIImage *)uprightImage:(UIImage *)image maxDimension:(CGFloat)maxDim {
    if (!image) return nil;
    CGSize sz = image.size;
    if (sz.width <= 0 || sz.height <= 0) return image;
    CGFloat scale = 1.0;
    CGFloat longest = MAX(sz.width, sz.height);
    if (maxDim > 0 && longest > maxDim) {
        scale = maxDim / longest;
    }
    CGSize dstSize = CGSizeMake(floor(sz.width * scale), floor(sz.height * scale));
    if (dstSize.width < 16 || dstSize.height < 16) dstSize = CGSizeMake(64, 64);

    if (image.imageOrientation == UIImageOrientationUp && fabs(scale - 1.0) < 0.001 && image.CGImage != NULL) {
        return image;
    }
    UIGraphicsBeginImageContextWithOptions(dstSize, YES, 1.0);
    [image drawInRect:CGRectMake(0, 0, dstSize.width, dstSize.height)];
    UIImage *normalized = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return normalized ?: image;
}

- (void)computeDepthForImage:(UIImage *)image
                rawImageData:(NSData *)rawImageData
              secondaryImage:(UIImage *)secondaryFrame
                  completion:(void (^)(P3DDepthResult * _Nullable))completion {
    if (!image) {
        P3DOnMain(^{ if (completion) completion(nil); });
        return;
    }

    dispatch_async(self.workerQueue, ^{
        @autoreleasepool {
            UIImage *upright = [P3DDepthEngine uprightImage:image maxDimension:1600.0];
            P3DDepthResult *res = nil;

            // Tier 1: Hardware Disparity / Depth / Portrait Matte embedded in HEIC/JPEG
            if (rawImageData.length > 0) {
                res = [self extractAuxiliaryDepthFromImage:upright rawData:rawImageData];
            }

            // Tier 3 (when user provides micro-sweep stereo frame): Optical Flow Stereo Depth
            if (!res && secondaryFrame) {
                UIImage *upright2 = [P3DDepthEngine uprightImage:secondaryFrame maxDimension:1600.0];
                res = [self estimateDepthFromPrimary:upright secondary:upright2];
            }

            // Tier 2 + Tier 4 Hybrid: Vision Foreground Mask (iOS 13-27.2) fused with Focus/Saliency Depth
            if (!res) {
                res = [self synthesizeHybridVisionAndMonocularDepth:upright];
            }

            P3DOnMain(^{
                if (completion) completion(res);
            });
        }
    });
}

#pragma mark - Tier 1: Hardware Disparity / LiDAR / Portrait Matte (iOS 11+ runtime safe)

- (P3DDepthResult *)extractAuxiliaryDepthFromImage:(UIImage *)image rawData:(NSData *)rawData {
    if (!P3DIsAtLeastIOS(11.0) || !image || rawData.length == 0) return nil;

    typedef CFDictionaryRef (*CopyAuxFn)(CGImageSourceRef, size_t, CFStringRef);
    CopyAuxFn copyAux = (CopyAuxFn)dlsym(RTLD_DEFAULT, "CGImageSourceCopyAuxiliaryDataInfoAtIndex");
    if (!copyAux) return nil;

    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)rawData, NULL);
    if (!src) return nil;

    NSArray<NSString *> *auxKeys = @[
        @"AVDepthDataTypeDisparity",
        @"kCGImageAuxiliaryDataTypeDisparity",
        @"AVDepthDataTypeDepth",
        @"kCGImageAuxiliaryDataTypeDepth",
        @"kCGImageAuxiliaryDataTypePortraitEffectsMatte"
    ];

    // Resolve Apple's canonical CFStringRef constants dynamically if exported
    NSMutableArray *keysToTry = [NSMutableArray array];
    const char *symNames[] = {
        "kCGImageAuxiliaryDataTypeDisparity",
        "kCGImageAuxiliaryDataTypeDepth",
        "kCGImageAuxiliaryDataTypePortraitEffectsMatte",
        "kCGImageAuxiliaryDataTypeSemanticSegmentationMatte"
    };
    for (size_t i = 0; i < sizeof(symNames) / sizeof(symNames[0]); i++) {
        CFStringRef *sym = (CFStringRef *)dlsym(RTLD_DEFAULT, symNames[i]);
        if (sym && *sym) {
            [keysToTry addObject:(__bridge NSString *)(*sym)];
        }
    }
    if (keysToTry.count == 0) {
        [keysToTry addObjectsFromArray:auxKeys];
    }

    CFDictionaryRef auxInfo = NULL;
    NSString *matchedType = nil;
    for (NSString *k in keysToTry) {
        auxInfo = copyAux(src, 0, (__bridge CFStringRef)k);
        if (auxInfo) {
            matchedType = k;
            break;
        }
    }
    CFRelease(src);
    if (!auxInfo) return nil;

    NSDictionary *dict = (__bridge_transfer NSDictionary *)auxInfo;
    NSData *pixelData = dict[@"Data"];
    NSDictionary *desc = dict[@"DataDescription"];
    if (!pixelData || !desc) return nil;

    int w = [desc[@"Width"] intValue];
    int h = [desc[@"Height"] intValue];
    int bpr = [desc[@"BytesPerRow"] intValue];
    OSType pixFmt = (OSType)[desc[@"PixelFormat"] unsignedIntValue];
    if (w < 8 || h < 8 || bpr <= 0) return nil;

    float *depthBuf = (float *)calloc((size_t)(w * h), sizeof(float));
    if (!depthBuf) return nil;

    const uint8_t *bytes = (const uint8_t *)pixelData.bytes;
    BOOL isDepthDistance = ([matchedType rangeOfString:@"Depth"].location != NSNotFound &&
                            [matchedType rangeOfString:@"Disparity"].location == NSNotFound);

    for (int y = 0; y < h; y++) {
        const uint8_t *row = bytes + (size_t)y * (size_t)bpr;
        for (int x = 0; x < w; x++) {
            float val = 0.0f;
            if (pixFmt == kCVPixelFormatType_OneComponent8 || bpr < w * 2) {
                val = (float)row[x] / 255.0f;
            } else if (pixFmt == kCVPixelFormatType_DisparityFloat32 || pixFmt == kCVPixelFormatType_DepthFloat32 || bpr >= w * 4) {
                float f = 0.0f;
                memcpy(&f, row + x * 4, 4);
                val = isfinite(f) ? f : 0.0f;
            } else {
                uint16_t h16 = 0;
                memcpy(&h16, row + x * 2, 2);
                val = p3d_half_to_float(h16);
                if (!isfinite(val)) val = 0.0f;
            }
            if (isDepthDistance && val > 0.001f) {
                val = 1.0f / val; // Convert distance -> disparity (higher = closer)
            }
            depthBuf[y * w + x] = val;
        }
    }

    p3d_normalize_robust(depthBuf, w * h);
    float *dilated = (float *)malloc((size_t)(w * h) * sizeof(float));
    if (dilated) {
        p3d_soft_dilate_foreground(depthBuf, dilated, w, h, 2);
        memcpy(depthBuf, dilated, (size_t)(w * h) * sizeof(float));
        free(dilated);
    }

    UIImage *depthImg = p3d_grayscale_image_from_float(depthBuf, w, h);
    NSData *fData = [NSData dataWithBytesNoCopy:depthBuf length:(size_t)(w * h) * sizeof(float) freeWhenDone:YES];
    if (!depthImg) return nil;

    P3DDepthResult *res = [[P3DDepthResult alloc] init];
    res.normalizedImage = image;
    res.depthImage = depthImg;
    res.floatDepthData = fData;
    res.width = w;
    res.height = h;
    res.sourceLabel = isDepthDistance ? @"LiDAR Hardware Depth" : @"Hardware Disparity";
    res.confidence = 0.98;
    return res;
}

- (P3DDepthResult *)depthResultFromPixelBuffer:(CVPixelBufferRef)pixelBuffer
                                   pairedImage:(UIImage *)image
                                   sourceLabel:(NSString *)sourceLabel
                                   isDisparity:(BOOL)isDisparity {
    if (!pixelBuffer || !image) return nil;
    CVPixelBufferLockBaseAddress(pixelBuffer, kCVPixelBufferLock_ReadOnly);

    int w = (int)CVPixelBufferGetWidth(pixelBuffer);
    int h = (int)CVPixelBufferGetHeight(pixelBuffer);
    size_t bpr = CVPixelBufferGetBytesPerRow(pixelBuffer);
    OSType fmt = CVPixelBufferGetPixelFormatType(pixelBuffer);
    const uint8_t *base = (const uint8_t *)CVPixelBufferGetBaseAddress(pixelBuffer);

    if (!base || w < 8 || h < 8) {
        CVPixelBufferUnlockBaseAddress(pixelBuffer, kCVPixelBufferLock_ReadOnly);
        return nil;
    }

    float *buf = (float *)calloc((size_t)(w * h), sizeof(float));
    if (!buf) {
        CVPixelBufferUnlockBaseAddress(pixelBuffer, kCVPixelBufferLock_ReadOnly);
        return nil;
    }

    for (int y = 0; y < h; y++) {
        const uint8_t *row = base + y * bpr;
        for (int x = 0; x < w; x++) {
            float v = 0.0f;
            if (fmt == kCVPixelFormatType_OneComponent8) {
                v = row[x] / 255.0f;
            } else if (fmt == kCVPixelFormatType_DisparityFloat32 || fmt == kCVPixelFormatType_DepthFloat32 || fmt == kCVPixelFormatType_OneComponent32Float) {
                memcpy(&v, row + x * 4, 4);
            } else {
                uint16_t h16 = 0;
                memcpy(&h16, row + x * 2, 2);
                v = p3d_half_to_float(h16);
            }
            if (!isfinite(v)) v = 0.0f;
            if (!isDisparity && v > 0.001f) v = 1.0f / v;
            buf[y * w + x] = v;
        }
    }
    CVPixelBufferUnlockBaseAddress(pixelBuffer, kCVPixelBufferLock_ReadOnly);

    p3d_normalize_robust(buf, w * h);
    UIImage *depthImg = p3d_grayscale_image_from_float(buf, w, h);
    NSData *fData = [NSData dataWithBytesNoCopy:buf length:(size_t)(w * h) * sizeof(float) freeWhenDone:YES];
    if (!depthImg) return nil;

    P3DDepthResult *res = [[P3DDepthResult alloc] init];
    res.normalizedImage = [P3DDepthEngine uprightImage:image maxDimension:1600.0];
    res.depthImage = depthImg;
    res.floatDepthData = fData;
    res.width = w;
    res.height = h;
    res.sourceLabel = sourceLabel ?: @"LiDAR Depth";
    res.confidence = 0.97;
    return res;
}

#pragma mark - Tier 2: Runtime Vision Subject Mask (iOS 13 -> iOS 27.2, Weak-Linked)

- (BOOL)extractVisionMaskForCGImage:(CGImageRef)cgImage
                            targetW:(int)w
                            targetH:(int)h
                          outBuffer:(float *)outMask
                        outLabelOut:(NSString * __autoreleasing *)outLabel {
    if (!cgImage || !outMask || !P3DIsAtLeastIOS(13.0)) return NO;

    Class handlerCls = NSClassFromString(@"VNImageRequestHandler");
    if (!handlerCls) return NO;

    id request = nil;
    NSString *tierName = nil;

    // iOS 17+ Foreground Instance Mask (segments ANY object: pets, products, people, food, statues!)
    Class fgCls = NSClassFromString(@"VNGenerateForegroundInstanceMaskRequest");
    if (fgCls && P3DIsAtLeastIOS(17.0)) {
        request = [[fgCls alloc] init];
        tierName = @"Vision 3D Subject";
    }
    // iOS 15+ Person Segmentation fallback
    if (!request && P3DIsAtLeastIOS(15.0)) {
        Class personCls = NSClassFromString(@"VNGeneratePersonSegmentationRequest");
        if (personCls) {
            request = [[personCls alloc] init];
            if ([request respondsToSelector:NSSelectorFromString(@"setQualityLevel:")]) {
                // VNGeneratePersonSegmentationRequestQualityLevelBalanced = 1
                ((void (*)(id, SEL, NSUInteger))objc_msgSend)(request, NSSelectorFromString(@"setQualityLevel:"), 1);
            }
            tierName = @"Vision Person Depth";
        }
    }
    // iOS 13+ Attention-Based Saliency Map fallback
    if (!request) {
        Class salCls = NSClassFromString(@"VNGenerateAttentionBasedSaliencyImageRequest");
        if (salCls) {
            request = [[salCls alloc] init];
            tierName = @"Vision Saliency Depth";
        }
    }
    if (!request) return NO;

    id<P3DVisionHandlerProto> handler = [(id<P3DVisionHandlerProto>)[handlerCls alloc] initWithCGImage:cgImage options:@{}];
    if (!handler) return NO;

    NSError *err = nil;
    BOOL ok = [handler performRequests:@[request] error:&err];
    if (!ok || err) return NO;

    NSArray *results = [request valueForKey:@"results"];
    id obs = results.firstObject;
    if (!obs) return NO;

    CVPixelBufferRef maskPB = NULL;
    BOOL needsReleasePB = NO;

    // VNInstanceMaskObservation (iOS 17+): generateScaledMaskForImageForInstances:fromRequestHandler:error:
    SEL genMaskSel = NSSelectorFromString(@"generateScaledMaskForImageForInstances:fromRequestHandler:error:");
    if ([obs respondsToSelector:genMaskSel]) {
        NSIndexSet *allInst = [obs valueForKey:@"allInstances"];
        if (allInst.count > 0) {
            NSError *mErr = nil;
            maskPB = ((CVPixelBufferRef (*)(id, SEL, NSIndexSet *, id, NSError **))objc_msgSend)(obs, genMaskSel, allInst, handler, &mErr);
            if (maskPB) needsReleasePB = YES;
        }
    }
    // VNPixelBufferObservation (PersonSegmentation / Saliency): pixelBuffer
    if (!maskPB && [obs respondsToSelector:NSSelectorFromString(@"pixelBuffer")]) {
        maskPB = ((CVPixelBufferRef (*)(id, SEL))objc_msgSend)(obs, NSSelectorFromString(@"pixelBuffer"));
    }
    if (!maskPB) return NO;

    CVPixelBufferLockBaseAddress(maskPB, kCVPixelBufferLock_ReadOnly);
    int mw = (int)CVPixelBufferGetWidth(maskPB);
    int mh = (int)CVPixelBufferGetHeight(maskPB);
    size_t bpr = CVPixelBufferGetBytesPerRow(maskPB);
    OSType fmt = CVPixelBufferGetPixelFormatType(maskPB);
    const uint8_t *base = (const uint8_t *)CVPixelBufferGetBaseAddress(maskPB);

    BOOL extracted = NO;
    if (base && mw > 4 && mh > 4) {
        float sum = 0.0f;
        for (int y = 0; y < h; y++) {
            float fy = ((float)y + 0.5f) * (float)mh / (float)h - 0.5f;
            int sy = (int)p3d_clampf(fy, 0.0f, (float)(mh - 1));
            const uint8_t *row = base + (size_t)sy * bpr;
            for (int x = 0; x < w; x++) {
                float fx = ((float)x + 0.5f) * (float)mw / (float)w - 0.5f;
                int sx = (int)p3d_clampf(fx, 0.0f, (float)(mw - 1));
                float v = 0.0f;
                if (fmt == kCVPixelFormatType_OneComponent32Float) {
                    memcpy(&v, row + sx * 4, 4);
                } else {
                    v = (float)row[sx] / 255.0f;
                }
                v = p3d_clampf(isfinite(v) ? v : 0.0f, 0.0f, 1.0f);
                outMask[y * w + x] = v;
                sum += v;
            }
        }
        float mean = sum / (float)(w * h);
        // Only accept mask if a real subject was detected (not blank or full-frame noise)
        extracted = (mean > 0.015f && mean < 0.94f);
    }

    CVPixelBufferUnlockBaseAddress(maskPB, kCVPixelBufferLock_ReadOnly);
    if (needsReleasePB) CVPixelBufferRelease(maskPB);
    if (extracted && outLabel) *outLabel = tierName;
    return extracted;
}

#pragma mark - Tier 3: Multi-View Stereo Block Matching Disparity (Single-Camera 3D Dynamic)

- (P3DDepthResult *)estimateDepthFromPrimary:(UIImage *)primary secondary:(UIImage *)secondary {
    if (!primary || !secondary) return nil;

    const int maxSide = 160;
    CGFloat aspect = primary.size.width / MAX(1.0, primary.size.height);
    int w = (aspect >= 1.0) ? maxSide : (int)MAX(64, round(maxSide * aspect));
    int h = (aspect >= 1.0) ? (int)MAX(64, round(maxSide / aspect)) : maxSide;

    uint8_t *rgba1 = (uint8_t *)malloc((size_t)(w * h * 4));
    uint8_t *rgba2 = (uint8_t *)malloc((size_t)(w * h * 4));
    float *luma1 = (float *)malloc((size_t)(w * h) * sizeof(float));
    float *luma2 = (float *)malloc((size_t)(w * h) * sizeof(float));
    float *disp  = (float *)calloc((size_t)(w * h), sizeof(float));
    float *smooth = (float *)malloc((size_t)(w * h) * sizeof(float));

    if (!rgba1 || !rgba2 || !luma1 || !luma2 || !disp || !smooth) {
        free(rgba1); free(rgba2); free(luma1); free(luma2); free(disp); free(smooth);
        return nil;
    }

    BOOL ok = p3d_extract_rgba_buffer(primary, w, h, rgba1) && p3d_extract_rgba_buffer(secondary, w, h, rgba2);
    if (!ok) {
        free(rgba1); free(rgba2); free(luma1); free(luma2); free(disp); free(smooth);
        return nil;
    }

    for (int i = 0; i < w * h; i++) {
        luma1[i] = (0.299f * rgba1[i * 4] + 0.587f * rgba1[i * 4 + 1] + 0.114f * rgba1[i * 4 + 2]) / 255.0f;
        luma2[i] = (0.299f * rgba2[i * 4] + 0.587f * rgba2[i * 4 + 1] + 0.114f * rgba2[i * 4 + 2]) / 255.0f;
    }

    // 2D micro-parallax SAD block matching (radius=3 patch, search window [-10..+10]x[-4..+4])
    const int patchR = 3;
    const int maxDX = 10;
    const int maxDY = 4;
    for (int y = patchR + maxDY; y < h - patchR - maxDY; y++) {
        for (int x = patchR + maxDX; x < w - patchR - maxDX; x++) {
            float bestCost = 1e20f;
            float bestMag = 0.0f;
            for (int dy = -maxDY; dy <= maxDY; dy += 2) {
                for (int dx = -maxDX; dx <= maxDX; dx++) {
                    float sad = 0.0f;
                    for (int py = -patchR; py <= patchR; py += 2) {
                        int r1 = (y + py) * w;
                        int r2 = (y + py + dy) * w;
                        for (int px = -patchR; px <= patchR; px += 2) {
                            sad += fabsf(luma1[r1 + x + px] - luma2[r2 + x + px + dx]);
                        }
                    }
                    if (sad < bestCost) {
                        bestCost = sad;
                        bestMag = hypotf((float)dx, (float)dy);
                    }
                }
            }
            disp[y * w + x] = bestMag;
        }
    }

    // Combine stereo disparity with monocular cues so low-texture surfaces stay coherent
    P3DDepthResult *mono = [self synthesizeHybridVisionAndMonocularDepth:primary];
    p3d_normalize_robust(disp, w * h);
    if (mono && mono.width == w && mono.height == h && mono.floatDepthData.length == (size_t)(w * h) * sizeof(float)) {
        const float *mBuf = (const float *)mono.floatDepthData.bytes;
        for (int i = 0; i < w * h; i++) {
            disp[i] = 0.55f * disp[i] + 0.45f * mBuf[i];
        }
    }

    p3d_guided_smooth(disp, luma1, smooth, w, h, 3, 0.12f);
    p3d_normalize_robust(smooth, w * h);

    UIImage *depthImg = p3d_grayscale_image_from_float(smooth, w, h);
    NSData *fData = [NSData dataWithBytes:smooth length:(size_t)(w * h) * sizeof(float)];

    free(rgba1); free(rgba2); free(luma1); free(luma2); free(disp); free(smooth);
    if (!depthImg) return nil;

    P3DDepthResult *res = [[P3DDepthResult alloc] init];
    res.normalizedImage = primary;
    res.depthImage = depthImg;
    res.floatDepthData = fData;
    res.width = w;
    res.height = h;
    res.sourceLabel = @"Multi-View Stereo 3D";
    res.confidence = 0.88;
    return res;
}

#pragma mark - Tier 2 + Tier 4: Hybrid Vision Subject + Monocular Multi-Cue Depth (iOS 7 -> iOS 27.2)

- (P3DDepthResult *)synthesizeMonocularDepthForImage:(UIImage *)image {
    return [self synthesizeHybridVisionAndMonocularDepth:image];
}

- (P3DDepthResult *)synthesizeHybridVisionAndMonocularDepth:(UIImage *)image {
    if (!image || !image.CGImage) return nil;

    const int maxSide = 160;
    CGFloat aspect = image.size.width / MAX(1.0, image.size.height);
    int w = (aspect >= 1.0) ? maxSide : (int)MAX(64, round(maxSide * aspect));
    int h = (aspect >= 1.0) ? (int)MAX(64, round(maxSide / aspect)) : maxSide;
    int count = w * h;

    uint8_t *rgba = (uint8_t *)malloc((size_t)(count * 4));
    float *luma = (float *)malloc((size_t)count * sizeof(float));
    float *focus = (float *)calloc((size_t)count, sizeof(float));
    float *saliency = (float *)calloc((size_t)count, sizeof(float));
    float *visionMask = (float *)calloc((size_t)count, sizeof(float));
    float *combined = (float *)calloc((size_t)count, sizeof(float));
    float *refined = (float *)calloc((size_t)count, sizeof(float));

    if (!rgba || !luma || !focus || !saliency || !visionMask || !combined || !refined) {
        free(rgba); free(luma); free(focus); free(saliency); free(visionMask); free(combined); free(refined);
        return nil;
    }

    if (!p3d_extract_rgba_buffer(image, w, h, rgba)) {
        free(rgba); free(luma); free(focus); free(saliency); free(visionMask); free(combined); free(refined);
        return nil;
    }

    // 1. Border color statistics (estimate background color distribution from image frame perimeter)
    float bgR = 0, bgG = 0, bgB = 0;
    int bgCount = 0;
    for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
            int idx = y * w + x;
            float r = rgba[idx * 4] / 255.0f;
            float g = rgba[idx * 4 + 1] / 255.0f;
            float b = rgba[idx * 4 + 2] / 255.0f;
            luma[idx] = 0.299f * r + 0.587f * g + 0.114f * b;
            if (x < 4 || x >= w - 4 || y < 4) {
                bgR += r; bgG += g; bgB += b; bgCount++;
            }
        }
    }
    if (bgCount > 0) { bgR /= bgCount; bgG /= bgCount; bgB /= bgCount; }

    // 2. Focus sharpness (Laplacian high-frequency energy) + Color Saliency vs border background
    for (int y = 1; y < h - 1; y++) {
        int row = y * w;
        for (int x = 1; x < w - 1; x++) {
            int idx = row + x;
            float lap = fabsf(4.0f * luma[idx] - luma[idx - 1] - luma[idx + 1] - luma[idx - w] - luma[idx + w]);
            focus[idx] = lap;

            float r = rgba[idx * 4] / 255.0f;
            float g = rgba[idx * 4 + 1] / 255.0f;
            float b = rgba[idx * 4 + 2] / 255.0f;
            float dr = r - bgR, dg = g - bgG, db = b - bgB;
            float colorDist = sqrtf(dr * dr + dg * dg + db * db);

            float nx = ((float)x / (float)(w - 1)) * 2.0f - 1.0f;
            float ny = ((float)y / (float)(h - 1)) * 2.0f - 1.0f;
            float centerPrior = expf(-(nx * nx * 0.65f + ny * ny * 0.55f));
            saliency[idx] = colorDist * (0.45f + 0.55f * centerPrior);
        }
    }

    // Spread local focus sharpness into regional coherence via guided smoothing
    p3d_guided_smooth(focus, luma, refined, w, h, 4, 0.15f);
    memcpy(focus, refined, (size_t)count * sizeof(float));
    p3d_normalize_robust(focus, count);
    p3d_normalize_robust(saliency, count);

    // 3. Optional Tier-2 Vision Subject Mask (iOS 13 -> iOS 27.2)
    NSString *visionLabel = nil;
    BOOL hasVision = [self extractVisionMaskForCGImage:image.CGImage targetW:w targetH:h outBuffer:visionMask outLabelOut:&visionLabel];

    // 4. Fuse cues with perspective ground-plane + subtle 3D volumetric dome on foreground subject
    for (int y = 0; y < h; y++) {
        float fy = (float)y / (float)(h - 1); // 0 = top sky/far, 1 = bottom ground/near
        float groundPrior = 0.18f + 0.72f * powf(fy, 1.35f);
        for (int x = 0; x < w; x++) {
            int idx = y * w + x;
            float fx = ((float)x / (float)(w - 1)) * 2.0f - 1.0f;
            float dome = expf(-0.45f * fx * fx); // Subtle convex curvature so subjects feel cylindrical, not flat
            if (hasVision) {
                float mask = visionMask[idx];
                // Foreground subject floats forward with subtle internal volumetric relief; background recedes smoothly
                float fgDepth = 0.58f + 0.24f * focus[idx] + 0.18f * dome;
                float bgDepth = 0.08f + 0.34f * groundPrior + 0.10f * focus[idx];
                combined[idx] = mask * fgDepth + (1.0f - mask) * bgDepth;
            } else {
                combined[idx] = 0.38f * saliency[idx] + 0.34f * focus[idx] + 0.28f * groundPrior;
            }
        }
    }

    // 5. Edge-preserving joint bilateral refinement + soft foreground halo dilation
    p3d_guided_smooth(combined, luma, refined, w, h, 3, 0.10f);
    p3d_soft_dilate_foreground(refined, combined, w, h, 2);
    p3d_guided_smooth(combined, luma, refined, w, h, 2, 0.14f);
    p3d_normalize_robust(refined, count);

    UIImage *depthImg = p3d_grayscale_image_from_float(refined, w, h);
    NSData *fData = [NSData dataWithBytes:refined length:(size_t)count * sizeof(float)];

    free(rgba); free(luma); free(focus); free(saliency); free(visionMask); free(combined); free(refined);
    if (!depthImg) return nil;

    P3DDepthResult *res = [[P3DDepthResult alloc] init];
    res.normalizedImage = image;
    res.depthImage = depthImg;
    res.floatDepthData = fData;
    res.width = w;
    res.height = h;
    res.sourceLabel = hasVision ? (visionLabel ?: @"Vision 3D Subject") : @"Monocular 3D Depth";
    res.confidence = hasVision ? 0.90 : 0.76;
    return res;
}

@end
