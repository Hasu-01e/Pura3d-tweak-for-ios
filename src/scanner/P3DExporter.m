#import "P3DExporter.h"
#import "P3DSpatialStore.h"
#import "P3DCompat.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreVideo/CoreVideo.h>
#import <math.h>
#import <objc/message.h>

@protocol P3DMDLAssetProto <NSObject>
- (instancetype)initWithURL:(NSURL *)URL;
- (BOOL)exportAssetToURL:(NSURL *)URL error:(NSError **)error;
@end

@implementation P3DExporter

+ (NSString *)safeBaseName:(NSString *)name {
    NSString *clean = (name.length > 0) ? name : [NSString stringWithFormat:@"Pura3D_%.0f", [[NSDate date] timeIntervalSince1970]];
    return clean;
}

+ (NSURL *)exportOBJFromMesh:(P3DMesh *)mesh baseName:(NSString *)baseName {
    if (!mesh || mesh.vertexCount == 0 || mesh.triangleCount == 0) return nil;
    NSString *dir = [[P3DSpatialStore shared] exportsDirectoryPath];
    NSString *stem = [self safeBaseName:baseName];
    NSString *objPath = [dir stringByAppendingPathComponent:[stem stringByAppendingString:@".obj"]];
    NSString *mtlName = [stem stringByAppendingString:@".mtl"];
    NSString *mtlPath = [dir stringByAppendingPathComponent:mtlName];
    NSString *texName = [stem stringByAppendingString:@"_tex.png"];
    NSString *texPath = [dir stringByAppendingPathComponent:texName];

    BOOL hasTex = NO;
    if (mesh.textureImage) {
        NSData *png = UIImagePNGRepresentation(mesh.textureImage);
        if (png && [png writeToFile:texPath atomically:YES]) {
            hasTex = YES;
        }
    }

    // Write MTL material
    NSMutableString *mtl = [NSMutableString stringWithString:
        @"# Pura3D Material\nnewmtl pura3d_mat\nKa 0.25 0.25 0.25\nKd 1.0 1.0 1.0\nKs 0.25 0.25 0.25\nNs 48.0\nd 1.0\n"];
    if (hasTex) {
        [mtl appendFormat:@"map_Kd %@\n", texName];
    }
    [mtl writeToFile:mtlPath atomically:YES encoding:NSUTF8StringEncoding error:nil];

    // Write OBJ geometry directly via FILE* for low memory overhead on all iPhones
    FILE *fp = fopen(objPath.fileSystemRepresentation, "wb");
    if (!fp) return nil;

    fprintf(fp, "# Exported by Pura3D (%s)\n", mesh.modeLabel.UTF8String ?: "3D Model");
    fprintf(fp, "mtllib %s\n", mtlName.UTF8String);
    fprintf(fp, "o %s\n", stem.UTF8String);
    fprintf(fp, "usemtl pura3d_mat\n");

    const P3DVertex *verts = (const P3DVertex *)mesh.vertexData.bytes;
    for (NSUInteger i = 0; i < mesh.vertexCount; i++) {
        fprintf(fp, "v %.5f %.5f %.5f %.4f %.4f %.4f\n",
                verts[i].x, verts[i].y, verts[i].z,
                verts[i].r / 255.0f, verts[i].g / 255.0f, verts[i].b / 255.0f);
    }
    for (NSUInteger i = 0; i < mesh.vertexCount; i++) {
        // Flip V for standard OBJ convention
        fprintf(fp, "vt %.5f %.5f\n", verts[i].u, 1.0f - verts[i].v);
    }
    for (NSUInteger i = 0; i < mesh.vertexCount; i++) {
        fprintf(fp, "vn %.5f %.5f %.5f\n", verts[i].nx, verts[i].ny, verts[i].nz);
    }

    const uint32_t *idx = (const uint32_t *)mesh.indexData.bytes;
    for (NSUInteger t = 0; t < mesh.triangleCount; t++) {
        uint32_t a = idx[t * 3 + 0] + 1;
        uint32_t b = idx[t * 3 + 1] + 1;
        uint32_t c = idx[t * 3 + 2] + 1;
        fprintf(fp, "f %u/%u/%u %u/%u/%u %u/%u/%u\n", a, a, a, b, b, b, c, c, c);
    }
    fclose(fp);
    return [NSURL fileURLWithPath:objPath];
}

