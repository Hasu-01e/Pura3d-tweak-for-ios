#import "P3DMetalParallaxView.h"
#import "P3DCompat.h"
#import <QuartzCore/QuartzCore.h>
#import <Metal/Metal.h>
#import <simd/simd.h>
#import <dlfcn.h>

typedef struct {
    float tiltX;
    float tiltY;
    float depthScale;
    float focusPlane;
    float dollyZoom;
    float imgAspect;
    float viewAspect;
    float aspectFill;
    float enableLight;
    float enableBokeh;
    float enableGlow;
    float steps;
} P3DMetalUniforms;

static NSString * const kP3DMetalShaderSource = @"\n"
"#include <metal_stdlib>\n"
"using namespace metal;\n"
"\n"
"struct VertexOut {\n"
"    float4 position [[position]];\n"
"    float2 uv;\n"
"};\n"
"\n"
"struct Uniforms {\n"
"    float tiltX;\n"
"    float tiltY;\n"
"    float depthScale;\n"
"    float focusPlane;\n"
"    float dollyZoom;\n"
"    float imgAspect;\n"
"    float viewAspect;\n"
"    float aspectFill;\n"
"    float enableLight;\n"
"    float enableBokeh;\n"
"    float enableGlow;\n"
"    float steps;\n"
"};\n"
"\n"
"vertex VertexOut pura3d_vertex(uint vid [[vertex_id]]) {\n"
"    const float2 pos[4] = {\n"
"        float2(-1.0, -1.0), float2(1.0, -1.0),\n"
"        float2(-1.0,  1.0), float2(1.0,  1.0)\n"
"    };\n"
"    const float2 uvs[4] = {\n"
"        float2(0.0, 1.0), float2(1.0, 1.0),\n"
"        float2(0.0, 0.0), float2(1.0, 0.0)\n"
"    };\n"
"    VertexOut out;\n"
"    out.position = float4(pos[vid], 0.0, 1.0);\n"
"    out.uv = uvs[vid];\n"
"    return out;\n"
"}\n"
"\n"
"fragment float4 pura3d_pom_fragment(VertexOut in [[stage_in]],\n"
"                                    texture2d<float> colorTex [[texture(0)]],\n"
"                                    texture2d<float> depthTex [[texture(1)]],\n"
"                                    constant Uniforms &u [[buffer(0)]]) {\n"
"    constexpr sampler s(address::clamp_to_edge, filter::linear);\n"
"\n"
"    // Aspect-correct UV mapping (AspectFill for LockScreen, AspectFit for Photos viewer)\n"
"    float2 uv = in.uv - 0.5;\n"
"    float ratio = u.viewAspect / max(u.imgAspect, 0.001);\n"
"    if (u.aspectFill > 0.5) {\n"
"        if (ratio > 1.0) { uv.y /= ratio; } else { uv.x *= ratio; }\n"
"    } else {\n"
"        if (ratio > 1.0) { uv.x *= ratio; } else { uv.y /= ratio; }\n"
"    }\n"
"\n"
"    // Subtle overscan (4%) so deep perspective shift never exposes black frame edges\n"
"    float baseZoom = 1.045 + u.dollyZoom * 0.14;\n"
"    uv = uv / baseZoom + 0.5;\n"
"\n"
"    if (u.aspectFill < 0.5) {\n"
"        if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {\n"
"            return float4(0.02, 0.025, 0.04, 1.0);\n"
"        }\n"
"    }\n"
"\n"
"    // Ray-Marched Parallax Occlusion Mapping (POM) for authentic volumetric relief\n"
"    int numSteps = clamp((int)u.steps, 8, 24);\n"
"    float2 viewShift = float2(u.tiltX, u.tiltY) * u.depthScale * 0.055;\n"
"\n"
"    // Dolly-Zoom (Vertigo 3D): radially shift foreground outward more than background\n"
"    float2 radial = (uv - 0.5) * (u.dollyZoom * u.depthScale * 0.12);\n"
"    float2 totalShift = viewShift + radial;\n"
"\n"
"    float2 startUV = uv - totalShift * (1.0 - u.focusPlane);\n"
"    float2 endUV   = uv + totalShift * u.focusPlane;\n"
"    float2 deltaUV = (endUV - startUV) / float(numSteps);\n"
"\n"
"    float2 curUV = startUV;\n"
"    float curLayerDepth = 1.0;\n"
"    float layerStep = 1.0 / float(numSteps);\n"
"    float sampledDepth = depthTex.sample(s, clamp(curUV, 0.002, 0.998)).r;\n"
"\n"
"    for (int i = 0; i < 24; i++) {\n"
"        if (i >= numSteps || curLayerDepth <= sampledDepth) break;\n"
"        curUV += deltaUV;\n"
"        curLayerDepth -= layerStep;\n"
"        sampledDepth = depthTex.sample(s, clamp(curUV, 0.002, 0.998)).r;\n"
"    }\n"
"\n"
"    // 4-iteration binary refinement for razor-sharp silhouette occlusion\n"
"    float2 prevUV = curUV - deltaUV;\n"
"    float prevLayer = curLayerDepth + layerStep;\n"
"    float2 loUV = prevUV;\n"
"    float2 hiUV = curUV;\n"
"    float loLayer = prevLayer;\n"
"    float hiLayer = curLayerDepth;\n"
"    for (int b = 0; b < 4; b++) {\n"
"        float2 midUV = 0.5 * (loUV + hiUV);\n"
"        float midLayer = 0.5 * (loLayer + hiLayer);\n"
"        float midDepth = depthTex.sample(s, clamp(midUV, 0.002, 0.998)).r;\n"
"        if (midLayer > midDepth) {\n"
"            loUV = midUV; loLayer = midLayer;\n"
"        } else {\n"
"            hiUV = midUV; hiLayer = midLayer;\n"
"        }\n"
"    }\n"
"    float2 finalUV = clamp(0.5 * (loUV + hiUV), 0.001, 0.999);\n"
"    float finalDepth = depthTex.sample(s, finalUV).r;\n"
"    float3 color = colorTex.sample(s, finalUV).rgb;\n"
"\n"
"    // Optional XMAGE Depth-Aware Background Micro-Bokeh\n"
"    if (u.enableBokeh > 0.5) {\n"
"        float bgFactor = clamp((u.focusPlane - finalDepth - 0.08) * 1.9, 0.0, 1.0);\n"
"        if (bgFactor > 0.04) {\n"
"            float r = bgFactor * 0.0045 * u.depthScale;\n"
"            float3 blurCol = color * 0.36;\n"
"            blurCol += colorTex.sample(s, clamp(finalUV + float2( r,  0), 0.001, 0.999)).rgb * 0.16;\n"
"            blurCol += colorTex.sample(s, clamp(finalUV + float2(-r,  0), 0.001, 0.999)).rgb * 0.16;\n"
"            blurCol += colorTex.sample(s, clamp(finalUV + float2( 0,  r), 0.001, 0.999)).rgb * 0.16;\n"
"            blurCol += colorTex.sample(s, clamp(finalUV + float2( 0, -r), 0.001, 0.999)).rgb * 0.16;\n"
"            color = mix(color, blurCol, bgFactor * 0.72);\n"
"        }\n"
"    }\n"
"\n"
"    // Pura 90 Dynamic Light & Shadow Normal Shading (tilting shifts micro-lighting over 3D posture)\n"
"    if (u.enableLight > 0.5 || u.enableGlow > 0.5) {\n"
"        float2 eps = float2(1.0 / max(float(depthTex.get_width()), 64.0), 1.0 / max(float(depthTex.get_height()), 64.0)) * 2.0;\n"
"        float dL = depthTex.sample(s, clamp(finalUV - float2(eps.x, 0.0), 0.001, 0.999)).r;\n"
"        float dR = depthTex.sample(s, clamp(finalUV + float2(eps.x, 0.0), 0.001, 0.999)).r;\n"
"        float dU = depthTex.sample(s, clamp(finalUV - float2(0.0, eps.y), 0.001, 0.999)).r;\n"
"        float dD = depthTex.sample(s, clamp(finalUV + float2(0.0, eps.y), 0.001, 0.999)).r;\n"
"        float3 normal = normalize(float3((dL - dR) * 3.2 * u.depthScale, (dU - dD) * 3.2 * u.depthScale, 1.0));\n"
"\n"
"        if (u.enableLight > 0.5) {\n"
"            float3 lightDir = normalize(float3(-u.tiltX * 1.15 + 0.15, -u.tiltY * 1.15 - 0.25, 1.0));\n"
"            float ndotl = clamp(dot(normal, lightDir), 0.0, 1.0);\n"
"            float3 halfVec = normalize(lightDir + float3(0.0, 0.0, 1.0));\n"
"            float spec = pow(clamp(dot(normal, halfVec), 0.0, 1.0), 22.0);\n"
"            float tiltMag = clamp(length(float2(u.tiltX, u.tiltY)), 0.0, 1.2);\n"
"            color *= mix(0.93, 1.08, ndotl);\n"
"            color += float3(1.0, 0.97, 0.92) * (spec * 0.11 * tiltMag * smoothstep(0.35, 0.85, finalDepth));\n"
"        }\n"
"\n"
"        if (u.enableGlow > 0.5) {\n"
"            float edgeSlope = clamp(length(float2(dR - dL, dD - dU)) * 5.0, 0.0, 1.0);\n"
"            float tiltMag = clamp(length(float2(u.tiltX, u.tiltY)), 0.0, 1.0);\n"
"            float3 xmageRim = mix(float3(0.35, 0.78, 1.0), float3(1.0, 0.76, 0.42), finalUV.x);\n"
"            color += xmageRim * (edgeSlope * tiltMag * 0.14 * smoothstep(0.45, 0.9, finalDepth));\n"
"        }\n"
"    }\n"
"\n"
"    return float4(clamp(color, 0.0, 1.0), 1.0);\n"
"}\n";

