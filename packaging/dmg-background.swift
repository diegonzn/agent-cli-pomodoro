import AppKit

let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let width = 760
let height = 527
let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: width,
    pixelsHigh: height,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
NSGraphicsContext.current?.shouldAntialias = true

let canvas = NSRect(x: 0, y: 0, width: width, height: height)
NSColor(calibratedRed: 0.995, green: 0.993, blue: 0.988, alpha: 1).setFill()
canvas.fill()

let arrow = NSBezierPath()
arrow.move(to: NSPoint(x: 276, y: 265))
arrow.curve(
    to: NSPoint(x: 484, y: 265),
    controlPoint1: NSPoint(x: 330, y: 305),
    controlPoint2: NSPoint(x: 431, y: 305)
)
arrow.lineWidth = 8
arrow.lineCapStyle = .round

let shadow = NSShadow()
shadow.shadowColor = NSColor(calibratedRed: 0.8, green: 0.23, blue: 0.14, alpha: 0.2)
shadow.shadowBlurRadius = 9
shadow.shadowOffset = NSSize(width: 0, height: -3)
shadow.set()
NSColor(calibratedRed: 0.96, green: 0.31, blue: 0.2, alpha: 0.94).setStroke()
arrow.stroke()
NSShadow().set()

let arrowHead = NSBezierPath()
arrowHead.move(to: NSPoint(x: 483, y: 265))
arrowHead.line(to: NSPoint(x: 457, y: 279))
arrowHead.line(to: NSPoint(x: 460, y: 251))
arrowHead.close()
shadow.set()
NSColor(calibratedRed: 0.96, green: 0.31, blue: 0.2, alpha: 0.98).setFill()
arrowHead.fill()
NSShadow().set()

NSGraphicsContext.restoreGraphicsState()
guard let tiff = bitmap.representation(using: .tiff, properties: [:]) else {
    fatalError("Could not encode the disk image background")
}
try tiff.write(to: outputURL)
