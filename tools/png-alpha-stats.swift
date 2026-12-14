import CoreGraphics
import Foundation
import ImageIO

// png-alpha-stats <png> [<input.png>]: one JSON line of a PNG's alpha and white facts, for the Ming-Image acceptances
// (0.5.0; the input since 0.5.1).
//   opaque       every pixel has α = 255
//   soft         fraction of pixels with α ≤ 241 (α < 0.95), the plugin's back_layer_translucent measure (> 0.10 warns)
//   clear        fraction of pixels with α ≤ 12, Ming-Image's native-alpha measure
//   white        fraction of pixels exactly (255, 255, 255, 255): where an opaque request's clear canvas was filled
// With an input (plugin 0.5.1's measure, AB-A-0375), also:
//   input_opaque fraction of the layer's pixels where the input, sampled nearest to the layer's size, is at α ≥ 242
//   soft_within  of those pixels, the fraction with α ≤ 241: back_layer_translucent fires when input_opaque ≥ 0.05 and
//                soft_within > 0.10 (`backLayerIsTranslucent` in gaea-plugin-ming-image's LayerPlugin.swift)
// Pixels are read straight (unpremultiplied) from the file's own bytes through ImageIO, 8 bits a channel.
func rgba(_ path: String) -> (CGImage, [UInt8])? {
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
    var buf = [UInt8](repeating: 0, count: img.width * img.height * 4)
    let ctx = CGContext(data: &buf, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: img.width * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
    return (img, buf)
}
guard (2...3).contains(CommandLine.arguments.count), let (img, buf) = rgba(CommandLine.arguments[1]) else {
    FileHandle.standardError.write("usage: png-alpha-stats <png> [<input.png>]\n".data(using: .utf8)!); exit(2)
}
let w = img.width, h = img.height
var soft = 0, clear = 0, white = 0, minAlpha = 255
for i in stride(from: 0, to: buf.count, by: 4) {
    let a = Int(buf[i + 3])
    minAlpha = min(minAlpha, a)
    if a <= 241 { soft += 1 }
    if a <= 12 { clear += 1 }
    if a == 255, buf[i] == 255, buf[i + 1] == 255, buf[i + 2] == 255 { white += 1 }
}
let n = Double(w * h)
var within = ""
if CommandLine.arguments.count == 3 {
    guard let (inp, ib) = rgba(CommandLine.arguments[2]) else {
        FileHandle.standardError.write("png-alpha-stats: can't read \(CommandLine.arguments[2])\n".data(using: .utf8)!); exit(2)
    }
    var counted = 0, softIn = 0
    for y in 0..<h {
        let iy = min(inp.height - 1, (2 * y + 1) * inp.height / (2 * h))
        for x in 0..<w {
            let ix = min(inp.width - 1, (2 * x + 1) * inp.width / (2 * w))
            if ib[(iy * inp.width + ix) * 4 + 3] < 242 { continue }
            counted += 1
            if buf[(y * w + x) * 4 + 3] <= 241 { softIn += 1 }
        }
    }
    within = String(format: ",\"input_opaque\":%.4f,\"soft_within\":%.4f", Double(counted) / n,
                    counted > 0 ? Double(softIn) / Double(counted) : 0)
}
let alphaInfo = img.alphaInfo
let hasAlphaChannel = !(alphaInfo == .none || alphaInfo == .noneSkipFirst || alphaInfo == .noneSkipLast)
print(String(format: "{\"width\":%d,\"height\":%d,\"alpha_channel\":%@,\"opaque\":%@,\"min_alpha\":%d,\"soft\":%.4f,\"clear\":%.4f,\"white\":%.4f%@}",
             w, h, hasAlphaChannel ? "true" : "false", minAlpha == 255 ? "true" : "false", minAlpha,
             Double(soft) / n, Double(clear) / n, Double(white) / n, within))
