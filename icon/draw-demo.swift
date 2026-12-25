// Draws demo.svg, the animation in the README: swift icon/draw-demo.swift > icon/demo.svg
import AppKit

let before = "i has a meeting tomorow with she", after = "I have a meeting tomorrow with her."
let changed = ["I have", "tomorrow", "her."]

// Seconds
let total = 9.0, typing = 0.6, perKey = 0.075, dot = 3.4, comma = 3.6, select = 4.4, replace = 4.55, end = 8.5

func n(_ v: Double) -> String { String(format: "%g", (v * 10).rounded() / 10) }
func at(_ t: Double) -> String { String(format: "%g%%", (t / total * 10000).rounded() / 100) }

var defs = "", css = "", ids: [String: String] = [:], count = 0

// Letters are outlines, so every device shows the same picture.
func layout(_ s: String, _ font: NSFont) -> (glyphs: [(id: String, x: Double)], width: Double) {
  let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font, .ligature: 0]))
  var out: [(String, Double)] = []
  for run in CTLineGetGlyphRuns(line) as! [CTRun] {
    for i in 0..<CTRunGetGlyphCount(run) {
      var g = CGGlyph(), p = CGPoint.zero
      CTRunGetGlyphs(run, CFRange(location: i, length: 1), &g)
      CTRunGetPositions(run, CFRange(location: i, length: 1), &p)
      let key = "\(font.fontName) \(font.pointSize) \(g)"
      if ids[key] == nil {
        ids[key] = "g\(ids.count)"
        var d = ""
        CTFontCreatePathForGlyph(font, g, nil)?.applyWithBlock { e in
          let q = e.pointee.points
          func xy(_ i: Int) -> String { "\(n(q[i].x)) \(n(-q[i].y))" }
          switch e.pointee.type {
          case .moveToPoint: d += "M" + xy(0)
          case .addLineToPoint: d += "L" + xy(0)
          case .addQuadCurveToPoint: d += "Q" + xy(0) + " " + xy(1)
          case .addCurveToPoint: d += "C" + xy(0) + " " + xy(1) + " " + xy(2)
          default: d += "Z"
          }
        }
        defs += "<path id=\"\(ids[key]!)\" d=\"\(d)\"/>"
      }
      out.append((ids[key]!, p.x))
    }
  }
  return (out, CTLineGetTypographicBounds(line, nil, nil, nil))
}

// A class whose style changes at the given times
func animate(_ frames: [(Double, String)], smooth: Bool = false) -> String {
  count += 1
  css += "@keyframes k\(count){" + frames.map { "\(at($0.0)){\($0.1)}" }.joined() + "}"
  css += ".k\(count){animation:k\(count) \(n(total))s \(smooth ? "linear" : "step-end") infinite}\n"
  return "k\(count)"
}
func shown(_ from: Double, _ to: Double) -> String {
  animate([(0, "opacity:0"), (from, "opacity:1"), (to, "opacity:0"), (total, "opacity:0")])
}
func text(_ s: String, _ font: NSFont, _ x: Double, _ y: Double, _ extra: String = "") -> String {
  "<g transform=\"translate(\(n(x)) \(n(y)))\" \(extra)>"
    + layout(s, font).glyphs.map { "<use href=\"#\($0.id)\" x=\"\(n($0.x))\"/>" }.joined() + "</g>\n"
}

let body = NSFont(name: "HelveticaNeue", size: 34)!, label = NSFont(name: "HelveticaNeue-Medium", size: 22)!
let marks = NSFont(name: "Georgia-Bold", size: 52)!
let left = 84.0, line = 166.0
var art = ""

// Window
art += """
<rect width="800" height="380" rx="24" fill="#1D1A2B"/>
<rect x="40" y="36" width="720" height="210" rx="14" fill="#fff"/>
<path d="M40 80V50a14 14 0 0 1 14-14H746a14 14 0 0 1 14 14V80Z" fill="#ECEBF0"/>
<circle cx="64" cy="58" r="7" fill="#FF5F57"/><circle cx="87" cy="58" r="7" fill="#FEBC2E"/><circle cx="110" cy="58" r="7" fill="#28C840"/>

"""