@interface P3DMetalParallaxView ()
@property (nonatomic, strong) id<MTLDevice> device;
@property (nonatomic, strong) id<MTLCommandQueue> commandQueue;
@property (nonatomic, strong) id<MTLRenderPipelineState> pipelineState;
@property (nonatomic, strong) id<MTLTexture> colorTexture;
@property (nonatomic, strong) id<MTLTexture> depthTexture;
@property (nonatomic, assign) CGFloat imageAspect;
@property (nonatomic, assign) CGPoint lastTilt;
@property (nonatomic, assign) CGFloat lastDolly;
@end

@implementation P3DMetalParallaxView

+ (BOOL)isSupported {
    return P3DHasMetalSupport();
}

+ (Class)layerClass {
    Class mtlLayer = NSClassFromString(@"CAMetalLayer");
    return mtlLayer ?: [CALayer class];
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _depthIntensity = 1.05;
        _focusPlane = 0.55;
        _enableDynamicLighting = YES;
        _enableDepthBokeh = YES;
        _enableEdgeGlow = YES;
        _ultraQuality = YES;
        _imageAspect = 1.0;
        self.backgroundColor = [UIColor blackColor];
        self.opaque = YES;
        [self setupMetal];
    }
    return self;
}

- (void)setupMetal {
    if (!P3DHasMetalSupport()) return;
    typedef id (*CreateDevFn)(void);
    CreateDevFn createDev = (CreateDevFn)dlsym(RTLD_DEFAULT, "MTLCreateSystemDefaultDevice");
    if (!createDev) return;

    self.device = createDev();
    if (!self.device) return;

    CAMetalLayer *metalLayer = (CAMetalLayer *)self.layer;
    if ([metalLayer respondsToSelector:@selector(setDevice:)]) {
        metalLayer.device = self.device;
        metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
        metalLayer.framebufferOnly = YES;
        metalLayer.contentsScale = [UIScreen mainScreen].scale;
    }

    self.commandQueue = [self.device newCommandQueue];

    NSError *err = nil;
    id<MTLLibrary> lib = [self.device newLibraryWithSource:kP3DMetalShaderSource options:nil error:&err];
    if (!lib || err) return;

    id<MTLFunction> vFn = [lib newFunctionWithName:@"pura3d_vertex"];
    id<MTLFunction> fFn = [lib newFunctionWithName:@"pura3d_pom_fragment"];
    if (!vFn || !fFn) return;

    Class pipeDescCls = NSClassFromString(@"MTLRenderPipelineDescriptor");
    if (!pipeDescCls) return;
    MTLRenderPipelineDescriptor *desc = [[pipeDescCls alloc] init];
    desc.vertexFunction = vFn;
    desc.fragmentFunction = fFn;
    desc.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;

    self.pipelineState = [self.device newRenderPipelineStateWithDescriptor:desc error:&err];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if ([self.layer isKindOfClass:NSClassFromString(@"CAMetalLayer")]) {
        CAMetalLayer *ml = (CAMetalLayer *)self.layer;
        CGFloat scale = [UIScreen mainScreen].scale;
        ml.contentsScale = scale;
        ml.drawableSize = CGSizeMake(MAX(1.0, self.bounds.size.width * scale),
                                     MAX(1.0, self.bounds.size.height * scale));
        [self renderWithTilt:self.lastTilt dolly:self.lastDolly];
    }
}

