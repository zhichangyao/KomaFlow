// Generates a folder of numbered test pages for manual / performance testing.
//
//   swift tool/make_test_book.swift <out-dir> <count> [--wide-every N] [--webtoon]
//
// Pages are 1400x2000 JPEGs with a big page number (portrait), every N-th page
// is a 2800x2000 "spread" (landscape). With --webtoon, pages are 800x4000
// strips with markers every 500 px. Zip the folder with
//   (cd <out-dir> && zip -qr ../book.cbz .)
import AppKit

let args = CommandLine.arguments
guard args.count >= 3, let count = Int(args[2]) else {
  print("usage: swift tool/make_test_book.swift <out-dir> <count> [--wide-every N] [--webtoon]")
  exit(1)
}
let out = URL(fileURLWithPath: args[1], isDirectory: true)
var wideEvery = 0
if let i = args.firstIndex(of: "--wide-every"), i + 1 < args.count { wideEvery = Int(args[i + 1]) ?? 0 }
let webtoon = args.contains("--webtoon")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func render(width: Int, height: Int, hue: CGFloat, draw: (NSRect) -> Void) -> Data {
  let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  let rect = NSRect(x: 0, y: 0, width: width, height: height)
  NSColor(hue: hue, saturation: 0.25, brightness: 0.95, alpha: 1).setFill()
  rect.fill()
  draw(rect)
  NSGraphicsContext.restoreGraphicsState()
  return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8])!
}

func text(_ s: String, size: CGFloat, at p: NSPoint) {
  let attrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.boldSystemFont(ofSize: size), .foregroundColor: NSColor.black,
  ]
  (s as NSString).draw(at: p, withAttributes: attrs)
}

for n in 1...count {
  let hue = CGFloat(n % 12) / 12
  let data: Data
  if webtoon {
    data = render(width: 800, height: 4000, hue: hue) { r in
      for y in stride(from: 0, to: 4000, by: 500) {
        text("\(n) · \(y)px", size: 60, at: NSPoint(x: 40, y: r.height - CGFloat(y) - 100))
      }
    }
  } else if wideEvery > 0 && n % wideEvery == 0 {
    data = render(width: 2800, height: 2000, hue: hue) { _ in
      text("\(n) (spread)", size: 260, at: NSPoint(x: 300, y: 800))
    }
  } else {
    data = render(width: 1400, height: 2000, hue: hue) { _ in
      text("\(n)", size: 520, at: NSPoint(x: 220, y: 700))
    }
  }
  try data.write(to: out.appendingPathComponent("\(n).jpg"))
}
print("wrote \(count) pages to \(out.path)")
