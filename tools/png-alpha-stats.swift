import CoreGraphics
import Foundation
import ImageIO

// png-alpha-stats <png>: one JSON line of a PNG's alpha and white facts, for the Ming-Image acceptances (0.5.0).
//   opaque       every pixel has α = 255
//   soft         fraction of pixels with α ≤ 241 (α < 0.95), the plugin's back_layer_translucent measure (> 0.10 warns)
//   clear        fraction of pixels with α ≤ 12, Ming-Image's native-alpha measure
//   white        fraction of pixels exactly (255, 255, 255, 255): where an opaque request's clear canvas was filled
// Pixels are read straight (unpremultiplied) from the file's own bytes through ImageIO, 8 bits a channel.
guard CommandLine.arguments.count == 2,
      let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL, nil),
      let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
    FileHandle.standardError.write("usage: png-alpha-stats <png>\n".data(using: .utf8)!); exit(2)
}
let w = img.width, h = img.height
var buf = [UInt8](repeating: 0, count: w * h * 4)
let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
var soft = 0, clear = 0, white = 0, minAlpha = 255
for i in stride(from: 0, to: buf.count, by: 4) {
    let a = Int(buf[i + 3])
    minAlpha = min(minAlpha, a)
    if a <= 241 { soft += 1 }
    if a <= 12 { clear += 1 }
    if a == 255, buf[i] == 255, buf[i + 1] == 255, buf[i + 2] == 255 { white += 1 }
}
let n = Double(w * h)
let alphaInfo = img.alphaInfo
let hasAlphaChannel = !(alphaInfo == .none || alphaInfo == .noneSkipFirst || alphaInfo == .noneSkipLast)
print(String(format: "{\"width\":%d,\"height\":%d,\"alpha_channel\":%@,\"opaque\":%@,\"min_alpha\":%d,\"soft\":%.4f,\"clear\":%.4f,\"white\":%.4f}",
             w, h, hasAlphaChannel ? "true" : "false", minAlpha == 255 ? "true" : "false", minAlpha,
             Double(soft) / n, Double(clear) / n, Double(white) / n))
