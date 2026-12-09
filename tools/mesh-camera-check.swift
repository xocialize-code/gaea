// Projects a GLB through a mesh.generate camera (MES Mesh §3.1, RFC 0015) and measures it (AB-A-0394).
//
//   swift tools/mesh-camera-check.swift iou <file.glb> <camera.json> <picture.png> [mask.png]
//       Draws the scene's triangles through the camera at the picture's size and compares the silhouette with the
//       picture's alpha (> 0.5): prints "iou=<n> inside=<share of the silhouette on the alpha> drawn=<pixels>
//       alpha=<pixels> in_front=<share of triangles>". mask.png, if given, is
//       the silhouette (white) over the alpha (red) for a person to look at.
//   swift tools/mesh-camera-check.swift compare <a.glb> <a-camera.json> <b.glb> <b-camera.json>
//       Projects each file's vertices through its own camera and compares them vertex for vertex (the two must hold the
//       same vertices, as Gaea's file and the worker's do: Gaea only adds a root node). Prints
//       "max_px=<n> mean_px=<n> vertices=<n>".
//   swift tools/mesh-camera-check.swift pad <in.png> <out.png> <width> <height> <x> <y> <scale> [RRGGBB]
//       Draws a picture scaled at (x, y) on a transparent canvas, its alpha made hard (opaque above 127, clear below): an
//       off-centre subject in a picture that isn't square, with a silhouette that doesn't depend on a threshold. With a
//       colour, the clear pixels are filled with it: the same picture opaque, for a model to cut out itself.
//
// A camera file is the effective.camera object, {fov_x_deg, to_mesh, crop}, or a job whose result.effective has one (a
// worker's own camera is read from result.effective.model_params["x-gaea.worker"].effective.camera with `@worker`
// after the path). Positions are taken in the scene's frame: every node transform from the default scene's roots down.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

func fail(_ message: String) -> Never { FileHandle.standardError.write(Data((message + "\n").utf8)); exit(2) }

struct Camera {
    var fov: Double, m: [Double], crop: [Double]
    init(path: String) {
        let worker = path.hasSuffix("@worker")
        let file = worker ? String(path.dropLast(7)) : path
        guard let data = FileManager.default.contents(atPath: file), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { fail("can't read \(file)") }
        var object: [String: Any]? = json["to_mesh"] != nil ? json : nil
        if object == nil, let effective = (json["result"] as? [String: Any])?["effective"] as? [String: Any] {
            object = worker
                ? ((((effective["model_params"] as? [String: Any])?["x-gaea.worker"] as? [String: Any])?["effective"] as? [String: Any])?["camera"] as? [String: Any])
                : effective["camera"] as? [String: Any]
        }
        guard let o = object, let fov = (o["fov_x_deg"] as? NSNumber)?.doubleValue,
              let m = (o["to_mesh"] as? [NSNumber])?.map(\.doubleValue), m.count == 16,
              let crop = (o["crop"] as? [NSNumber])?.map(\.doubleValue), crop.count == 4 else { fail("no camera in \(path)") }
        self.fov = fov; self.m = m; self.crop = crop
    }
    /// Mesh §3.1: q = inverse(to_mesh) · p; u = cx + fx·q.x/−q.z, v = cy − fy·q.y/−q.z. Nil behind the camera.
    func project(_ p: [Double]) -> (Double, Double)? {
        let d = [p[0] - m[3], p[1] - m[7], p[2] - m[11]]
        let q = (0..<3).map { j in m[j] * d[0] + m[4 + j] * d[1] + m[8 + j] * d[2] }
        guard q[2] < 0 else { return nil }
        let f = crop[2] / 2 / tan(fov * .pi / 360)
        return (crop[0] + crop[2] / 2 + f * q[0] / -q[2], crop[1] + crop[3] / 2 - f * q[1] / -q[2])
    }
}

