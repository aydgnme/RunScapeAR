import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let n = 96
func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> CGColor {
    func c(_ v: UInt32, _ s: UInt32) -> Double { Double((v >> s) & 0xFF) / 255 }
    let t = max(0, min(1, t))
    return CGColor(red: c(a,16)+(c(b,16)-c(a,16))*t, green: c(a,8)+(c(b,8)-c(a,8))*t, blue: c(a,0)+(c(b,0)-c(a,0))*t, alpha: 1)
}
// Terrain on the unit square: a main peak, a shoulder, a saddle ridge.
func g(_ x: Double, _ y: Double, _ cx: Double, _ cy: Double, _ sx: Double, _ sy: Double) -> Double {
    exp(-(((x-cx)*(x-cx))/(2*sx*sx) + ((y-cy)*(y-cy))/(2*sy*sy)))
}
func h(_ x: Double, _ y: Double) -> Double {
    1.0*g(x,y,0.42,0.40,0.17,0.15) + 0.55*g(x,y,0.70,0.30,0.13,0.16) + 0.30*g(x,y,0.30,0.72,0.16,0.12)
        + 0.06*sin(x*13)*cos(y*11) * g(x,y,0.5,0.5,0.4,0.4)
}
// Isometric projection: (x, y) on the tile, z up.
let s = 520.0, hz = 330.0, cx = 512.0, cy = 612.0
func p(_ x: Double, _ y: Double, _ z: Double) -> CGPoint {
    CGPoint(x: cx + (x - y) * s * 0.866, y: cy + (x + y - 1) * s * 0.5 - z * hz)
}
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx.translateBy(x: 0, y: CGFloat(size)); ctx.scaleBy(x: 1, y: -1) // y down
// Background: deep forest, lighter at the top.
let bg = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [rgb(0x35594A), rgb(0x1B3026)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 0), end: CGPoint(x: 512, y: 1024), options: [])
// Soft shadow under the tile.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 26), blur: 60, color: rgb(0x0B1510, 0.7))
let base = 0.10
let tile = CGMutablePath()
tile.addLines(between: [p(0,0,-base), p(1,0,-base), p(1,1,-base), p(0,1,-base)])
ctx.addPath(tile); ctx.setFillColor(rgb(0x1B3026)); ctx.fillPath()
ctx.restoreGState()
var H = [[Double]](repeating: [Double](repeating: 0, count: n+1), count: n+1)
for i in 0...n { for j in 0...n { H[i][j] = h(Double(i)/Double(n), Double(j)/Double(n)) } }
let levels = stride(from: 0.08, through: 1.4, by: 0.075).map { $0 }
// Painter's order: back (small x+y) to front, contours drawn with their cell.
for k in 0...(2*n-2) {
    for i in 0..<n {
        let j = k - i
        guard j >= 0, j < n else { continue }
        let x0 = Double(i)/Double(n), y0 = Double(j)/Double(n), d = 1.0/Double(n)
        let z = [H[i][j], H[i+1][j], H[i+1][j+1], H[i][j+1]]
        let dzdx = (z[1] + z[2] - z[0] - z[3]) / 2 / d * hz / s
        let dzdy = (z[3] + z[2] - z[0] - z[1]) / 2 / d * hz / s
        let nrm = simd_norm(-dzdx, -dzdy, 1)
        let light = max(0, nrm.0 * -0.55 + nrm.1 * -0.35 + nrm.2 * 0.76)
        let q = CGMutablePath()
        q.addLines(between: [p(x0,y0,z[0]), p(x0+d,y0,z[1]), p(x0+d,y0+d,z[2]), p(x0,y0+d,z[3])]); q.closeSubpath()
        ctx.addPath(q); let col = mix(0xB9AC8D, 0xFFFCF2, (light - 0.30) / 0.66)
        ctx.setFillColor(col); ctx.setStrokeColor(col); ctx.setLineWidth(1); ctx.drawPath(using: .fillStroke)
        // Marching squares on this cell.
        let corners = [(x0,y0,z[0]), (x0+d,y0,z[1]), (x0+d,y0+d,z[2]), (x0,y0+d,z[3])]
        for (li, lv) in levels.enumerated() {
            var pts: [CGPoint] = []
            for e in 0..<4 {
                let a = corners[e], b = corners[(e+1)%4]
                if (a.2 - lv) * (b.2 - lv) < 0 {
                    let t = (lv - a.2) / (b.2 - a.2)
                    pts.append(p(a.0 + (b.0-a.0)*t, a.1 + (b.1-a.1)*t, lv))
                }
            }
            if pts.count >= 2 {
                ctx.setStrokeColor(rgb(0x7D6F55, li % 4 == 3 ? 0.75 : 0.42)); ctx.setLineWidth(li % 4 == 3 ? 2.6 : 1.6)
                ctx.move(to: pts[0]); ctx.addLine(to: pts[1]); ctx.strokePath()
                if pts.count == 4 { ctx.move(to: pts[2]); ctx.addLine(to: pts[3]); ctx.strokePath() }
            }
        }
    }
}
func simd_norm(_ a: Double, _ b: Double, _ c: Double) -> (Double, Double, Double) {
    let l = sqrt(a*a+b*b+c*c); return (a/l, b/l, c/l)
}
// Front walls (the tabletop model's sides).
func wall(_ edge: [(Double, Double)], _ colour: CGColor) {
    let path = CGMutablePath()
    path.move(to: p(edge[0].0, edge[0].1, -base))
    for (x, y) in edge { path.addLine(to: p(x, y, h(x, y))) }
    path.addLine(to: p(edge.last!.0, edge.last!.1, -base)); path.closeSubpath()
    ctx.addPath(path); ctx.setFillColor(colour); ctx.fillPath()
}
wall((0...n).map { (Double($0)/Double(n), 1.0) }, rgb(0xDCD3BD))
wall((0...n).map { (1.0, Double($0)/Double(n)) }, rgb(0xC6BBA1))
// The route: from the front corner up to the summit, coloured by steepness.
let controls: [(Double, Double)] = [(0.93, 0.90), (0.70, 0.90), (0.52, 0.80), (0.70, 0.68),
                                    (0.64, 0.56), (0.50, 0.55), (0.47, 0.46), (0.42, 0.40)]
