#import "P3DSpatialStore.h"
#import "P3DCompat.h"
#import "P3DPrefs.h"

@implementation P3DSpatialRecord
@end

@implementation P3DSpatialStore

+ (instancetype)shared {
    static P3DSpatialStore *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[P3DSpatialStore alloc] init];
    });
    return inst;
}

- (NSString *)vaultRootPath {
    // /var/mobile/Media/Pura3D is accessible to Camera, Photos, and SpringBoard simultaneously across iOS 7 -> 27.2.
    NSArray<NSString *> *candidates = @[
        @"/var/mobile/Media/Pura3D",
        P3DJBPath(@"/var/mobile/Media/Pura3D"),
        [[NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject ?: NSTemporaryDirectory()
            stringByAppendingPathComponent:@"Pura3D"] copy]
    ];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *dir in candidates) {
        BOOL isDir = NO;
        if ([fm fileExistsAtPath:dir isDirectory:&isDir] && isDir && [fm isWritableFileAtPath:dir]) {
            return dir;
        }
        NSError *err = nil;
        if ([fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:&err]) {
            if ([fm isWritableFileAtPath:dir]) {
                return dir;
            }
        }
    }
    return candidates.lastObject;
}

- (NSString *)exportsDirectoryPath {
    NSString *path = [[self vaultRootPath] stringByAppendingPathComponent:@"Exports"];
    [[NSFileManager defaultManager] createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:nil];
    return path;
}

- (NSString *)bundlesDirectoryPath {
    NSString *path = [[self vaultRootPath] stringByAppendingPathComponent:@"SpatialBundles"];
    [[NSFileManager defaultManager] createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:nil];
    return path;
}

- (NSString *)lockScreenDirectoryPath {
    NSString *path = [[self vaultRootPath] stringByAppendingPathComponent:@"LockScreen"];
    [[NSFileManager defaultManager] createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:nil];
    return path;
}

- (NSString *)indexFilePath {
    return [[self vaultRootPath] stringByAppendingPathComponent:@"index.plist"];
}

- (NSMutableDictionary<NSString *, NSDictionary *> *)loadIndex {
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:[self indexFilePath]];
    return d ? [d mutableCopy] : [NSMutableDictionary dictionary];
}

- (void)saveIndex:(NSDictionary *)index {
    [index writeToFile:[self indexFilePath] atomically:YES];
}

- (P3DSpatialRecord *)saveSpatialPhoto:(UIImage *)image
                              depthMap:(UIImage *)depthMap
                      depthSourceLabel:(NSString *)sourceLabel
                  photoAssetIdentifier:(NSString *)assetID {
    if (!image || !depthMap) return nil;

    NSString *recID = [[NSUUID UUID] UUIDString];
    NSString *bundleDir = [[self bundlesDirectoryPath] stringByAppendingPathComponent:recID];
    [[NSFileManager defaultManager] createDirectoryAtPath:bundleDir withIntermediateDirectories:YES attributes:nil error:nil];

    NSString *imgPath = [bundleDir stringByAppendingPathComponent:@"color.jpg"];
    NSString *depthPath = [bundleDir stringByAppendingPathComponent:@"depth.png"];
    NSData *imgData = UIImageJPEGRepresentation(image, 0.92);
    NSData *depthData = UIImagePNGRepresentation(depthMap);
    if (!imgData || !depthData) return nil;

    [imgData writeToFile:imgPath atomically:YES];
    [depthData writeToFile:depthPath atomically:YES];

    NSString *fingerprint = [P3DSpatialStore quickFingerprintForImage:image];
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];

    NSMutableDictionary *meta = [@{
        @"recordID": recID,
        @"imagePath": imgPath,
        @"depthPath": depthPath,
        @"depthSource": sourceLabel ?: @"Monocular",
        @"fingerprint": fingerprint ?: @"",
        @"createdAt": @(now),
        @"recommendedDepthStrength": @([P3DPrefs shared].depthIntensity),
    } mutableCopy];
    if (assetID.length > 0) {
        meta[@"assetID"] = assetID;
    }

    NSMutableDictionary *index = [self loadIndex];
    index[recID] = meta;
    if (assetID.length > 0) {
        index[[@"asset:" stringByAppendingString:assetID]] = @{ @"ref": recID };
    }
    if (fingerprint.length > 0) {
        index[[@"fp:" stringByAppendingString:fingerprint]] = @{ @"ref": recID };
    }
    [self saveIndex:index];

    return [self recordFromDict:meta];
}

- (P3DSpatialRecord *)recordFromDict:(NSDictionary *)d {
    if (![d isKindOfClass:[NSDictionary class]] || !d[@"imagePath"] || !d[@"depthPath"]) return nil;
    if (![[NSFileManager defaultManager] fileExistsAtPath:d[@"imagePath"]]) return nil;
    P3DSpatialRecord *r = [[P3DSpatialRecord alloc] init];
    r.recordID = d[@"recordID"] ?: @"";
    r.photoAssetLocalIdentifier = d[@"assetID"];
    r.imagePath = d[@"imagePath"];
    r.depthPath = d[@"depthPath"];
    r.meshPath = d[@"meshPath"];
    r.depthSourceLabel = d[@"depthSource"] ?: @"Monocular";
    r.createdAt = [d[@"createdAt"] doubleValue];
    r.recommendedDepthStrength = [d[@"recommendedDepthStrength"] doubleValue] ?: 1.0;
    return r;
}