- (id<MTLTexture>)textureFromUIImage:(UIImage *)image grayscale:(BOOL)grayscale {
    if (!image || !image.CGImage || !self.device) return nil;
    CGImageRef cg = image.CGImage;
    size_t w = CGImageGetWidth(cg);
    size_t h = CGImageGetHeight(cg);
    // Clamp texture dimension safely for all iOS GPUs (iPhone 5S -> iPhone 17/18 Pro)
    const size_t maxTex = 2048;
    if (w > maxTex || h > maxTex) {
        double r = (double)maxTex / (double)MAX(w, h);
        w = (size_t)MAX(16, floor(w * r));
        h = (size_t)MAX(16, floor(h * r));
    }

    if (grayscale) {
        uint8_t *bytes = (uint8_t *)calloc(w * h, 1);
        if (!bytes) return nil;
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceGray();
        CGContextRef ctx = CGBitmapContextCreate(bytes, w, h, 8, w, cs, kCGImageAlphaNone);
        CGColorSpaceRelease(cs);
        if (!ctx) { free(bytes); return nil; }
        CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cg);
        CGContextRelease(ctx);

        Class texDescCls = NSClassFromString(@"MTLTextureDescriptor");
        if (!texDescCls) { free(bytes); return nil; }
        MTLTextureDescriptor *td = [texDescCls texture2DDescriptorWithPixelFormat:MTLPixelFormatR8Unorm width:w height:h mipmapped:NO];
        td.usage = MTLTextureUsageShaderRead;
        id<MTLTexture> tex = [self.device newTextureWithDescriptor:td];
        [tex replaceRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:0 withBytes:bytes bytesPerRow:w];
        free(bytes);
        return tex;
    } else {
        uint8_t *bytes = (uint8_t *)calloc(w * h * 4, 1);
        if (!bytes) return nil;
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(bytes, w, h, 8, w * 4, cs,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGColorSpaceRelease(cs);
        if (!ctx) { free(bytes); return nil; }
        CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cg);
        CGContextRelease(ctx);

        Class texDescCls = NSClassFromString(@"MTLTextureDescriptor");
        if (!texDescCls) { free(bytes); return nil; }
        MTLTextureDescriptor *td = [texDescCls texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:w height:h mipmapped:NO];
        td.usage = MTLTextureUsageShaderRead;
        id<MTLTexture> tex = [self.device newTextureWithDescriptor:td];
        [tex replaceRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:0 withBytes:bytes bytesPerRow:w * 4];
        free(bytes);
        return tex;
    }
}