func catmull(_ a: Double, _ b: Double, _ c: Double, _ d: Double, _ t: Double) -> Double {
    0.5 * (2*b + (-a + c)*t + (2*a - 5*b + 4*c - d)*t*t + (-a + 3*b - 3*c + d)*t*t*t)
}
var route: [(Double, Double)] = []
for i in 0..<(controls.count - 1) {
    let a = controls[max(i-1, 0)], b = controls[i], c = controls[i+1], d = controls[min(i+2, controls.count-1)]
    for k in 0..<40 {
        let t = Double(k) / 40
        route.append((catmull(a.0, b.0, c.0, d.0, t), catmull(a.1, b.1, c.1, d.1, t)))
    }
}
route.append(controls.last!)
var prev = route[0]
var pts3 = route.map { ($0.0, $0.1, h($0.0, $0.1) + 0.012) }
ctx.setLineCap(.round); ctx.setLineJoin(.round)
ctx.setStrokeColor(rgb(0x1B3026, 0.85)); ctx.setLineWidth(30)
ctx.move(to: p(pts3[0].0, pts3[0].1, pts3[0].2))
for q in pts3.dropFirst() { ctx.addLine(to: p(q.0, q.1, q.2)) }
ctx.strokePath()
for i in 1..<pts3.count {
    let a = pts3[i-1], b = pts3[i]
    let run = hypot(b.0 - a.0, b.1 - a.1) * 10_000
    let grade = (b.2 - a.2) * 900 / max(run, 0.1) * 100
    let colour: CGColor = grade < 5 ? rgb(0x4C9BD6) : grade < 10 ? rgb(0xF2B84B) : grade < 16 ? rgb(0xE8743B) : rgb(0xD9418F)
    ctx.setStrokeColor(colour); ctx.setLineWidth(19)
    ctx.move(to: p(a.0, a.1, a.2)); ctx.addLine(to: p(b.0, b.1, b.2)); ctx.strokePath()
}
_ = prev; prev = route[0]
// Start dot and summit marker.
let start = p(pts3[0].0, pts3[0].1, pts3[0].2)
ctx.setFillColor(rgb(0xFFFCF2)); ctx.fillEllipse(in: CGRect(x: start.x-21, y: start.y-21, width: 42, height: 42))
ctx.setFillColor(rgb(0x1B3026)); ctx.fillEllipse(in: CGRect(x: start.x-11, y: start.y-11, width: 22, height: 22))
let top = p(pts3.last!.0, pts3.last!.1, pts3.last!.2)
ctx.setStrokeColor(rgb(0x1B3026)); ctx.setLineWidth(9)
ctx.move(to: top); ctx.addLine(to: CGPoint(x: top.x, y: top.y - 112)); ctx.strokePath()
let flag = CGMutablePath()
flag.addLines(between: [CGPoint(x: top.x + 3, y: top.y - 112), CGPoint(x: top.x + 78, y: top.y - 88), CGPoint(x: top.x + 3, y: top.y - 62)])
flag.closeSubpath(); ctx.addPath(flag); ctx.setFillColor(rgb(0xD5603A)); ctx.fillPath()
ctx.setFillColor(rgb(0xFFFCF2)); ctx.fillEllipse(in: CGRect(x: top.x-17, y: top.y-17, width: 34, height: 34))
ctx.setFillColor(rgb(0x1B3026)); ctx.fillEllipse(in: CGRect(x: top.x-9, y: top.y-9, width: 18, height: 18))
let image = ctx.makeImage()!
let out = URL(fileURLWithPath: CommandLine.arguments[1])
let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, image, nil); CGImageDestinationFinalize(dest)
print("ok")
