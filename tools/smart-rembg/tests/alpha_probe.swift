// usage: swift tests/alpha_probe.swift <file.mov> <seconds>  -> prints JSON {containsAlpha, alphaMax, opaqueFrac}
// Reads one frame with Apple's own decoder (AVFoundation); ffmpeg cannot be trusted for HEVC-with-alpha.
import AVFoundation
import Foundation

let url = URL(fileURLWithPath: CommandLine.arguments[1])
let t = Double(CommandLine.arguments[2]) ?? 0
let asset = AVURLAsset(url: url)
let track = asset.tracks(withMediaType: .video)[0]
var contains = false
if let fd = track.formatDescriptions.first {
    let ext = CMFormatDescriptionGetExtensions(fd as! CMFormatDescription) as? [String: Any]
    contains = (ext?["ContainsAlphaChannel"] as? Bool) ?? false
}
let reader = try! AVAssetReader(asset: asset)
reader.timeRange = CMTimeRange(start: CMTime(seconds: t, preferredTimescale: 600), duration: CMTime(seconds: 0.2, preferredTimescale: 600))
let out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
reader.add(out)
reader.startReading()
guard let sb = out.copyNextSampleBuffer(), let pb = CMSampleBufferGetImageBuffer(sb) else { print("{\"error\":\"no frame\"}"); exit(1) }
CVPixelBufferLockBaseAddress(pb, .readOnly)
let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb), bpr = CVPixelBufferGetBytesPerRow(pb)
let p = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt8.self)
var mx: UInt8 = 0, opaque = 0
for y in 0..<h { for x in 0..<w { let a = p[y * bpr + x * 4 + 3]; if a > mx { mx = a }; if a > 127 { opaque += 1 } } }
print("{\"containsAlpha\":\(contains),\"alphaMax\":\(mx),\"opaqueFrac\":\(Double(opaque) / Double(w * h)),\"size\":[\(w),\(h)]}")
