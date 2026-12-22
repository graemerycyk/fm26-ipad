// Runtime texture conversion for Metal devices without BC sampling.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <objc/runtime.h>
#import <stdatomic.h>
#include "BC.h"

typedef id<MTLTexture> (*CreateTexture)(id,SEL,MTLTextureDescriptor *) __attribute__((ns_returns_retained));
typedef void (*UploadTexture)(id,SEL,MTLRegion,NSUInteger,NSUInteger,const void *,NSUInteger,NSUInteger);
typedef void (*UploadBuffer)(id,SEL,id<MTLBuffer>,NSUInteger,NSUInteger,NSUInteger,MTLSize,id<MTLTexture>,NSUInteger,NSUInteger,MTLOrigin);
static CreateTexture create;
static UploadTexture upload;
static UploadBuffer blit;
static char formatKey;

// Use reduced colour precision for large, single-slice linear textures.
// Keep sRGB, explicit views, render targets and small artwork at full precision.
static bool canUsePackedPixels(MTLTextureDescriptor *d, unsigned fmt) {
    return !(fmt & 1u) && d.textureType == MTLTextureType2D && d.arrayLength == 1 &&
           d.sampleCount == 1 && d.width >= 512 && d.height >= 512 &&
           (d.usage == MTLTextureUsageShaderRead || d.usage == MTLTextureUsageUnknown);
}