- (void)setImage:(UIImage *)image depthMap:(UIImage *)depthMap {
    if (!image || !depthMap) return;
    self.imageAspect = image.size.width / MAX(1.0, image.size.height);
    self.colorTexture = [self textureFromUIImage:image grayscale:NO];
    self.depthTexture = [self textureFromUIImage:depthMap grayscale:YES];
    [self renderWithTilt:self.lastTilt dolly:self.lastDolly];
}

- (P3DMetalUniforms)uniformsForTilt:(CGPoint)tilt dolly:(CGFloat)dolly viewSize:(CGSize)viewSize {
    P3DMetalUniforms u;
    u.tiltX = (float)tilt.x;
    u.tiltY = (float)tilt.y;
    u.depthScale = (float)self.depthIntensity;
    u.focusPlane = (float)self.focusPlane;
    u.dollyZoom = (float)dolly;
    u.imgAspect = (float)MAX(0.1, self.imageAspect);
    u.viewAspect = (float)(MAX(1.0, viewSize.width) / MAX(1.0, viewSize.height));
    u.aspectFill = self.aspectFill ? 1.0f : 0.0f;
    u.enableLight = self.enableDynamicLighting ? 1.0f : 0.0f;
    u.enableBokeh = self.enableDepthBokeh ? 1.0f : 0.0f;
    u.enableGlow = self.enableEdgeGlow ? 1.0f : 0.0f;
    u.steps = self.ultraQuality ? 20.0f : 12.0f;
    return u;
}