+ (NSURL *)exportPLYFromMesh:(P3DMesh *)mesh baseName:(NSString *)baseName {
    if (!mesh || mesh.vertexCount == 0) return nil;
    NSString *dir = [[P3DSpatialStore shared] exportsDirectoryPath];
    NSString *stem = [self safeBaseName:baseName];
    NSString *plyPath = [dir stringByAppendingPathComponent:[stem stringByAppendingString:@".ply"]];

    FILE *fp = fopen(plyPath.fileSystemRepresentation, "wb");
    if (!fp) return nil;

    fprintf(fp, "ply\nformat ascii 1.0\ncomment Exported by Pura3D\n");
    fprintf(fp, "element vertex %lu\n", (unsigned long)mesh.vertexCount);
    fprintf(fp, "property float x\nproperty float y\nproperty float z\n");
    fprintf(fp, "property float nx\nproperty float ny\nproperty float nz\n");
    fprintf(fp, "property uchar red\nproperty uchar green\nproperty uchar blue\n");
    fprintf(fp, "element face %lu\n", (unsigned long)mesh.triangleCount);
    fprintf(fp, "property list uchar int vertex_indices\nend_header\n");

    const P3DVertex *verts = (const P3DVertex *)mesh.vertexData.bytes;
    for (NSUInteger i = 0; i < mesh.vertexCount; i++) {
        fprintf(fp, "%.5f %.5f %.5f %.5f %.5f %.5f %u %u %u\n",
                verts[i].x, verts[i].y, verts[i].z,
                verts[i].nx, verts[i].ny, verts[i].nz,
                verts[i].r, verts[i].g, verts[i].b);
    }
    const uint32_t *idx = (const uint32_t *)mesh.indexData.bytes;
    for (NSUInteger t = 0; t < mesh.triangleCount; t++) {
        fprintf(fp, "3 %u %u %u\n", idx[t * 3 + 0], idx[t * 3 + 1], idx[t * 3 + 2]);
    }
    fclose(fp);
    return [NSURL fileURLWithPath:plyPath];
}

+ (NSURL *)exportUSDZFromMesh:(P3DMesh *)mesh baseName:(NSString *)baseName {
    NSURL *objURL = [self exportOBJFromMesh:mesh baseName:baseName];
    if (!objURL) return nil;
    if (!P3DIsAtLeastIOS(12.0)) return objURL;

    Class assetCls = NSClassFromString(@"MDLAsset");
    if (!assetCls) return objURL;

    SEL initURLSel = NSSelectorFromString(@"initWithURL:");
    SEL exportSel = NSSelectorFromString(@"exportAssetToURL:error:");
    if (![assetCls instancesRespondToSelector:initURLSel] || ![assetCls instancesRespondToSelector:exportSel]) {
        return objURL;
    }

    NSString *dir = [[P3DSpatialStore shared] exportsDirectoryPath];
    NSString *stem = [self safeBaseName:baseName];
    NSArray<NSString *> *exts = @[@".usdz", @".usda"];
    id<P3DMDLAssetProto> asset = [(id<P3DMDLAssetProto>)[assetCls alloc] initWithURL:objURL];
    if (!asset) return objURL;

    for (NSString *ext in exts) {
        NSURL *outURL = [NSURL fileURLWithPath:[dir stringByAppendingPathComponent:[stem stringByAppendingString:ext]]];
        [[NSFileManager defaultManager] removeItemAtURL:outURL error:nil];
        NSError *err = nil;
        BOOL ok = [asset exportAssetToURL:outURL error:&err];
        if (ok && [[NSFileManager defaultManager] fileExistsAtPath:outURL.path]) {
            return outURL;
        }
    }
    return objURL;
}

