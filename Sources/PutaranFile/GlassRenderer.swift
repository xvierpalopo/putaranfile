import DonutCore
import MetalKit

/// Mirrors `struct U` in the shader below (48 bytes). Radii/size travel as uniforms so Swift stays the single source.
struct GlassUniforms {
    var size = SIMD2<Float>(Float(DonutGeometry.size), Float(DonutGeometry.size))
    var light = SIMD2<Float>(-50, 70)  // cursor relative to the Donut centre, points, y up
    var radii = SIMD2<Float>(26, 74)  // set per face from DonutGeometry.radii(count:)
    var appear: Float = 0
    var flip: Float = 0
    var hoverT: Float = 0
    var count: Int32 = 1
    var hover: Int32 = -1
    var enabled: UInt32 = 0
}

/// Specular rim + bevel for each Slice, drawn over the blurred backdrop. Compiled at run time (no Xcode / .metallib).
let glassShaderSource = #"""
#include <metal_stdlib>
using namespace metal;

struct U { float2 size; float2 light; float2 radii; float appear; float flip; float hoverT; int count; int hover; uint enabled; };
struct VOut { float4 pos [[position]]; float2 p; };

vertex VOut glass_vs(uint vid [[vertex_id]], constant U &u [[buffer(0)]]) {
    float2 q = float2((vid << 1) & 2, vid & 2);   // one oversized triangle covers the view
    VOut o;
    o.pos = float4(q * 2.0 - 1.0, 0.0, 1.0);
    o.p = (q * 2.0 - 1.0) * 0.5 * u.size;         // points from the centre, y up
    return o;
}

constant float TAU = 6.2831853;
constant float GAP = 2.0;     // half the gap between slices
constant float CORNER = 9.0;
constant float INSET = 1.5;

// Signed distance in points (negative inside) to the rounded slice that contains p.
float slice_sdf(float2 p, int n, float2 radii, float grow, thread int &idx) {
    float r = length(p);
    float theta = atan2(p.x, p.y);                // 0 at the top, clockwise
    if (theta < 0.0) theta += TAU;
    float sector = TAU / float(n);
    idx = int(floor((theta + sector * 0.5) / sector)) % n;
    float delta = theta - float(idx) * sector;
    if (delta > TAU * 0.5) delta -= TAU;
    float edgeT = (n == 1) ? 1.0e3 : (r * sin(sector * 0.5 - fabs(delta)) - GAP);
    float edgeR = min(r - radii.x - INSET + grow, radii.y - INSET + grow - r);
    float2 q = float2(CORNER) - float2(edgeT, edgeR);
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - CORNER;
}