- (void)renderWithTilt:(CGPoint)tilt dolly:(CGFloat)dolly {
    self.lastTilt = tilt;
    self.lastDolly = dolly;
    if (!self.pipelineState || !self.colorTexture || !self.depthTexture || !self.commandQueue) return;
    if (![self.layer isKindOfClass:NSClassFromString(@"CAMetalLayer")]) return;

    CAMetalLayer *ml = (CAMetalLayer *)self.layer;
    if (ml.drawableSize.width < 2 || ml.drawableSize.height < 2) return;

    @autoreleasepool {
        id<CAMetalDrawable> drawable = [ml nextDrawable];
        if (!drawable) return;

        Class passDescCls = NSClassFromString(@"MTLRenderPassDescriptor");
        if (!passDescCls) return;
        MTLRenderPassDescriptor *pass = [passDescCls renderPassDescriptor];
        pass.colorAttachments[0].texture = drawable.texture;
        pass.colorAttachments[0].loadAction = MTLLoadActionClear;
        pass.colorAttachments[0].storeAction = MTLStoreActionStore;
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0.02, 0.025, 0.04, 1.0);

        id<MTLCommandBuffer> cmd = [self.commandQueue commandBuffer];
        id<MTLRenderCommandEncoder> enc = [cmd renderCommandEncoderWithDescriptor:pass];
        P3DMetalUniforms u = [self uniformsForTilt:tilt dolly:dolly viewSize:self.bounds.size];

        [enc setRenderPipelineState:self.pipelineState];
        [enc setFragmentTexture:self.colorTexture atIndex:0];
        [enc setFragmentTexture:self.depthTexture atIndex:1];
        [enc setFragmentBytes:&u length:sizeof(P3DMetalUniforms) atIndex:0];
        [enc drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
        [enc endEncoding];

        [cmd presentDrawable:drawable];
        [cmd commit];
    }
}

- (UIImage *)snapshotFrameAtTilt:(CGPoint)tilt dolly:(CGFloat)dolly size:(CGSize)size {
    if (!self.device || !self.pipelineState || !self.colorTexture || !self.depthTexture) return nil;
    NSUInteger w = (NSUInteger)MAX(32, floor(size.width));
    NSUInteger h = (NSUInteger)MAX(32, floor(size.height));

    Class texDescCls = NSClassFromString(@"MTLTextureDescriptor");
    Class passDescCls = NSClassFromString(@"MTLRenderPassDescriptor");
    if (!texDescCls || !passDescCls) return nil;
    MTLTextureDescriptor *td = [texDescCls texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:w height:h mipmapped:NO];
    td.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    id<MTLTexture> targetTex = [self.device newTextureWithDescriptor:td];
    if (!targetTex) return nil;

    MTLRenderPassDescriptor *pass = [passDescCls renderPassDescriptor];
    pass.colorAttachments[0].texture = targetTex;
    pass.colorAttachments[0].loadAction = MTLLoadActionClear;
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    pass.colorAttachments[0].clearColor = MTLClearColorMake(0.0, 0.0, 0.0, 1.0);

    id<MTLCommandBuffer> cmd = [self.commandQueue commandBuffer];
    id<MTLRenderCommandEncoder> enc = [cmd renderCommandEncoderWithDescriptor:pass];
    P3DMetalUniforms u = [self uniformsForTilt:tilt dolly:dolly viewSize:CGSizeMake(w, h)];
    [enc setRenderPipelineState:self.pipelineState];
    [enc setFragmentTexture:self.colorTexture atIndex:0];
    [enc setFragmentTexture:self.depthTexture atIndex:1];
    [enc setFragmentBytes:&u length:sizeof(P3DMetalUniforms) atIndex:0];
    [enc drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
    [enc endEncoding];
    [cmd commit];
    [cmd waitUntilCompleted];

    size_t bpr = w * 4;
    uint8_t *raw = (uint8_t *)malloc(bpr * h);
    if (!raw) return nil;
    [targetTex getBytes:raw bytesPerRow:bpr fromRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:0];

    // Convert BGRA -> RGBA for CGImage
    for (size_t i = 0; i < w * h * 4; i += 4) {
        uint8_t b = raw[i];
        raw[i] = raw[i + 2];
        raw[i + 2] = b;
    }

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(raw, w, h, 8, bpr, cs, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    CGImageRef cg = ctx ? CGBitmapContextCreateImage(ctx) : NULL;
    if (ctx) CGContextRelease(ctx);
    free(raw);
    if (!cg) return nil;

    UIImage *out = [UIImage imageWithCGImage:cg scale:1.0 orientation:UIImageOrientationUp];
    CGImageRelease(cg);
    return out;
}

@end