static CVPixelBufferRef p3d_pixel_buffer_from_image(UIImage *image, CGSize size, CVPixelBufferPoolRef pool) {
    if (!image || !image.CGImage) return NULL;
    CVPixelBufferRef pb = NULL;
    CVReturn status = kCVReturnError;
    if (pool) {
        status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pb);
    } else {
        NSDictionary *attrs = @{
            (id)kCVPixelBufferCGImageCompatibilityKey: @YES,
            (id)kCVPixelBufferCGBitmapContextCompatibilityKey: @YES
        };
        status = CVPixelBufferCreate(kCFAllocatorDefault, (size_t)size.width, (size_t)size.height,
                                     kCVPixelFormatType_32ARGB, (__bridge CFDictionaryRef)attrs, &pb);
    }
    if (status != kCVReturnSuccess || !pb) return NULL;

    CVPixelBufferLockBaseAddress(pb, 0);
    void *base = CVPixelBufferGetBaseAddress(pb);
    size_t bpr = CVPixelBufferGetBytesPerRow(pb);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(base, (size_t)size.width, (size_t)size.height, 8, bpr, cs,
                                             kCGImageAlphaNoneSkipFirst);
    CGColorSpaceRelease(cs);
    if (ctx) {
        CGContextDrawImage(ctx, CGRectMake(0, 0, size.width, size.height), image.CGImage);
        CGContextRelease(ctx);
    }
    CVPixelBufferUnlockBaseAddress(pb, 0);
    return pb;
}

+ (void)exportAnimatedMP4FromParallaxView:(P3DParallaxContainerView *)parallaxView
                                     mode:(P3DMotionMode)mode
                                 duration:(NSTimeInterval)duration
                                      fps:(NSInteger)fps
                               outputSize:(CGSize)outputSize
                                 progress:(void (^)(CGFloat))progressBlock
                               completion:(void (^)(NSURL * _Nullable, NSError * _Nullable))completion {
    if (!parallaxView) {
        P3DOnMain(^{ if (completion) completion(nil, nil); });
        return;
    }

    // Ensure even pixel dimensions required by H.264 encoder
    NSInteger w = ((NSInteger)MAX(320, outputSize.width)) & ~1;
    NSInteger h = ((NSInteger)MAX(320, outputSize.height)) & ~1;
    CGSize vidSize = CGSizeMake(w, h);
    NSInteger targetFPS = (fps == 60) ? 60 : 30;
    NSInteger totalFrames = (NSInteger)MAX(targetFPS, round(duration * targetFPS));

    NSString *dir = [[P3DSpatialStore shared] exportsDirectoryPath];
    NSString *path = [dir stringByAppendingPathComponent:
                      [NSString stringWithFormat:@"Pura3D_Dynamic_%.0f.mp4", [[NSDate date] timeIntervalSince1970]]];
    NSURL *outURL = [NSURL fileURLWithPath:path];
    [[NSFileManager defaultManager] removeItemAtURL:outURL error:nil];

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSError *err = nil;
        AVAssetWriter *writer = [[AVAssetWriter alloc] initWithURL:outURL fileType:AVFileTypeMPEG4 error:&err];
        if (!writer || err) {
            P3DOnMain(^{ if (completion) completion(nil, err); });
            return;
        }

        NSDictionary *videoSettings = @{
            AVVideoCodecKey: AVVideoCodecH264,
            AVVideoWidthKey: @(w),
            AVVideoHeightKey: @(h),
            AVVideoCompressionPropertiesKey: @{
                AVVideoAverageBitRateKey: @(w * h * 8),
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
            }
        };
        AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:videoSettings];
        input.expectsMediaDataInRealTime = NO;

        NSDictionary *pbAttrs = @{
            (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32ARGB),
            (id)kCVPixelBufferWidthKey: @(w),
            (id)kCVPixelBufferHeightKey: @(h)
        };
        AVAssetWriterInputPixelBufferAdaptor *adaptor =
            [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:input
                                                                             sourcePixelBufferAttributes:pbAttrs];

        if (![writer canAddInput:input]) {
            P3DOnMain(^{ if (completion) completion(nil, nil); });
            return;
        }
        [writer addInput:input];
        if (![writer startWriting]) {
            P3DOnMain(^{ if (completion) completion(nil, writer.error); });
            return;
        }
        [writer startSessionAtSourceTime:kCMTimeZero];

        for (NSInteger f = 0; f < totalFrames; f++) {
            @autoreleasepool {
                while (!input.isReadyForMoreMediaData) {
                    [NSThread sleepForTimeInterval:0.004];
                }
                double p = (double)f / (double)totalFrames; // [0, 1) seamless loop
                double angle = p * 2.0 * M_PI;
                CGPoint tilt = CGPointZero;
                CGFloat dolly = 0.0;

                if (mode == P3DMotionModeWiggle) {
                    tilt = CGPointMake(sin(angle) * 0.95, sin(angle * 2.0) * 0.16);
                } else if (mode == P3DMotionModeDollyZoom) {
                    dolly = 0.5 * (1.0 - cos(angle));
                    tilt = CGPointMake(sin(angle) * 0.25, cos(angle) * 0.14);
                } else {
                    // Orbit / Gyro default export -> silky 360 holographic orbit loop
                    tilt = CGPointMake(cos(angle) * 0.88, sin(angle) * 0.62);
                    dolly = 0.10 + 0.08 * sin(angle);
                }

                __block UIImage *frameImg = nil;
                if ([parallaxView isUsingMetal]) {
                    frameImg = [parallaxView snapshotFrameAtTilt:tilt dolly:dolly size:vidSize];
                } else {
                    dispatch_sync(dispatch_get_main_queue(), ^{
                        frameImg = [parallaxView snapshotFrameAtTilt:tilt dolly:dolly size:vidSize];
                    });
                }

                CVPixelBufferRef pb = p3d_pixel_buffer_from_image(frameImg, vidSize, adaptor.pixelBufferPool);
                if (pb) {
                    CMTime pts = CMTimeMake(f, (int32_t)targetFPS);
                    [adaptor appendPixelBuffer:pb withPresentationTime:pts];
                    CVPixelBufferRelease(pb);
                }
                if (progressBlock && (f % 4 == 0 || f == totalFrames - 1)) {
                    CGFloat prog = (CGFloat)(f + 1) / (CGFloat)totalFrames;
                    P3DOnMain(^{ progressBlock(prog); });
                }
            }
        }

        [input markAsFinished];
        [writer finishWritingWithCompletionHandler:^{
            BOOL ok = (writer.status == AVAssetWriterStatusCompleted);
            NSError *finalErr = ok ? nil : writer.error;
            P3DOnMain(^{
                if (completion) completion(ok ? outURL : nil, finalErr);
            });
        }];
    });
}