static NSUInteger pixelBytes(id<MTLTexture> tex) {
    return (tex.pixelFormat == MTLPixelFormatA1BGR5Unorm ||
            tex.pixelFormat == MTLPixelFormatABGR4Unorm) ? 2 : 4;
}
static atomic_uint blits;
static id<MTLTexture> createMobileTexture(id self,SEL sel,MTLTextureDescriptor *desc) __attribute__((ns_returns_retained));
static id<MTLTexture> createMobileTexture(id self,SEL sel,MTLTextureDescriptor *desc) {
    unsigned fmt=(unsigned)desc.pixelFormat;
    if(fmt<130 || fmt>135) return create(self,sel,desc);
    MTLTextureDescriptor *replacement=[desc copy];
    const MTLPixelFormat full = (fmt & 1) ? MTLPixelFormatRGBA8Unorm_sRGB : MTLPixelFormatRGBA8Unorm;
    replacement.pixelFormat = canUsePackedPixels(desc,fmt) ?
        (fmt == 130 ? MTLPixelFormatA1BGR5Unorm : MTLPixelFormatABGR4Unorm) : full;
    id<MTLTexture> t = create(self,sel,replacement);
    if (!t && replacement.pixelFormat != full) {
        replacement.pixelFormat = full;
        t = create(self,sel,replacement);
    }
    if(t) objc_setAssociatedObject(t,&formatKey,@(fmt),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return t;
}
static bool fitRegion(id<MTLTexture> t, NSUInteger level, MTLOrigin o, MTLSize *s) {
    if(level>=t.mipmapLevelCount || level>=32 || s->depth!=1 || !s->width || !s->height) return false;
    NSUInteger w=MAX(1,t.width>>level),h=MAX(1,t.height>>level);
    if(o.x>=w || o.y>=h || w>16384 || h>16384) return false;
    s->width=MIN(w-o.x,s->width); s->height=MIN(h-o.y,s->height);
    return true;
}
static void uploadMobile(id t,SEL sel,MTLRegion r,NSUInteger level,NSUInteger slice,const void *bytes,NSUInteger stride,NSUInteger imageBytes) {
    unsigned fmt=[objc_getAssociatedObject(t,&formatKey) unsignedIntValue];
    if(!fmt) return upload(t,sel,r,level,slice,bytes,stride,imageBytes);
    if (!bytes || r.size.width > 16384) return;
    if (!stride) stride = ((r.size.width+3)/4) * (fmt<132 ? 8 : 16);
    if (!fitRegion(t,level,r.origin,&r.size)) return;
    const size_t width = r.size.width, height = r.size.height;
    const size_t blockRows = (height+3)/4, minRow = ((width+3)/4)*(fmt<132 ? 8 : 16);
    if (stride < minRow || stride > PTRDIFF_MAX ||
        blockRows-1 > (PTRDIFF_MAX-minRow)/stride) return;
    const size_t bpp = pixelBytes(t), row = width*bpp;
    // replaceRegion consumes the source synchronously. Each strip starts on
    // a BC block boundary, retaining the original (possibly padded) row pitch.
    const size_t strip = 64;
    void *pixels = malloc(row*MIN(strip,height));
    if (!pixels) { fprintf(stderr,"SHIM texture scratch allocation failed\n"); return; }
    for (size_t y=0; y<height; y+=strip) {
        MTLRegion part = r;
        part.origin.y += y;
        part.size.height = MIN(strip,height-y);
        const uint8_t *start = (const uint8_t *)bytes + (y/4)*stride;
        if (!bc_decode_pixels(fmt,start,stride,pixels,row,width,part.size.height,bpp)) {
            fprintf(stderr,"SHIM texture strip decode failed\n");
            break;
        }
        upload(t,sel,part,level,slice,pixels,row,row*part.size.height);
    }
    free(pixels);
}
static void blitMobile(id encoder,SEL sel,id<MTLBuffer> src,NSUInteger off,NSUInteger stride,NSUInteger img,MTLSize s,id<MTLTexture> t,NSUInteger slice,NSUInteger level,MTLOrigin o) {
    unsigned fmt=[objc_getAssociatedObject(t,&formatKey) unsignedIntValue];
    if(!fmt) return blit(encoder,sel,src,off,stride,img,s,t,slice,level,o);
    if(s.width>16384) return;
    if(!stride) stride=((s.width+3)/4)*(fmt<132?8:16);
    if(!fitRegion(t,level,o,&s) || src.storageMode!=MTLStorageModeShared || !src.contents || off>src.length) {
        fprintf(stderr,"SHIM unsupported BC blit source\n"); return;
    }
    NSUInteger payload=((s.width+3)/4)*(fmt<132?8:16), rows=(s.height+3)/4;
    NSUInteger remaining=src.length-off;
    if(stride<payload || payload>remaining || (rows-1)>(remaining-payload)/stride) {
        fprintf(stderr,"SHIM invalid BC row data\n"); return;
    }
    // A scheduled GPU copy retains its own staging buffer until completion.
    const NSUInteger bpp=pixelBytes(t);
    NSUInteger row=(s.width*bpp+255)&~(NSUInteger)255;
    id<MTLBuffer> temp=[t.device newBufferWithLength:row*s.height options:MTLResourceStorageModeShared];
    if(temp && bc_decode_pixels(fmt,(const uint8_t *)src.contents+off,stride,temp.contents,row,s.width,s.height,bpp)){
        blit(encoder,sel,temp,0,row,row*s.height,s,t,slice,level,o);
        if(atomic_fetch_add(&blits,1)<3) fprintf(stderr,"SHIM decoded BC buffer upload %lu x %lu\n",(unsigned long)s.width,(unsigned long)s.height);
    } else fprintf(stderr,"SHIM BC blit conversion failed\n");
}
// The previous storage conversion eliminated the separate managed copy.
// Keep normal Metal command ordering and completion. No extra CPU copy exists.
static void syncUnifiedResource(id encoder,SEL sel,id<MTLResource> resource) {
    static atomic_uint logged;
    if(atomic_fetch_add(&logged,1)<2) fprintf(stderr,"SHIM unified resource sync, mode %lu\n",(unsigned long)resource.storageMode);
}
static void syncUnifiedTexture(id encoder,SEL sel,id<MTLTexture> tex,NSUInteger slice,NSUInteger level) {
    syncUnifiedResource(encoder,sel,tex);
}
static void adaptSyncMethods(Class cls) {
    if(!cls) return;
    class_replaceMethod(cls,NSSelectorFromString(@"synchronizeResource:"),(IMP)syncUnifiedResource,"v@:@");
    class_replaceMethod(cls,NSSelectorFromString(@"synchronizeTexture:slice:level:"),(IMP)syncUnifiedTexture,"v@:@QQ");
}

__attribute__((constructor)) static void registerBC(void) {
    @autoreleasepool {
        id<MTLDevice> device=MTLCreateSystemDefaultDevice();
        if(!device) return;
        MTLTextureDescriptor *desc=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:4 height:4 mipmapped:NO];
        id<MTLTexture> t=[device newTextureWithDescriptor:desc];
        id<MTLCommandQueue> queue=[device newCommandQueue];
        id<MTLCommandBuffer> cb=[queue commandBuffer];
        id<MTLBlitCommandEncoder> enc=[cb blitCommandEncoder];
        Method m1=class_getInstanceMethod(object_getClass(device),@selector(newTextureWithDescriptor:));
        Method m2=class_getInstanceMethod(object_getClass(t),@selector(replaceRegion:mipmapLevel:slice:withBytes:bytesPerRow:bytesPerImage:));
        Method m3=class_getInstanceMethod(object_getClass(enc),@selector(copyFromBuffer:sourceOffset:sourceBytesPerRow:sourceBytesPerImage:sourceSize:toTexture:destinationSlice:destinationLevel:destinationOrigin:));
        adaptSyncMethods(object_getClass(enc));
        [enc endEncoding];
        if(device.supportsBCTextureCompression) return;
        if(m1 && m2 && m3) {
            upload=(UploadTexture)method_setImplementation(m2,(IMP)uploadMobile);
            blit=(UploadBuffer)method_setImplementation(m3,(IMP)blitMobile);
            create=(CreateTexture)method_setImplementation(m1,(IMP)createMobileTexture);
            fprintf(stderr,"SHIM BC adapter ready\n");
        }
    }
}
