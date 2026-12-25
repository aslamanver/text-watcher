import AppKit
import SwiftUI
let N: CGFloat = 1024
func hex(_ v: Int, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(v >> 16 & 255)/255, green: CGFloat(v >> 8 & 255)/255, blue: CGFloat(v & 255)/255, alpha: a) }
func bitmap(_ w: Int, _ h: Int, _ f: (CGContext) -> Void) -> CGImage {
  let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  c.interpolationQuality = .high; f(c); return c.makeImage()!
}
func save(_ i: CGImage, _ n: String) { try! NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: n)) }
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = RoundedRectangle(cornerRadius: 186, style: .continuous).path(in: tile).cgPath
func icon(_ top: Int, _ bottom: Int, _ art: (CGContext) -> Void) -> CGImage {
  bitmap(1024, 1024) { c in
    c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: hex(0, 0.3)); c.addPath(shape); c.setFillColor(hex(bottom)); c.fillPath(); c.restoreGState()
    c.saveGState(); c.addPath(shape); c.clip()
    c.drawLinearGradient(CGGradient(colorsSpace: nil, colors: [hex(top), hex(bottom)] as CFArray, locations: [0, 1])!, start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 100), options: [])
    art(c); c.restoreGState()
  }
}
// Outline of a text, scaled to a height and centred on a point.
func glyphs(_ s: String, _ font: NSFont, height: CGFloat, center: CGPoint, kern: CGFloat = 0) -> CGPath {
  let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font, .kern: kern])); let p = CGMutablePath()
  for run in CTLineGetGlyphRuns(line) as! [CTRun] { let f = (CTRunGetAttributes(run) as! [NSAttributedString.Key: Any])[.font] as! CTFont
    for i in 0..<CTRunGetGlyphCount(run) { var g = CGGlyph(), o = CGPoint.zero; CTRunGetGlyphs(run, CFRange(location: i, length: 1), &g); CTRunGetPositions(run, CFRange(location: i, length: 1), &o)
      if let q = CTFontCreatePathForGlyph(f, g, nil) { p.addPath(q, transform: CGAffineTransform(translationX: o.x, y: o.y)) } } }
  let b = p.boundingBoxOfPath, k = height / b.height
  var t = CGAffineTransform(translationX: center.x, y: center.y).scaledBy(x: k, y: k).translatedBy(x: -b.midX, y: -b.midY)
  return p.copy(using: &t)!
}
func font(_ d: NSFontDescriptor.SystemDesign, _ w: NSFont.Weight) -> NSFont { let f = NSFont.systemFont(ofSize: 400, weight: w); return NSFont(descriptor: f.fontDescriptor.withDesign(d)!, size: 400)! }
// 1: the marks that you type
let one = icon(0xFFD34D, 0xF7A81B) { c in
  c.addPath(glyphs(".,", NSFont(name: "Georgia-Bold", size: 400)!, height: 400, center: CGPoint(x: 512, y: 480), kern: -6)); c.setFillColor(hex(0x1D1A2B)); c.fillPath()
}
// 2: text cursor and a tick
let two = icon(0x2E7BF6, 0x1246B8) { c in
  c.setStrokeColor(hex(0xFFFFFF)); c.setLineWidth(58); c.setLineCap(.round); c.setLineJoin(.round)
  let x: CGFloat = 346, t: CGFloat = 752, b: CGFloat = 272
  c.move(to: CGPoint(x: x, y: b + 50)); c.addLine(to: CGPoint(x: x, y: t - 50))
  for (y, d) in [(t, CGFloat(-1)), (b, CGFloat(1))] { for s in [CGFloat(-1), 1] { c.move(to: CGPoint(x: x, y: y + d * 62)); c.addQuadCurve(to: CGPoint(x: x + s * 100, y: y), control: CGPoint(x: x, y: y)) } }
  c.strokePath()
  let r = CGRect(x: 522, y: 243, width: 290, height: 290)
  c.setFillColor(hex(0x35D07F)); c.fillEllipse(in: r)
  c.setStrokeColor(hex(0xFFFFFF)); c.setLineWidth(44)
  c.move(to: CGPoint(x: 599, y: 386)); c.addLine(to: CGPoint(x: 648, y: 334)); c.addLine(to: CGPoint(x: 738, y: 442)); c.strokePath()
}
// 3: a mistake line that becomes straight
let three = icon(0xFFFFFF, 0xE9EBF0) { c in
  c.addPath(glyphs("A", NSFont(name: "Georgia-Bold", size: 400)!, height: 400, center: CGPoint(x: 512, y: 590))); c.setFillColor(hex(0x1B2233)); c.fillPath()
  c.setLineWidth(40); c.setLineCap(.round); c.setLineJoin(.round)
  let y: CGFloat = 282, w: CGFloat = 78
  c.setStrokeColor(hex(0x1FB866)); c.move(to: CGPoint(x: 252 + w * 3 + 74, y: y)); c.addLine(to: CGPoint(x: 780, y: y)); c.strokePath()
  c.setStrokeColor(hex(0xF0453A)); let p = CGMutablePath(); p.move(to: CGPoint(x: 244, y: y))
  for i in 0..<3 { let a = 244 + CGFloat(i) * w; p.addCurve(to: CGPoint(x: a + w, y: y), control1: CGPoint(x: a + w * 0.36, y: y + 100), control2: CGPoint(x: a + w * 0.64, y: y - 100)) }
  c.addPath(p); c.strokePath()
}
let all = [one, two, three]
for (i, m) in all.enumerated() { save(m, "icon-\(i + 1).png") }
// Comparison: large, then the sizes that macOS uses, on light and dark
let sheet = bitmap(1500, 1000) { c in
  c.setFillColor(hex(0xF4F5F7)); c.fill(CGRect(x: 0, y: 0, width: 1500, height: 1000)); c.setFillColor(hex(0x1E1F24)); c.fill(CGRect(x: 0, y: 0, width: 1500, height: 190))
  for (i, m) in all.enumerated() { let x = CGFloat(i) * 500
    c.draw(m, in: CGRect(x: x + 30, y: 420, width: 440, height: 440))
    c.addPath(glyphs("\(i + 1)", font(.default, .semibold), height: 46, center: CGPoint(x: x + 250, y: 920))); c.setFillColor(hex(0x1B2233)); c.fillPath()
    for y in [CGFloat(290), 95] { var px = x + 90; for s in [CGFloat(128), 64, 32, 16] { let small = bitmap(Int(s), Int(s)) { $0.draw(m, in: CGRect(x: 0, y: 0, width: s, height: s)) }; c.draw(small, in: CGRect(x: px, y: y - s / 2, width: s, height: s)); px += s + 30 } }
  }
}
save(sheet, "options.png")