+ (void)saveVideoToPhotoLibrary:(NSURL *)videoURL completion:(void (^)(BOOL, NSError * _Nullable))completion {
    if (!videoURL) {
        P3DOnMain(^{ if (completion) completion(NO, nil); });
        return;
    }

    Class phLibCls = NSClassFromString(@"PHPhotoLibrary");
    Class phReqCls = NSClassFromString(@"PHAssetChangeRequest");
    if (phLibCls && phReqCls && P3DIsAtLeastIOS(8.0)) {
        id lib = ((id (*)(Class, SEL))objc_msgSend)(phLibCls, NSSelectorFromString(@"sharedPhotoLibrary"));
        SEL perfSel = NSSelectorFromString(@"performChanges:completionHandler:");
        if (lib && [lib respondsToSelector:perfSel]) {
            void (^changes)(void) = ^{
                SEL createSel = NSSelectorFromString(@"creationRequestForAssetFromVideoAtFileURL:");
                if ([phReqCls respondsToSelector:createSel]) {
                    ((id (*)(Class, SEL, NSURL *))objc_msgSend)(phReqCls, createSel, videoURL);
                }
            };
            void (^done)(BOOL, NSError *) = ^(BOOL success, NSError *err) {
                P3DOnMain(^{ if (completion) completion(success, err); });
            };
            ((void (*)(id, SEL, dispatch_block_t, void (^)(BOOL, NSError *)))objc_msgSend)(lib, perfSel, changes, done);
            return;
        }
    }

    // iOS 7 fallback
    if (UIVideoAtPathIsCompatibleWithSavedPhotosAlbum(videoURL.path)) {
        UISaveVideoAtPathToSavedPhotosAlbum(videoURL.path, nil, NULL, NULL);
        P3DOnMain(^{ if (completion) completion(YES, nil); });
    } else {
        P3DOnMain(^{ if (completion) completion(NO, nil); });
    }
}

@end
