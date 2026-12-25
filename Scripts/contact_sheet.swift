// Joins PNG files into one image: swift contact_sheet.swift out.png columns width in1.png in2.png ...
import AppKit
let a = CommandLine.arguments
let cols = Int(a[2])!, w = CGFloat(Int(a[3])!)
let imgs = a[4...].compactMap { NSImage(contentsOfFile: $0)?.representations.first as? NSBitmapImageRep }
let h = w * CGFloat(imgs[0].pixelsHigh) / CGFloat(imgs[0].pixelsWide)
let rows = (imgs.count + cols - 1) / cols
let c = CGContext(data: nil, width: Int(w) * cols, height: Int(h) * rows, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
c.interpolationQuality = .high
for (i, m) in imgs.enumerated() { c.draw(m.cgImage!, in: CGRect(x: CGFloat(i % cols) * w, y: CGFloat(rows - 1 - i / cols) * h, width: w, height: h)) }
try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[1]))