fragment float4 glass_fs(VOut in [[stage_in]], constant U &u [[buffer(0)]]) {
    float2 p = in.p;
    int n = max(u.count, 1), idx = 0, j = 0;
    slice_sdf(p, n, u.radii, 0.0, idx);
    bool hovered = idx >= 0 && idx == u.hover;
    float grow = hovered ? 2.0 * u.hoverT : 0.0;
    float d = slice_sdf(p, n, u.radii, grow, idx);
    float cover = 1.0 - smoothstep(-0.75, 0.75, d);
    if (cover <= 0.002) return float4(0.0);

    // edge normal from the distance field
    float e = 0.7;
    float2 g = float2(slice_sdf(p + float2(e, 0), n, u.radii, grow, j) - slice_sdf(p - float2(e, 0), n, u.radii, grow, j),
                      slice_sdf(p + float2(0, e), n, u.radii, grow, j) - slice_sdf(p - float2(0, e), n, u.radii, grow, j));
    float2 n2 = length(g) > 1.0e-4 ? normalize(g) : float2(0.0);
    float depth = -d;                                                   // points inside the edge

    // the light sits where the cursor is; the rim facing it catches a thin, sharp highlight
    float2 lp = u.light / u.radii.y;
    float2 ldir = length(lp) > 0.05 ? normalize(lp) : normalize(float2(-0.5, 0.7));
    float facing = max(dot(n2, ldir), 0.0);
    float far = max(dot(n2, -ldir), 0.0);
    float near = clamp(1.0 - length(lp) * 0.35, 0.55, 1.0);

    // r,g,b a hair apart across the edge: the subtle chromatic fringe
    float3 band3 = 1.0 - smoothstep(0.0, 1.5, depth + float3(-0.28, 0.0, 0.28));
    float3 band = mix(float3(band3.g), band3, 0.55);                   // mostly white, only a hint of colour at the very edge
    float3 spec = band * (0.18 + 1.05 * pow(facing, 5.0) * near + 0.30 * pow(far, 6.0));
    float soft = 1.0 - smoothstep(0.0, 9.0, depth);                      // inner bevel, a few points deep
    float glow = soft * (0.035 + 0.16 * pow(facing, 2.0));               // lit side of the bevel
    float shade = soft * 0.16 * (1.0 - facing);                          // the far side sinks a little

    float enabled = (idx < 0 || ((u.enabled >> uint(idx)) & 1u) != 0u) ? 1.0 : 0.5;
    float turn = abs(cos(3.1415927 * u.flip));                          // slices ghost out while the Donut turns over
    float fade = idx < 0 ? 1.0 : mix(0.25, 1.0, smoothstep(0.0, 0.6, turn));
    float glint = exp(-pow((p.x - (u.flip - 0.5) * 2.0 * u.radii.y * 1.2) / 22.0, 2.0)) * max(sin(3.1415927 * u.flip), 0.0) * band.g;

    // premultiplied, nearly clear: a faint sheen as the whole body, then bevel, a dark hairline for light wallpapers, then the rim
    float sheen = 0.035 + 0.03 * (p.y / u.radii.y * 0.5 + 0.5) + 0.07 * u.hoverT * (hovered ? 1.0 : 0.0);
    float4 col = float4(float3(sheen), sheen);
    col = float4(0.0, 0.0, 0.0, shade) + col * (1.0 - shade);
    col = float4(float3(glow), glow) + col * (1.0 - glow);
    float hair = (1.0 - smoothstep(0.0, 1.3, abs(depth - 0.9))) * 0.30;  // keeps the edge visible over a white wallpaper
    col = float4(0.0, 0.0, 0.0, hair) + col * (1.0 - hair);
    float3 rimC = clamp((spec + glint * 0.9) * (hovered ? 1.0 + 0.45 * u.hoverT : 1.0), 0.0, 1.0) * float3(0.93, 0.97, 1.0);
    col.rgb += rimC;
    col.a = clamp(col.a + max(rimC.r, max(rimC.g, rimC.b)) * (1.0 - col.a), 0.0, 1.0);
    return col * (cover * enabled * fade * clamp(u.appear, 0.0, 1.0));
}
"""#

@MainActor
final class GlassRenderer: NSObject, MTKViewDelegate {
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    var uniforms = GlassUniforms()
    private(set) var drawCount = 0

    /// Compiles the shader. The error text is Metal's own compiler log, so a typo in the MSL is visible, not silent.
    static func makePipeline(device: MTLDevice) throws -> (MTLRenderPipelineState, [String]) {
        let lib = try device.makeLibrary(source: glassShaderSource, options: nil)
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = lib.makeFunction(name: "glass_vs")
        d.fragmentFunction = lib.makeFunction(name: "glass_fs")
        d.colorAttachments[0].pixelFormat = .bgra8Unorm
        return (try device.makeRenderPipelineState(descriptor: d), lib.functionNames.sorted())
    }

    init?(view: MTKView) {
        guard let device = MTLCreateSystemDefaultDevice(), let q = device.makeCommandQueue() else { return nil }
        do { pipeline = try Self.makePipeline(device: device).0 } catch {
            FileHandle.standardError.write(Data("Metal shader failed: \(error)\n".utf8))
            return nil
        }
        queue = q
        super.init()
        view.device = device
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.framebufferOnly = true
        view.isPaused = true  // never a free-running loop: frames are drawn on demand (see DonutController)
        view.enableSetNeedsDisplay = false
        view.autoResizeDrawable = true
        view.delegate = self
        (view.layer as? CAMetalLayer)?.isOpaque = false
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let rpd = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let cb = queue.makeCommandBuffer(), let enc = cb.makeRenderCommandEncoder(descriptor: rpd) else { return }
        enc.setRenderPipelineState(pipeline)
        enc.setVertexBytes(&uniforms, length: MemoryLayout<GlassUniforms>.stride, index: 0)
        enc.setFragmentBytes(&uniforms, length: MemoryLayout<GlassUniforms>.stride, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        cb.present(drawable)
        cb.commit()
        drawCount += 1
    }
}