/// The scene's triangles, positions in the scene's frame.
func triangles(_ path: String) -> (positions: [[Double]], indices: [Int]) {
    guard let d = FileManager.default.contents(atPath: path), d.count > 20 else { fail("can't read \(path)") }
    func u32(_ at: Int) -> Int { d[at..<at + 4].enumerated().reduce(0) { $0 | Int($1.element) << (8 * $1.offset) } }
    let jsonLength = u32(12)
    guard let g = try? JSONSerialization.jsonObject(with: d[20..<20 + jsonLength]) as? [String: Any] else { fail("no JSON in \(path)") }
    let binStart = 20 + jsonLength + 8
    let accessors = g["accessors"] as? [[String: Any]] ?? [], views = g["bufferViews"] as? [[String: Any]] ?? []
    let nodes = g["nodes"] as? [[String: Any]] ?? [], meshes = g["meshes"] as? [[String: Any]] ?? []
    func int(_ v: Any?) -> Int { (v as? NSNumber)?.intValue ?? 0 }
    func read(_ index: Int) -> [Double] {
        let a = accessors[index], v = views[int(a["bufferView"])]
        let count = int(a["count"]), type = a["type"] as? String ?? "SCALAR", component = int(a["componentType"])
        let width = ["SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4][type] ?? 1
        let size = [5126: 4, 5125: 4, 5123: 2, 5121: 1][component] ?? 4
        let stride = int(v["byteStride"]) > 0 ? int(v["byteStride"]) : width * size
        let base = binStart + int(v["byteOffset"]) + int(a["byteOffset"])
        var out: [Double] = []; out.reserveCapacity(count * width)
        for i in 0..<count { for k in 0..<width {
            let at = base + i * stride + k * size
            switch component {
            case 5126: out.append(Double(Float(bitPattern: UInt32(u32(at)))))
            case 5125: out.append(Double(u32(at)))
            case 5123: out.append(Double(Int(d[at]) | Int(d[at + 1]) << 8))
            default: out.append(Double(d[at]))
            }
        } }
        return out
    }
    func multiply(_ a: [Double], _ b: [Double]) -> [Double] { // column-major 4×4
        (0..<16).map { i in let r = i % 4, c = i / 4; return (0..<4).reduce(0) { $0 + a[$1 * 4 + r] * b[c * 4 + $1] } }
    }
    func local(_ n: [String: Any]) -> [Double] {
        if let m = (n["matrix"] as? [NSNumber])?.map(\.doubleValue), m.count == 16 { return m }
        let t = (n["translation"] as? [NSNumber])?.map(\.doubleValue) ?? [0, 0, 0]
        let q = (n["rotation"] as? [NSNumber])?.map(\.doubleValue) ?? [0, 0, 0, 1]
        let s = (n["scale"] as? [NSNumber])?.map(\.doubleValue) ?? [1, 1, 1]
        let (x, y, z, w) = (q[0], q[1], q[2], q[3])
        let r = [1 - 2 * (y * y + z * z), 2 * (x * y + z * w), 2 * (x * z - y * w), 0,
                 2 * (x * y - z * w), 1 - 2 * (x * x + z * z), 2 * (y * z + x * w), 0,
                 2 * (x * z + y * w), 2 * (y * z - x * w), 1 - 2 * (x * x + y * y), 0,
                 0, 0, 0, 1]
        var m = r
        for c in 0..<3 { for k in 0..<3 { m[c * 4 + k] *= s[c] } }
        m[12] = t[0]; m[13] = t[1]; m[14] = t[2]
        return m
    }
    var positions: [[Double]] = [], indices: [Int] = []
    func visit(_ n: Int, _ parent: [Double]) {
        let node = nodes[n], world = multiply(parent, local(node))
        if let mi = node["mesh"] as? NSNumber {
            for p in (meshes[mi.intValue]["primitives"] as? [[String: Any]] ?? []) {
                guard let attrs = p["attributes"] as? [String: Any], let pi = attrs["POSITION"] as? NSNumber else { continue }
                let raw = read(pi.intValue), base = positions.count
                for i in stride(from: 0, to: raw.count, by: 3) {
                    let v = [raw[i], raw[i + 1], raw[i + 2]]
                    positions.append((0..<3).map { r in world[r] * v[0] + world[4 + r] * v[1] + world[8 + r] * v[2] + world[12 + r] })
                }
                let idx = p["indices"] != nil ? read(int(p["indices"])).map { Int($0) } : Array(0..<(raw.count / 3))
                indices += idx.map { $0 + base }
            }
        }
        for c in (node["children"] as? [NSNumber] ?? []) { visit(c.intValue, world) }
    }
    let scenes = g["scenes"] as? [[String: Any]] ?? []
    let roots = (scenes.isEmpty ? nil : scenes[int(g["scene"])]["nodes"] as? [NSNumber])?.map(\.intValue) ?? Array(nodes.indices)
    for r in roots { visit(r, [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]) }
    return (positions, indices)
}

func alpha(_ path: String) -> (w: Int, h: Int, a: [UInt8]) {
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { fail("can't read \(path)") }
    let (w, h) = (img.width, img.height)
    var px = [UInt8](repeating: 0, count: w * h * 4)
    let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    return (w, h, (0..<(w * h)).map { px[$0 * 4 + 3] })
}

let args = CommandLine.arguments.dropFirst().map { $0 }
switch args.first {
case "iou" where args.count >= 4:
    let mesh = triangles(args[1]), camera = Camera(path: args[2]), picture = alpha(args[3])
    let (w, h) = (picture.w, picture.h)
    let uv = mesh.positions.map { camera.project($0) }
    var drawn = [Bool](repeating: false, count: w * h)
    var front = 0
    for t in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
        guard let a = uv[mesh.indices[t]], let b = uv[mesh.indices[t + 1]], let c = uv[mesh.indices[t + 2]] else { continue }
        front += 1
        let area = (b.0 - a.0) * (c.1 - a.1) - (b.1 - a.1) * (c.0 - a.0)
        if area == 0 { continue }
        let x0 = max(0, Int(floor(min(a.0, b.0, c.0)))), x1 = min(w - 1, Int(ceil(max(a.0, b.0, c.0))))
        let y0 = max(0, Int(floor(min(a.1, b.1, c.1)))), y1 = min(h - 1, Int(ceil(max(a.1, b.1, c.1))))
        if x0 > x1 || y0 > y1 { continue }
        for y in y0...y1 { for x in x0...x1 {
            let (px, py) = (Double(x) + 0.5, Double(y) + 0.5) // pixel centres
            let e0 = (b.0 - a.0) * (py - a.1) - (b.1 - a.1) * (px - a.0)
            let e1 = (c.0 - b.0) * (py - b.1) - (c.1 - b.1) * (px - b.0)
            let e2 = (a.0 - c.0) * (py - c.1) - (a.1 - c.1) * (px - c.0)
            if (e0 >= 0 && e1 >= 0 && e2 >= 0) || (e0 <= 0 && e1 <= 0 && e2 <= 0) { drawn[y * w + x] = true }
        } }
    }
    var inter = 0, union = 0, drew = 0, solid = 0
    for i in 0..<(w * h) {
        let s = picture.a[i] > 127
        if drawn[i] { drew += 1 }; if s { solid += 1 }
        if drawn[i] && s { inter += 1 }; if drawn[i] || s { union += 1 }
    }
    let triangleCount = mesh.indices.count / 3
    print(String(format: "iou=%.4f inside=%.4f drawn=%d alpha=%d in_front=%.4f", union > 0 ? Double(inter) / Double(union) : 0,
                 drew > 0 ? Double(inter) / Double(drew) : 0, drew, solid, triangleCount > 0 ? Double(front) / Double(triangleCount) : 0))
    if args.count >= 5 {
        var out = [UInt8](repeating: 0, count: w * h * 4)
        for i in 0..<(w * h) {
            out[i * 4] = picture.a[i] > 127 ? 255 : 0
            out[i * 4 + 1] = drawn[i] ? 255 : 0; out[i * 4 + 2] = drawn[i] ? 255 : 0; out[i * 4 + 3] = 255
        }
        let ctx = CGContext(data: &out, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: args[4]) as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        _ = CGImageDestinationFinalize(dest)
    }
case "compare" where args.count == 5:
    let a = triangles(args[1]), ca = Camera(path: args[2]), b = triangles(args[3]), cb = Camera(path: args[4])
    guard a.positions.count == b.positions.count, !a.positions.isEmpty else {
        fail("the files hold \(a.positions.count) and \(b.positions.count) vertices")
    }
    var worst = 0.0, sum = 0.0, n = 0
    for (p, q) in zip(a.positions, b.positions) {
        guard let u = ca.project(p), let v = cb.project(q) else { fail("a vertex is behind a camera in one file and not the other") }
        let e = hypot(u.0 - v.0, u.1 - v.1); worst = max(worst, e); sum += e; n += 1
    }
    print(String(format: "max_px=%.3g mean_px=%.3g vertices=%d", worst, sum / Double(n), n))
case "pad" where args.count == 8 || args.count == 9:
    // pad <in.png> <out.png> <width> <height> <x> <y> <scale>: the picture scaled and drawn at (x, y) from the top-left
    // corner of a transparent canvas, so a subject sits off-centre in a picture that isn't square.
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: args[1]) as CFURL, nil),
          let img = CGImageSourceCreateImageAtIndex(src, 0, nil), let w = Int(args[3]), let h = Int(args[4]),
          let x = Double(args[5]), let y = Double(args[6]), let k = Double(args[7]) else { fail("pad: bad arguments") }
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    let dw = Double(img.width) * k, dh = Double(img.height) * k
    ctx.draw(img, in: CGRect(x: x, y: Double(h) - y - dh, width: dw, height: dh))
    // A hard edge: a soft (feathered) alpha leaves the silhouette a question of threshold, and Pixal3D fills out to any
    // alpha at all. Opaque above 127, clear below, colours unpremultiplied.
    let px = ctx.data!.bindMemory(to: UInt8.self, capacity: w * h * 4)
    for i in 0..<(w * h) {
        let a = Int(px[i * 4 + 3])
        if a > 127 { for k in 0..<3 { px[i * 4 + k] = UInt8(min(255, Int(px[i * 4 + k]) * 255 / a)) }; px[i * 4 + 3] = 255 }
        else { for k in 0..<4 { px[i * 4 + k] = 0 } }
    }
    // A background colour (hex RRGGBB) flattens it: an opaque picture the model has to cut out itself.
    if args.count == 9, let rgb = Int(args[8], radix: 16) {
        let bg = [UInt8(rgb >> 16 & 255), UInt8(rgb >> 8 & 255), UInt8(rgb & 255)]
        for i in 0..<(w * h) where px[i * 4 + 3] == 0 { for k in 0..<3 { px[i * 4 + k] = bg[k] }; px[i * 4 + 3] = 255 }
    }
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: args[2]) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    guard CGImageDestinationFinalize(dest) else { fail("pad: can't write \(args[2])") }
default:
    fail("usage: mesh-camera-check.swift iou <glb> <camera> <picture> [mask.png] | compare <a.glb> <a-camera> <b.glb> <b-camera>")
}
