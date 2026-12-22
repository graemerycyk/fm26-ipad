// Check the actual GPU interpretation of the packed words, independently of
// the CPU test. All texels are generated here. A device build is unnecessary.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <math.h>
#include <stdio.h>
#include "BC.h"

static BOOL checkTexture(id<MTLDevice> device, id<MTLComputePipelineState> pipeline,
                         unsigned bc, MTLPixelFormat format) {
    // Red, green, blue and transparent black. Endpoints select colour zero.
    const uint16_t primaries[] = {0xf800, 0x07e0, 0x001f};
    uint8_t input[64] = {0};
    const size_t blockSize = bc == 130 ? 8 : 16;
    for (unsigned i = 0; i < 3; i++) {
        uint8_t *block = input + i * blockSize;
        if (bc == 132) block[0] = block[1] = 0xff;
        if (bc == 134) block[0] = 255;
        block[blockSize-8] = (uint8_t)primaries[i];
        block[blockSize-7] = (uint8_t)(primaries[i] >> 8);
    }
    if (bc == 130) input[3 * blockSize + 4] = 0xff;
    uint16_t packed[16];
    if (!bc_decode_pixels(bc, input, 0, packed, sizeof(packed), 16, 1, 2)) return NO;

    MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:format
        width:16 height:1 mipmapped:NO];
    desc.storageMode = MTLStorageModeShared;
    id<MTLTexture> tex = [device newTextureWithDescriptor:desc];
    id<MTLBuffer> out = [device newBufferWithLength:16 * 4 * sizeof(float)
                                             options:MTLResourceStorageModeShared];
    if (!tex || !out) return NO;
    [tex replaceRegion:MTLRegionMake2D(0, 0, 16, 1) mipmapLevel:0
             withBytes:packed bytesPerRow:sizeof(packed)];
    id<MTLCommandQueue> queue = [device newCommandQueue];
    id<MTLCommandBuffer> commands = [queue commandBuffer];
    id<MTLComputeCommandEncoder> enc = [commands computeCommandEncoder];
    [enc setComputePipelineState:pipeline];
    [enc setTexture:tex atIndex:0];
    [enc setBuffer:out offset:0 atIndex:0];
    [enc dispatchThreads:MTLSizeMake(16, 1, 1) threadsPerThreadgroup:MTLSizeMake(16, 1, 1)];
    [enc endEncoding];
    [commands commit];
    [commands waitUntilCompleted];
    if (commands.status != MTLCommandBufferStatusCompleted) return NO;
    const float *rgba = out.contents;
    for (unsigned i = 0; i < 16; ++i) {
        for (unsigned c = 0; c < 4; ++c) {
            float expected = i < 12 && (c == 3 || c == i/4) ? 1.f : 0.f;
            if (!(fabsf(rgba[i*4+c] - expected) < 0.005f)) return NO;
        }
    }
    return YES;
}

int main(void) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) {
            fprintf(stderr, "Metal device unavailable. Run on an Apple silicon Mac.\n");
            return 1;
        }
        NSString *source = @"#include <metal_stdlib>\n"
            "using namespace metal;\n"
            "kernel void readPixels(texture2d<float, access::read> tex [[texture(0)]], "
            "device float4 *out [[buffer(0)]], uint x [[thread_position_in_grid]]) "
            "{ out[x] = tex.read(uint2(x, 0)); }";
        NSError *error = nil;
        id<MTLLibrary> lib = [device newLibraryWithSource:source options:nil error:&error];
        if (!lib) return 1;
        id<MTLComputePipelineState> pipeline = [device
            newComputePipelineStateWithFunction:[lib newFunctionWithName:@"readPixels"] error:&error];
        if (!pipeline || !checkTexture(device, pipeline, 130, MTLPixelFormatA1BGR5Unorm) ||
            !checkTexture(device, pipeline, 132, MTLPixelFormatABGR4Unorm) ||
            !checkTexture(device, pipeline, 134, MTLPixelFormatABGR4Unorm)) {
            fprintf(stderr, "Packed Metal texture check failed.\n");
            return 1;
        }
        puts("Metal texture readback passed for primary colours and transparency.");
        return 0;
    }
}