- (P3DSpatialRecord *)recordForPhotoAssetIdentifier:(NSString *)assetID {
    if (assetID.length == 0) return nil;
    NSDictionary *index = [self loadIndex];
    NSDictionary *ref = index[[@"asset:" stringByAppendingString:assetID]];
    if (ref[@"ref"]) {
        return [self recordFromDict:index[ref[@"ref"]]];
    }
    return nil;
}

- (P3DSpatialRecord *)mostRecentRecord {
    NSArray<P3DSpatialRecord *> *all = [self allRecords];
    return all.firstObject;
}

- (NSArray<P3DSpatialRecord *> *)allRecords {
    NSDictionary *index = [self loadIndex];
    NSMutableArray<P3DSpatialRecord *> *list = [NSMutableArray array];
    for (NSString *key in index) {
        if ([key hasPrefix:@"asset:"] || [key hasPrefix:@"fp:"]) continue;
        P3DSpatialRecord *rec = [self recordFromDict:index[key]];
        if (rec) [list addObject:rec];
    }
    [list sortUsingComparator:^NSComparisonResult(P3DSpatialRecord *a, P3DSpatialRecord *b) {
        if (a.createdAt > b.createdAt) return NSOrderedAscending;
        if (a.createdAt < b.createdAt) return NSOrderedDescending;
        return NSOrderedSame;
    }];
    return list;
}

- (BOOL)setLockScreenWallpaperImage:(UIImage *)image depthMap:(UIImage *)depthMap {
    if (!image || !depthMap) return NO;
    NSString *dir = [self lockScreenDirectoryPath];
    NSString *imgPath = [dir stringByAppendingPathComponent:@"wallpaper.jpg"];
    NSString *depthPath = [dir stringByAppendingPathComponent:@"wallpaper_depth.png"];
    NSData *imgData = UIImageJPEGRepresentation(image, 0.94);
    NSData *depthData = UIImagePNGRepresentation(depthMap);
    if (!imgData || !depthData) return NO;

    BOOL ok1 = [imgData writeToFile:imgPath atomically:YES];
    BOOL ok2 = [depthData writeToFile:depthPath atomically:YES];
    if (ok1 && ok2) {
        [P3DPrefs shared].lockScreenAssetID = [NSString stringWithFormat:@"ls_%.0f", [[NSDate date] timeIntervalSince1970]];
        return YES;
    }
    return NO;
}

- (BOOL)loadLockScreenWallpaperImage:(UIImage * _Nullable * _Nullable)outImage
                            depthMap:(UIImage * _Nullable * _Nullable)outDepth {
    NSString *dir = [self lockScreenDirectoryPath];
    NSString *imgPath = [dir stringByAppendingPathComponent:@"wallpaper.jpg"];
    NSString *depthPath = [dir stringByAppendingPathComponent:@"wallpaper_depth.png"];
    UIImage *img = [UIImage imageWithContentsOfFile:imgPath];
    UIImage *depth = [UIImage imageWithContentsOfFile:depthPath];
    if (!img || !depth) return NO;
    if (outImage) *outImage = img;
    if (outDepth) *outDepth = depth;
    return YES;
}

- (void)clearLockScreenWallpaper {
    NSString *dir = [self lockScreenDirectoryPath];
    [[NSFileManager defaultManager] removeItemAtPath:[dir stringByAppendingPathComponent:@"wallpaper.jpg"] error:nil];
    [[NSFileManager defaultManager] removeItemAtPath:[dir stringByAppendingPathComponent:@"wallpaper_depth.png"] error:nil];
    [P3DPrefs shared].lockScreenAssetID = nil;
}

+ (NSString *)quickFingerprintForImage:(UIImage *)image {
    if (!image || !image.CGImage) return @"";
    enum { kP3DFPWidth = 8, kP3DFPHeight = 8 };
    uint8_t pixels[kP3DFPWidth * kP3DFPHeight];
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGContextRef ctx = CGBitmapContextCreate(pixels, kP3DFPWidth, kP3DFPHeight, 8, kP3DFPWidth, gray, kCGImageAlphaNone);
    CGColorSpaceRelease(gray);
    if (!ctx) return @"";
    CGContextDrawImage(ctx, CGRectMake(0, 0, kP3DFPWidth, kP3DFPHeight), image.CGImage);
    CGContextRelease(ctx);

    uint32_t sum = 0;
    for (int i = 0; i < kP3DFPWidth * kP3DFPHeight; i++) sum += pixels[i];
    uint8_t avg = (uint8_t)(sum / (kP3DFPWidth * kP3DFPHeight));
    uint64_t bits = 0;
    for (int i = 0; i < kP3DFPWidth * kP3DFPHeight; i++) {
        if (pixels[i] >= avg) bits |= (1ULL << i);
    }
    return [NSString stringWithFormat:@"%016llx", (unsigned long long)bits];
}

@end