// The typed text, one letter at a time, and the cursor after it
let typed = layout(before + ".,", body), fixed = layout(after, body)
let times = (0..<before.count).map { typing + Double($0) * perKey } + [dot, comma]
art += "<rect class=\"\(shown(select, replace)) x\" x=\"\(n(left - 2))\" y=\"132\" width=\"\(n(typed.width + 4))\" height=\"46\" fill=\"#B5D5FF\"/>\n"
art += "<g class=\"x\" transform=\"translate(\(n(left)) \(n(line)))\" fill=\"#1D1A2B\">"
for (g, t) in zip(typed.glyphs, times) { art += "<use class=\"\(shown(t, replace))\" href=\"#\(g.id)\" x=\"\(n(g.x))\"/>" }
art += "</g>\n"

// The corrected text, with a marker on what changed
let glow = animate([(0, "opacity:0"), (replace, "opacity:0"), (replace + 0.25, "opacity:1"), (end, "opacity:1"), (end + 0.01, "opacity:0"), (total, "opacity:0")], smooth: true)
art += "<g class=\"\(glow)\" fill=\"#FFE08A\">"
for word in changed {
  let start = String(after[..<after.range(of: word)!.lowerBound])
  // A trailing space has no width of its own at the end of a line, so measure to the next letter.
  let x = fixed.glyphs[start.count].x, w = layout(word, body).width
  art += "<rect x=\"\(n(left + x - 4))\" y=\"132\" width=\"\(n(w + 8))\" height=\"46\" rx=\"6\"/>"
}
art += "</g>\n"
art += text(after, body, left, line, "class=\"\(shown(replace, end))\" fill=\"#1D1A2B\"")

var stops = [(0.0, "transform:translateX(0)")]
for (i, t) in times.enumerated() {
  stops.append((t, "transform:translateX(\(n(i + 1 < typed.glyphs.count ? typed.glyphs[i + 1].x : typed.width))px)"))
}
stops += [(replace, "transform:translateX(\(n(fixed.width))px)"), (end, "transform:translateX(0)"), (total, "transform:translateX(0)")]
art += "<g class=\"\(animate(stops)) c\"><rect x=\"\(n(left + 1))\" y=\"134\" width=\"2.5\" height=\"42\" fill=\"#F7A81B\"/></g>\n"

// The three steps
func step(_ s: String, _ x: Double, _ from: Double, _ to: Double) {
  let c = animate([(0, "opacity:\(from == 0 ? 1 : 0.4)"), (from, "opacity:1"), (to, "opacity:0.4"), (total, "opacity:0.4")])
  art += text(s, label, x, 322, "class=\"\(c) s\" fill=\"#fff\"")
}
step("1. Type your text", 44, 0, dot - 0.1)
step("2. Type", 304, dot - 0.1, replace)
step("3. Corrected in place", 536, replace, end)
for (mark, x, t) in [(".", 396.0, dot), (",", 446.0, comma)] {
  let press = animate([(0, "transform:none"), (t, "transform:translateY(4px)"), (t + 0.16, "transform:none"), (total, "transform:none")])
  let w = layout(mark, marks).width
  art += "<rect x=\"\(n(x))\" y=\"296\" width=\"42\" height=\"42\" rx=\"9\" fill=\"#B87400\"/>"
  art += "<g class=\"\(press)\"><rect x=\"\(n(x))\" y=\"292\" width=\"42\" height=\"42\" rx=\"9\" fill=\"#FFC53D\"/>"
  art += text(mark, marks, x + 21 - w / 2, 322, "fill=\"#1D1A2B\"") + "</g>\n"
}

print("""
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 800 380" role="img">
<title>Typing "\(before).," in an app. TextWatcher replaces it with "\(after)"</title>
<style>
\(css)@media (prefers-reduced-motion:reduce){*{animation:none!important}.x,.c{display:none}}
</style>
<defs>\(defs)</defs>
\(art)</svg>
""")
