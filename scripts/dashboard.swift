import CoreGraphics
import Foundation

let args = CommandLine.arguments
let bounds = args.dropFirst(2).compactMap(Double.init)
guard bounds.count == 4, bounds[2] > bounds[3], bounds[2] >= 320 else { exit(1) }
let scale = min(bounds[2] / 800, bounds[3] / 480)

func mouse(_ kind: CGEventType, _ x: Double, _ y: Double) {
    let point = CGPoint(x: bounds[0] + x * scale, y: bounds[1] + bounds[3] - (480 - y) * scale)
    guard point.x >= bounds[0], point.x < bounds[0] + bounds[2],
          point.y >= bounds[1], point.y < bounds[1] + bounds[3] else { exit(2) }
    CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: point, mouseButton: .left)?
        .post(tap: .cghidEventTap)
    Thread.sleep(forTimeInterval: 0.02)
}

if args[1] == "tap" || args[1] == "control" {
    let (x, y) = args[1] == "tap" ? (53.0, 427.0) : (642.0, 92.0)
    mouse(.mouseMoved, x, y)
    mouse(.leftMouseDown, x, y)
    Thread.sleep(forTimeInterval: 0.1)
    mouse(.leftMouseUp, x, y)
} else {
    mouse(.mouseMoved, 175, 340)
    mouse(.leftMouseDown, 175, 340)
    for x in stride(from: 195.0, through: 695, by: 25) { mouse(.leftMouseDragged, x, 340) }
    mouse(.leftMouseUp, 700, 340)
}
