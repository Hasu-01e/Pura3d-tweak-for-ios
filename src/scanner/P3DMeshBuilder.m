#import "P3DMeshBuilder.h"
#import "P3DCompat.h"
#import <math.h>
#import <objc/message.h>

@implementation P3DMesh
@end

static inline void p3d_accumulate_normal(P3DVertex *verts, uint32_t i0, uint32_t i1, uint32_t i2) {
    float ax = verts[i1].x - verts[i0].x;
    float ay = verts[i1].y - verts[i0].y;
    float az = verts[i1].z - verts[i0].z;
    float bx = verts[i2].x - verts[i0].x;
    float by = verts[i2].y - verts[i0].y;
    float bz = verts[i2].z - verts[i0].z;

    float nx = ay * bz - az * by;
    float ny = az * bx - ax * bz;
    float nz = ax * by - ay * bx;

    verts[i0].nx += nx; verts[i0].ny += ny; verts[i0].nz += nz;
    verts[i1].nx += nx; verts[i1].ny += ny; verts[i1].nz += nz;
    verts[i2].nx += nx; verts[i2].ny += ny; verts[i2].nz += nz;
}

static inline void p3d_normalize_vertex_normals(P3DVertex *verts, NSUInteger count) {
    for (NSUInteger i = 0; i < count; i++) {
        float len = sqrtf(verts[i].nx * verts[i].nx + verts[i].ny * verts[i].ny + verts[i].nz * verts[i].nz);
        if (len > 1e-6f) {
            verts[i].nx /= len;
            verts[i].ny /= len;
            verts[i].nz /= len;
        } else {
            verts[i].nx = 0.0f;
            verts[i].ny = 0.0f;
            verts[i].nz = 1.0f;
        }
    }
}

