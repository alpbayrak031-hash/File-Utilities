// Draws the app icon (1024×1024 PNG). Usage: swift make_icon.swift out.png
//
// A white toolbox on warm orange: a Dock is mostly blue and grey, so the colour and the
// chunky silhouette make the app easy to pick out at a glance.
import AppKit

let size: CGFloat = 1024
let u: CGFloat = 1            // coordinates below are already in 1024-point space
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext
ctx.setShouldAntialias(true)

let inset = size * 0.085
let plate = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
let top = NSColor(calibratedRed: 1.0, green: 0.72, blue: 0.18, alpha: 1)
let bottom = NSColor(calibratedRed: 0.96, green: 0.38, blue: 0.06, alpha: 1)

// Rounded plate with the drop shadow macOS icons carry
let plateShape = NSBezierPath(roundedRect: plate, xRadius: plate.width * 0.225, yRadius: plate.width * 0.225)
ctx.saveGState()
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
shadow.shadowBlurRadius = size * 0.03
shadow.shadowOffset = NSSize(width: 0, height: -size * 0.012)
shadow.set()
top.setFill()
plateShape.fill()
ctx.restoreGState()
plateShape.addClip()
NSGradient(colors: [top, bottom])!.draw(in: plate, angle: -90)
NSGradient(colors: [NSColor.white.withAlphaComponent(0.28), NSColor.white.withAlphaComponent(0)])!
    .draw(in: CGRect(x: plate.minX, y: plate.midY, width: plate.width, height: plate.height / 2), angle: -90)

// Handle
let handle = NSBezierPath()
handle.lineWidth = 46 * u
handle.lineCapStyle = .round
handle.lineJoinStyle = .round
handle.move(to: CGPoint(x: 390 * u, y: 700 * u))
handle.line(to: CGPoint(x: 390 * u, y: 760 * u))
handle.line(to: CGPoint(x: 634 * u, y: 760 * u))
handle.line(to: CGPoint(x: 634 * u, y: 700 * u))
NSColor.white.setStroke()
handle.stroke()

// Box
NSColor.white.setFill()
NSBezierPath(roundedRect: CGRect(x: 250 * u, y: 330 * u, width: 524 * u, height: 350 * u),
             xRadius: 48 * u, yRadius: 48 * u).fill()

// Lid seam, so the box reads as a box rather than a card
let seam = NSBezierPath()
seam.lineWidth = 14 * u
seam.lineCapStyle = .round
seam.move(to: CGPoint(x: 286 * u, y: 560 * u))
seam.line(to: CGPoint(x: 440 * u, y: 560 * u))
seam.move(to: CGPoint(x: 584 * u, y: 560 * u))
seam.line(to: CGPoint(x: 738 * u, y: 560 * u))
NSColor(calibratedRed: 0.99, green: 0.55, blue: 0.10, alpha: 0.55).setStroke()
seam.stroke()

// Latch
NSColor(calibratedRed: 0.96, green: 0.38, blue: 0.06, alpha: 1).setFill()
NSBezierPath(roundedRect: CGRect(x: 462 * u, y: 452 * u, width: 100 * u, height: 106 * u),
             xRadius: 22 * u, yRadius: 22 * u).fill()

image.unlockFocus()

let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