static BOOL p3d_sample_buffers(UIImage *image, UIImage *depthMap, int w, int h, uint8_t *rgba, uint8_t *depth) {
    if (!image.CGImage || !depthMap.CGImage) return NO;
    CGColorSpaceRef rgbCS = CGColorSpaceCreateDeviceRGB();
    CGContextRef c1 = CGBitmapContextCreate(rgba, (size_t)w, (size_t)h, 8, (size_t)(w * 4), rgbCS,
                                            kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(rgbCS);
    if (!c1) return NO;
    CGContextDrawImage(c1, CGRectMake(0, 0, w, h), image.CGImage);
    CGContextRelease(c1);

    CGColorSpaceRef grayCS = CGColorSpaceCreateDeviceGray();
    CGContextRef c2 = CGBitmapContextCreate(depth, (size_t)w, (size_t)h, 8, (size_t)w, grayCS, kCGImageAlphaNone);
    CGColorSpaceRelease(grayCS);
    if (!c2) return NO;
    CGContextDrawImage(c2, CGRectMake(0, 0, w, h), depthMap.CGImage);
    CGContextRelease(c2);
    return YES;
}

@implementation P3DMeshBuilder

+ (P3DMesh *)buildReliefMeshFromImage:(UIImage *)image
                             depthMap:(UIImage *)depthMap
                       gridResolution:(NSInteger)resolution
                          reliefScale:(CGFloat)reliefScale
                       closeBackShell:(BOOL)closeBackShell {
    if (!image || !depthMap) return nil;

    int res = (int)MAX(24, MIN(192, resolution));
    CGFloat aspect = image.size.width / MAX(1.0, image.size.height);
    int cols = (aspect >= 1.0) ? res : (int)MAX(24, round(res * aspect));
    int rows = (aspect >= 1.0) ? (int)MAX(24, round(res / aspect)) : res;

    size_t gridCount = (size_t)(cols * rows);
    uint8_t *rgba = (uint8_t *)calloc(gridCount * 4, 1);
    uint8_t *depth = (uint8_t *)calloc(gridCount, 1);
    if (!rgba || !depth) { free(rgba); free(depth); return nil; }

    if (!p3d_sample_buffers(image, depthMap, cols, rows, rgba, depth)) {
        free(rgba); free(depth);
        return nil;
    }

    // Light 3x3 smoothing pass on depth heightfield to prevent jagged micro-spikes in 3D geometry
    float *smoothZ = (float *)calloc(gridCount, sizeof(float));
    if (!smoothZ) { free(rgba); free(depth); return nil; }

    for (int y = 0; y < rows; y++) {
        for (int x = 0; x < cols; x++) {
            float acc = 0.0f;
            int cnt = 0;
            for (int dy = -1; dy <= 1; dy++) {
                int ny = y + dy;
                if (ny < 0 || ny >= rows) continue;
                for (int dx = -1; dx <= 1; dx++) {
                    int nx = x + dx;
                    if (nx < 0 || nx >= cols) continue;
                    acc += (float)depth[ny * cols + nx] / 255.0f;
                    cnt++;
                }
            }
            smoothZ[y * cols + x] = (cnt > 0) ? (acc / (float)cnt) : 0.0f;
        }
    }

    NSUInteger frontVerts = gridCount;
    NSUInteger backVerts = closeBackShell ? gridCount : 0;
    NSUInteger totalVerts = frontVerts + backVerts;

    NSUInteger frontTris = (NSUInteger)((cols - 1) * (rows - 1) * 2);
    NSUInteger backTris  = closeBackShell ? frontTris : 0;
    NSUInteger sideTris  = closeBackShell ? (NSUInteger)(((cols - 1) * 2 + (rows - 1) * 2) * 2) : 0;
    NSUInteger totalTris = frontTris + backTris + sideTris;

    P3DVertex *verts = (P3DVertex *)calloc(totalVerts, sizeof(P3DVertex));
    uint32_t *indices = (uint32_t *)malloc(totalTris * 3 * sizeof(uint32_t));
    if (!verts || !indices) {
        free(rgba); free(depth); free(smoothZ); free(verts); free(indices);
        return nil;
    }

    float width3D = (aspect >= 1.0) ? 1.0f : (float)aspect;
    float height3D = (aspect >= 1.0) ? (float)(1.0 / aspect) : 1.0f;
    float zScale = (float)MAX(0.05, MIN(1.0, reliefScale));
    float backZ = -0.06f;

    // Front relief surface
    for (int y = 0; y < rows; y++) {
        float v = (float)y / (float)(rows - 1);
        float py = (0.5f - v) * height3D;
        for (int x = 0; x < cols; x++) {
            float u = (float)x / (float)(cols - 1);
            float px = (u - 0.5f) * width3D;
            size_t idx = (size_t)(y * cols + x);
            float pz = (smoothZ[idx] - 0.35f) * zScale;

            verts[idx].x = px;
            verts[idx].y = py;
            verts[idx].z = pz;
            verts[idx].u = u;
            verts[idx].v = v;
            verts[idx].r = rgba[idx * 4 + 0];
            verts[idx].g = rgba[idx * 4 + 1];
            verts[idx].b = rgba[idx * 4 + 2];
            verts[idx].a = 255;
        }
    }

    // Optional back shell vertices
    if (closeBackShell) {
        for (size_t i = 0; i < gridCount; i++) {
            size_t bi = frontVerts + i;
            verts[bi] = verts[i];
            verts[bi].z = backZ - 0.08f * zScale;
            verts[bi].r = (uint8_t)(verts[i].r * 0.45f);
            verts[bi].g = (uint8_t)(verts[i].g * 0.45f);
            verts[bi].b = (uint8_t)(verts[i].b * 0.45f);
        }
    }

    NSUInteger cursor = 0;
    // Front triangles
    for (int y = 0; y < rows - 1; y++) {
        for (int x = 0; x < cols - 1; x++) {
            uint32_t tl = (uint32_t)(y * cols + x);
            uint32_t tr = tl + 1;
            uint32_t bl = tl + (uint32_t)cols;
            uint32_t br = bl + 1;

            indices[cursor++] = tl; indices[cursor++] = bl; indices[cursor++] = tr;
            p3d_accumulate_normal(verts, tl, bl, tr);

            indices[cursor++] = tr; indices[cursor++] = bl; indices[cursor++] = br;
            p3d_accumulate_normal(verts, tr, bl, br);
        }
    }

    // Back shell & watertight side skirts
    if (closeBackShell) {
        uint32_t off = (uint32_t)frontVerts;
        for (int y = 0; y < rows - 1; y++) {
            for (int x = 0; x < cols - 1; x++) {
                uint32_t tl = off + (uint32_t)(y * cols + x);
                uint32_t tr = tl + 1;
                uint32_t bl = tl + (uint32_t)cols;
                uint32_t br = bl + 1;

                indices[cursor++] = tl; indices[cursor++] = tr; indices[cursor++] = bl;
                p3d_accumulate_normal(verts, tl, tr, bl);
                indices[cursor++] = tr; indices[cursor++] = br; indices[cursor++] = bl;
                p3d_accumulate_normal(verts, tr, br, bl);
            }
        }
        // Top & bottom edge skirts
        for (int x = 0; x < cols - 1; x++) {
            uint32_t f0 = (uint32_t)x, f1 = (uint32_t)(x + 1);
            uint32_t b0 = off + f0, b1 = off + f1;
            indices[cursor++] = f0; indices[cursor++] = f1; indices[cursor++] = b0;
            indices[cursor++] = f1; indices[cursor++] = b1; indices[cursor++] = b0;

            uint32_t bf0 = (uint32_t)((rows - 1) * cols + x), bf1 = bf0 + 1;
            uint32_t bb0 = off + bf0, bb1 = off + bf1;
            indices[cursor++] = bf0; indices[cursor++] = bb0; indices[cursor++] = bf1;
            indices[cursor++] = bf1; indices[cursor++] = bb0; indices[cursor++] = bb1;
        }
        // Left & right edge skirts
        for (int y = 0; y < rows - 1; y++) {
            uint32_t f0 = (uint32_t)(y * cols), f1 = (uint32_t)((y + 1) * cols);
            uint32_t b0 = off + f0, b1 = off + f1;
            indices[cursor++] = f0; indices[cursor++] = b0; indices[cursor++] = f1;
            indices[cursor++] = f1; indices[cursor++] = b0; indices[cursor++] = b1;

            uint32_t rf0 = (uint32_t)(y * cols + (cols - 1)), rf1 = (uint32_t)((y + 1) * cols + (cols - 1));
            uint32_t rb0 = off + rf0, rb1 = off + rf1;
            indices[cursor++] = rf0; indices[cursor++] = rf1; indices[cursor++] = rb0;
            indices[cursor++] = rf1; indices[cursor++] = rb1; indices[cursor++] = rb0;
        }
    }

    p3d_normalize_vertex_normals(verts, totalVerts);

    free(rgba); free(depth); free(smoothZ);

    P3DMesh *mesh = [[P3DMesh alloc] init];
    mesh.vertexData = [NSData dataWithBytesNoCopy:verts length:totalVerts * sizeof(P3DVertex) freeWhenDone:YES];
    mesh.indexData  = [NSData dataWithBytesNoCopy:indices length:cursor * sizeof(uint32_t) freeWhenDone:YES];
    mesh.vertexCount = totalVerts;
    mesh.triangleCount = cursor / 3;
    mesh.textureImage = image;
    mesh.modeLabel = closeBackShell ? @"3D Solid Relief Model" : @"3D Surface Relief Model";
    return mesh;
}

+ (P3DMesh *)buildMultiViewOrbitMeshFromFrames:(NSArray<UIImage *> *)frames
                                     depthMaps:(NSArray<UIImage *> *)depthMaps
                                  azimuthRads:(NSArray<NSNumber *> *)angles {
    NSUInteger nViews = MIN(frames.count, MIN(depthMaps.count, angles.count));
    if (nViews == 0) return nil;
    if (nViews == 1) {
        return [self buildReliefMeshFromImage:frames.firstObject
                                     depthMap:depthMaps.firstObject
                               gridResolution:112
                                  reliefScale:0.36
                               closeBackShell:YES];
    }

    // Reconstruct a closed 360-degree cylindrical-spherical 3D object shell by projecting
    // foreground depth silhouettes from every captured azimuth angle into a unified (theta, y) grid.
    const int segs = 72;   // 5-degree angular resolution around 360 deg
    const int rings = 64;  // Vertical resolution along subject height
    const int gridN = segs * rings;

    float *radiusSum = (float *)calloc((size_t)gridN, sizeof(float));
    float *weightSum = (float *)calloc((size_t)gridN, sizeof(float));
    float *colR = (float *)calloc((size_t)gridN, sizeof(float));
    float *colG = (float *)calloc((size_t)gridN, sizeof(float));
    float *colB = (float *)calloc((size_t)gridN, sizeof(float));
    if (!radiusSum || !weightSum || !colR || !colG || !colB) {
        free(radiusSum); free(weightSum); free(colR); free(colG); free(colB);
        return nil;
    }

    const int sw = 96, sh = 96;
    uint8_t *rgba = (uint8_t *)malloc((size_t)(sw * sh * 4));
    uint8_t *dmap = (uint8_t *)malloc((size_t)(sw * sh));
    if (!rgba || !dmap) {
        free(radiusSum); free(weightSum); free(colR); free(colG); free(colB); free(rgba); free(dmap);
        return nil;
    }

    for (NSUInteger v = 0; v < nViews; v++) {
        if (!p3d_sample_buffers(frames[v], depthMaps[v], sw, sh, rgba, dmap)) continue;
        float camTheta = [angles[v] floatValue];
        float cT = cosf(camTheta), sT = sinf(camTheta);

        for (int y = 4; y < sh - 4; y++) {
            float fy = (float)y / (float)(sh - 1);
            int ringIdx = (int)fminf((float)(rings - 1), fmaxf(0.0f, fy * (float)(rings - 1)));
            for (int x = 4; x < sw - 4; x++) {
                int idx = y * sw + x;
                float d = (float)dmap[idx] / 255.0f;
                if (d < 0.36f) continue; // Ignore far background behind scanned object

                // Local view-space position relative to object center
                float lx = ((float)x / (float)(sw - 1) - 0.5f) * 0.78f;
                float lz = (d - 0.36f) * 0.62f;

                // Rotate by camera azimuth into shared world coordinates
                float wx =  lx * cT + lz * sT;
                float wz = -lx * sT + lz * cT;
                float r = sqrtf(wx * wx + wz * wz);
                if (r < 0.03f) r = 0.03f;

                float theta = atan2f(wz, wx); // [-pi, pi]
                float normT = (theta + (float)M_PI) / (2.0f * (float)M_PI);
                int segIdx = ((int)floorf(normT * (float)segs)) % segs;
                if (segIdx < 0) segIdx += segs;

                // Confidence favors center-facing pixels (cosine falloff from image edge)
                float edgeConf = fmaxf(0.15f, 1.0f - fabsf(lx) * 1.4f) * d;
                int cell = ringIdx * segs + segIdx;
                radiusSum[cell] += r * edgeConf;
                weightSum[cell] += edgeConf;
                colR[cell] += (float)rgba[idx * 4 + 0] * edgeConf;
                colG[cell] += (float)rgba[idx * 4 + 1] * edgeConf;
                colB[cell] += (float)rgba[idx * 4 + 2] * edgeConf;
            }
        }
    }
    free(rgba); free(dmap);

    // Fill sparse angular cells via neighbor diffusion so the 3D shell stays smooth & continuous
    float *rad = (float *)calloc((size_t)gridN, sizeof(float));
    uint8_t *cr = (uint8_t *)calloc((size_t)gridN, 1);
    uint8_t *cg = (uint8_t *)calloc((size_t)gridN, 1);
    uint8_t *cb = (uint8_t *)calloc((size_t)gridN, 1);
    for (int i = 0; i < gridN; i++) {
        if (weightSum[i] > 1e-4f) {
            rad[i] = radiusSum[i] / weightSum[i];
            cr[i] = (uint8_t)fminf(255.0f, colR[i] / weightSum[i]);
            cg[i] = (uint8_t)fminf(255.0f, colG[i] / weightSum[i]);
            cb[i] = (uint8_t)fminf(255.0f, colB[i] / weightSum[i]);
        } else {
            rad[i] = 0.24f;
            cr[i] = 150; cg[i] = 175; cb[i] = 205;
        }
    }

    // 4 diffusion smoothing passes across circular azimuth + vertical rings
    float *radTmp = (float *)malloc((size_t)gridN * sizeof(float));
    if (radTmp) {
        for (int pass = 0; pass < 4; pass++) {
            for (int r = 0; r < rings; r++) {
                int rUp = (r > 0) ? r - 1 : r;
                int rDn = (r < rings - 1) ? r + 1 : r;
                for (int s = 0; s < segs; s++) {
                    int sL = (s + segs - 1) % segs;
                    int sR = (s + 1) % segs;
                    int c = r * segs + s;
                    float avg = (rad[c] * 2.0f + rad[r * segs + sL] + rad[r * segs + sR] +
                                 rad[rUp * segs + s] + rad[rDn * segs + s]) / 6.0f;
                    radTmp[c] = avg;
                    if (weightSum[c] <= 1e-4f) {
                        int srcCell = (weightSum[r * segs + sL] > 1e-4f) ? (r * segs + sL) : (r * segs + sR);
                        cr[c] = cr[srcCell]; cg[c] = cg[srcCell]; cb[c] = cb[srcCell];
                    }
                }
            }
            memcpy(rad, radTmp, (size_t)gridN * sizeof(float));
        }
        free(radTmp);
    }

    // Build closed 3D vertices + cylindrical UV atlas texture (also embed vertex colors)
    int cols = segs + 1; // Seam column duplicated for clean UV wrap
    NSUInteger totalVerts = (NSUInteger)(cols * rings) + 2; // + top & bottom cap centers
    NSUInteger totalTris  = (NSUInteger)(segs * (rings - 1) * 2 + segs * 2);

    P3DVertex *verts = (P3DVertex *)calloc(totalVerts, sizeof(P3DVertex));
    uint32_t *indices = (uint32_t *)malloc(totalTris * 3 * sizeof(uint32_t));
    uint8_t *texBuf = (uint8_t *)calloc((size_t)(segs * rings * 4), 1);

    if (!verts || !indices || !texBuf) {
        free(radiusSum); free(weightSum); free(colR); free(colG); free(colB);
        free(rad); free(cr); free(cg); free(cb);
        free(verts); free(indices); free(texBuf);
        return nil;
    }

    for (int r = 0; r < rings; r++) {
        float v = (float)r / (float)(rings - 1);
        float py = (0.5f - v) * 0.92f;
        // Taper subtly at poles for clean organic sculpture closure
        float poleTaper = sinf(fmaxf(0.06f, fminf((float)M_PI - 0.06f, v * (float)M_PI)));
        float taper = 0.35f + 0.65f * powf(poleTaper, 0.35f);

        for (int s = 0; s <= segs; s++) {
            int ss = s % segs;
            float u = (float)s / (float)segs;
            float theta = u * 2.0f * (float)M_PI - (float)M_PI;
            int cell = r * segs + ss;
            float rr = rad[cell] * taper;

            size_t vi = (size_t)(r * cols + s);
            verts[vi].x = rr * cosf(theta);
            verts[vi].y = py;
            verts[vi].z = rr * sinf(theta);
            verts[vi].u = u;
            verts[vi].v = v;
            verts[vi].r = cr[cell];
            verts[vi].g = cg[cell];
            verts[vi].b = cb[cell];
            verts[vi].a = 255;

            if (s < segs) {
                size_t ti = (size_t)(r * segs + s) * 4;
                texBuf[ti + 0] = cr[cell];
                texBuf[ti + 1] = cg[cell];
                texBuf[ti + 2] = cb[cell];
                texBuf[ti + 3] = 255;
            }
        }
    }

    uint32_t topCenter = (uint32_t)(cols * rings);
    uint32_t botCenter = topCenter + 1;
    verts[topCenter].y =  0.46f; verts[topCenter].u = 0.5f; verts[topCenter].v = 0.0f;
    verts[topCenter].r = cr[0]; verts[topCenter].g = cg[0]; verts[topCenter].b = cb[0]; verts[topCenter].a = 255;
    verts[botCenter].y = -0.46f; verts[botCenter].u = 0.5f; verts[botCenter].v = 1.0f;
    verts[botCenter].r = cr[(rings - 1) * segs]; verts[botCenter].g = cg[(rings - 1) * segs]; verts[botCenter].b = cb[(rings - 1) * segs]; verts[botCenter].a = 255;

    NSUInteger cursor = 0;
    for (int r = 0; r < rings - 1; r++) {
        for (int s = 0; s < segs; s++) {
            uint32_t tl = (uint32_t)(r * cols + s);
            uint32_t tr = tl + 1;
            uint32_t bl = tl + (uint32_t)cols;
            uint32_t br = bl + 1;
            indices[cursor++] = tl; indices[cursor++] = bl; indices[cursor++] = tr;
            p3d_accumulate_normal(verts, tl, bl, tr);
            indices[cursor++] = tr; indices[cursor++] = bl; indices[cursor++] = br;
            p3d_accumulate_normal(verts, tr, bl, br);
        }
    }
    for (int s = 0; s < segs; s++) {
        uint32_t t0 = (uint32_t)s, t1 = (uint32_t)(s + 1);
        indices[cursor++] = topCenter; indices[cursor++] = t0; indices[cursor++] = t1;
        p3d_accumulate_normal(verts, topCenter, t0, t1);

        uint32_t b0 = (uint32_t)((rings - 1) * cols + s), b1 = b0 + 1;
        indices[cursor++] = botCenter; indices[cursor++] = b1; indices[cursor++] = b0;
        p3d_accumulate_normal(verts, botCenter, b1, b0);
    }
    p3d_normalize_vertex_normals(verts, totalVerts);

    // Bake spherical texture atlas image so OBJ/USDZ viewers render vibrant multi-angle colors
    CGColorSpaceRef rgbCS = CGColorSpaceCreateDeviceRGB();
    CGContextRef tCtx = CGBitmapContextCreate(texBuf, (size_t)segs, (size_t)rings, 8, (size_t)(segs * 4), rgbCS,
                                              kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(rgbCS);
    CGImageRef texCG = tCtx ? CGBitmapContextCreateImage(tCtx) : NULL;
    if (tCtx) CGContextRelease(tCtx);
    UIImage *atlasImg = texCG ? [UIImage imageWithCGImage:texCG scale:1.0 orientation:UIImageOrientationUp] : frames.firstObject;
    if (texCG) CGImageRelease(texCG);

    free(radiusSum); free(weightSum); free(colR); free(colG); free(colB);
    free(rad); free(cr); free(cg); free(cb); free(texBuf);

    P3DMesh *mesh = [[P3DMesh alloc] init];
    mesh.vertexData = [NSData dataWithBytesNoCopy:verts length:totalVerts * sizeof(P3DVertex) freeWhenDone:YES];
    mesh.indexData  = [NSData dataWithBytesNoCopy:indices length:cursor * sizeof(uint32_t) freeWhenDone:YES];
    mesh.vertexCount = totalVerts;
    mesh.triangleCount = cursor / 3;
    mesh.textureImage = atlasImg;
    mesh.modeLabel = [NSString stringWithFormat:@"360° Orbit 3D Scan (%lu Views)", (unsigned long)nViews];
    return mesh;
}

+ (P3DMesh *)buildMeshFromARMeshAnchors:(NSArray *)anchors fallbackImage:(UIImage *)fallbackImage {
    if (anchors.count == 0) return nil;
    Class anchorCls = NSClassFromString(@"ARMeshAnchor");
    if (!anchorCls) return nil;

    NSMutableData *vData = [NSMutableData data];
    NSMutableData *iData = [NSMutableData data];
    uint32_t baseVertexOffset = 0;

    for (id anchor in anchors) {
        if (![anchor isKindOfClass:anchorCls]) continue;
        id geom = [anchor valueForKey:@"geometry"];
        if (!geom) continue;

        id vSrc = [geom valueForKey:@"vertices"];
        id nSrc = [geom valueForKey:@"normals"];
        id fElem = [geom valueForKey:@"faces"];
        if (!vSrc || !fElem) continue;

        NSInteger vCount = [[vSrc valueForKey:@"count"] integerValue];
        NSInteger vStride = [[vSrc valueForKey:@"stride"] integerValue];
        NSInteger vOffset = [[vSrc valueForKey:@"offset"] integerValue];
        id vBuf = [vSrc valueForKey:@"buffer"];

        NSInteger fCount = [[fElem valueForKey:@"count"] integerValue];
        NSInteger fIdxPerPrim = [[fElem valueForKey:@"indexCountPerPrimitive"] integerValue];
        NSInteger fBPI = [[fElem valueForKey:@"bytesPerIndex"] integerValue];
        id fBuf = [fElem valueForKey:@"buffer"];

        if (!vBuf || !fBuf || vCount <= 0 || fCount <= 0 || fIdxPerPrim != 3) continue;
        const uint8_t *vPtr = (const uint8_t *)((void *(*)(id, SEL))objc_msgSend)(vBuf, NSSelectorFromString(@"contents"));
        const uint8_t *fPtr = (const uint8_t *)((void *(*)(id, SEL))objc_msgSend)(fBuf, NSSelectorFromString(@"contents"));
        const uint8_t *nPtr = NULL;
        NSInteger nStride = 0, nOffset = 0;
        if (nSrc) {
            id nBuf = [nSrc valueForKey:@"buffer"];
            nStride = [[nSrc valueForKey:@"stride"] integerValue];
            nOffset = [[nSrc valueForKey:@"offset"] integerValue];
            if (nBuf) nPtr = (const uint8_t *)((void *(*)(id, SEL))objc_msgSend)(nBuf, NSSelectorFromString(@"contents"));
        }
        if (!vPtr || !fPtr) continue;

        // Read anchor 4x4 transform matrix via simd_float4x4 return from `transform`
        typedef struct { float col[4][4]; } P3DMat4;
        P3DMat4 mat = {{{1,0,0,0},{0,1,0,0},{0,0,1,0},{0,0,0,1}}};
        SEL tfSel = NSSelectorFromString(@"transform");
        if ([anchor respondsToSelector:tfSel]) {
            NSMethodSignature *sig = [anchor methodSignatureForSelector:tfSel];
            if (sig && sig.methodReturnLength == sizeof(P3DMat4)) {
                NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
                [inv setTarget:anchor];
                [inv setSelector:tfSel];
                [inv invoke];
                [inv getReturnValue:&mat];
            }
        }

        for (NSInteger vi = 0; vi < vCount; vi++) {
            const float *p = (const float *)(vPtr + vOffset + vi * vStride);
            float wx = mat.col[0][0] * p[0] + mat.col[1][0] * p[1] + mat.col[2][0] * p[2] + mat.col[3][0];
            float wy = mat.col[0][1] * p[0] + mat.col[1][1] * p[1] + mat.col[2][1] * p[2] + mat.col[3][1];
            float wz = mat.col[0][2] * p[0] + mat.col[1][2] * p[1] + mat.col[2][2] * p[2] + mat.col[3][2];

            P3DVertex vert;
            memset(&vert, 0, sizeof(vert));
            vert.x = wx; vert.y = wy; vert.z = wz;
            if (nPtr) {
                const float *np = (const float *)(nPtr + nOffset + vi * nStride);
                vert.nx = np[0]; vert.ny = np[1]; vert.nz = np[2];
            } else {
                vert.nz = 1.0f;
            }
            vert.u = fmodf(fabsf(wx * 1.5f), 1.0f);
            vert.v = fmodf(fabsf(wy * 1.5f), 1.0f);
            // Holographic LiDAR height-tinted vertex colors
            float t = fminf(1.0f, fmaxf(0.0f, (wy + 0.5f)));
            vert.r = (uint8_t)(80.0f + 160.0f * t);
            vert.g = (uint8_t)(190.0f + 50.0f * (1.0f - fabsf(t - 0.5f)));
            vert.b = (uint8_t)(245.0f - 90.0f * t);
            vert.a = 255;
            [vData appendBytes:&vert length:sizeof(P3DVertex)];
        }

        NSInteger totalIdx = fCount * 3;
        for (NSInteger fi = 0; fi < totalIdx; fi++) {
            uint32_t localIdx = 0;
            if (fBPI == 2) {
                uint16_t i16 = 0;
                memcpy(&i16, fPtr + fi * 2, 2);
                localIdx = i16;
            } else {
                memcpy(&localIdx, fPtr + fi * 4, 4);
            }
            uint32_t globalIdx = baseVertexOffset + localIdx;
            [iData appendBytes:&globalIdx length:sizeof(uint32_t)];
        }
        baseVertexOffset += (uint32_t)vCount;
    }

    if (baseVertexOffset == 0 || iData.length == 0) return nil;

    // Recenter mesh around origin so viewer orbit camera frames it immediately
    P3DVertex *verts = (P3DVertex *)vData.mutableBytes;
    float cx = 0, cy = 0, cz = 0;
    for (uint32_t i = 0; i < baseVertexOffset; i++) {
        cx += verts[i].x; cy += verts[i].y; cz += verts[i].z;
    }
    cx /= baseVertexOffset; cy /= baseVertexOffset; cz /= baseVertexOffset;
    float maxR = 0.001f;
    for (uint32_t i = 0; i < baseVertexOffset; i++) {
        verts[i].x -= cx; verts[i].y -= cy; verts[i].z -= cz;
        float r = sqrtf(verts[i].x * verts[i].x + verts[i].y * verts[i].y + verts[i].z * verts[i].z);
        if (r > maxR) maxR = r;
    }
    float normScale = 0.65f / maxR;
    for (uint32_t i = 0; i < baseVertexOffset; i++) {
        verts[i].x *= normScale; verts[i].y *= normScale; verts[i].z *= normScale;
    }

    P3DMesh *mesh = [[P3DMesh alloc] init];
    mesh.vertexData = vData;
    mesh.indexData = iData;
    mesh.vertexCount = baseVertexOffset;
    mesh.triangleCount = iData.length / (3 * sizeof(uint32_t));
    mesh.textureImage = fallbackImage;
    mesh.modeLabel = @"LiDAR Volumetric 3D Mesh";
    return mesh;
}

@end
