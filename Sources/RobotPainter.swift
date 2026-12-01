import AppKit
import SwiftUI

struct RobotStyle {
    var body: NSColor
    var accent: NSColor
    var lidar: NSColor
    var brush: NSColor
    var googlyEyes = false
    var bow = false

    @MainActor
    static func current() -> RobotStyle {
        let s = AppSettings.shared
        return RobotStyle(
            body: NSColor(hex: s.bodyColor), accent: NSColor(hex: s.accentColor),
            lidar: NSColor(hex: s.lidarColor), brush: NSColor(hex: s.brushColor),
            googlyEyes: s.googlyEyes, bow: s.bow
        )
    }
}

struct RobotPose {
    var center: CGPoint
    var heading: Double
    var radius: Double
    var brushAngle: Double = 0
    var lidarAngle: Double = 0
    var glow: Double = 0.6
    var squash: Double = 0
    /// Pupil offsets in the robot's frame, -1...1 of how far a pupil can travel inside its eye.
    var pupils: [CGPoint] = [CGPoint(x: 0.35, y: 0), CGPoint(x: 0.35, y: 0)]
}

/// Googly eye physics: each pupil is a loose weight inside its eye, so it lags, rattles and settles as the robot drives.
final class EyeSim {
    static let eyeCenters = [CGPoint(x: 0.6, y: -0.36), CGPoint(x: 0.6, y: 0.36)]
    static let eyeRadius = 0.17
    static let travel = 0.4

    private var pupil: [CGPoint] = []
    private var velocity: [CGVector] = []
    private var eyes: [CGPoint] = []
    private var lastTime: Double?

    func update(center: CGPoint, heading: Double, radius r: Double, time: Double, jiggle: Double = 0) -> [CGPoint] {
        let maxOffset = r * Self.eyeRadius * Self.travel
        let cosH = cos(heading), sinH = sin(heading)
        let world = Self.eyeCenters.map {
            CGPoint(x: center.x + ($0.x * cosH - $0.y * sinH) * r, y: center.y + ($0.x * sinH + $0.y * cosH) * r)
        }
        let dt = lastTime.map { time - $0 } ?? 0
        lastTime = time
        let teleported = zip(world, eyes).contains { $0.distance(to: $1) > r * 2 }
        guard dt > 0, dt < 0.2, eyes.count == world.count, !teleported else {
            eyes = world
            pupil = world
            velocity = world.map { _ in .zero }
            return world.map { _ in CGPoint(x: 0.35, y: 0) }
        }
        let forward = CGVector(dx: cosH, dy: sinH)
        var out: [CGPoint] = []
        for i in world.indices {
            let e = world[i]
            let eyeV = CGVector(dx: (e.x - eyes[i].x) / dt, dy: (e.y - eyes[i].y) / dt)
            var v = velocity[i]
            var p = CGPoint(x: pupil[i].x + v.dx * dt, y: pupil[i].y + v.dy * dt)
            let rest = CGPoint(x: e.x + forward.dx * maxOffset * 0.35, y: e.y + forward.dy * maxOffset * 0.35)
            let k = 38.0, c = 2.4
            let shake = jiggle * maxOffset * 900 * sin(time * 47 + Double(i) * 2.1)
            v.dx += (-k * (p.x - rest.x) - c * (v.dx - eyeV.dx) - forward.dy * shake) * dt
            v.dy += (-k * (p.y - rest.y) - c * (v.dy - eyeV.dy) + forward.dx * shake) * dt
            let rel = CGVector(dx: p.x - e.x, dy: p.y - e.y)
            let len = (rel.dx * rel.dx + rel.dy * rel.dy).squareRoot()
            if len > maxOffset {
                let n = CGVector(dx: rel.dx / len, dy: rel.dy / len)
                p = CGPoint(x: e.x + n.dx * maxOffset, y: e.y + n.dy * maxOffset)
                let vn = (v.dx - eyeV.dx) * n.dx + (v.dy - eyeV.dy) * n.dy
                if vn > 0 {
                    v.dx -= n.dx * vn * 1.45
                    v.dy -= n.dy * vn * 1.45
                }
            }
            pupil[i] = p
            velocity[i] = v
            let wx = (p.x - e.x) / maxOffset, wy = (p.y - e.y) / maxOffset
            out.append(CGPoint(x: wx * cosH + wy * sinH, y: -wx * sinH + wy * cosH))
        }
        eyes = world
        return out
    }
}

/// The DeskVac mark: app icon tile with a simple vacuum glyph. Used for the app icon and the robot's lid badge.
enum AppMark {
    static let gradient = Gradient(colors: [Color(hex: "#2FD49A"), Color(hex: "#138A72"), Color(hex: "#0B3B3C")])
    static let ink = Color(hex: "#0F5C55")

    static func draw(_ ctx: GraphicsContext, in rect: CGRect, shadow: Bool = false) {
        let tile = Path(roundedRect: rect, cornerRadius: rect.width * 0.225, style: .continuous)
        ctx.drawLayer { l in
            if shadow { l.addFilter(.shadow(color: .black.opacity(0.3), radius: rect.width * 0.04, y: rect.width * 0.02)) }
            l.fill(tile, with: .linearGradient(gradient, startPoint: CGPoint(x: rect.midX, y: rect.minY),
                                               endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
        }
        var inner = ctx
        inner.clip(to: tile)
        drawGlyph(inner, center: CGPoint(x: rect.midX, y: rect.midY), size: rect.width * 0.62, color: .white)
    }

    /// A robot vacuum seen from above, as a solid glyph: shell, bumper seam, lidar turret, and the clean stripe behind it.
    static func drawGlyph(_ ctx: GraphicsContext, center c: CGPoint, size: Double, color: Color) {
        let r = size / 2
        let body = CGPoint(x: c.x + r * 0.08, y: c.y - r * 0.08)
        let br = r * 0.82
        var stripe = Path()
        stripe.move(to: CGPoint(x: c.x - r * 1.05, y: c.y + r * 1.05))
        stripe.addLine(to: body)
        ctx.stroke(stripe, with: .color(color.opacity(0.28)), style: StrokeStyle(lineWidth: br * 1.5, lineCap: .round))
        ctx.drawLayer { l in
            l.addFilter(.shadow(color: .black.opacity(0.25), radius: size * 0.03, y: size * 0.015))
            l.fill(Path(ellipseIn: CGRect(x: body.x - br, y: body.y - br, width: br * 2, height: br * 2)), with: .color(color))
        }
        var seam = Path()
        seam.addArc(center: body, radius: br * 0.78, startAngle: .degrees(-135 - 60), endAngle: .degrees(-135 + 60), clockwise: false)
        ctx.stroke(seam, with: .color(ink.opacity(0.55)), style: StrokeStyle(lineWidth: size * 0.035, lineCap: .round))
        let tr = br * 0.21
        let tc = CGPoint(x: body.x + br * 0.22, y: body.y - br * 0.22)
        ctx.fill(Path(ellipseIn: CGRect(x: tc.x - tr, y: tc.y - tr, width: tr * 2, height: tr * 2)), with: .color(ink))
    }
}

/// Draws a realistic top-down robot vacuum. +x of the local frame is the robot's front.
enum RobotPainter {
    static func draw(_ base: GraphicsContext, pose p: RobotPose, style s: RobotStyle) {
        var ctx = base
        let r = p.radius
        ctx.translateBy(x: p.center.x, y: p.center.y)

        // Floor shadow, fixed to screen space.
        ctx.drawLayer { l in
            l.addFilter(.blur(radius: r * 0.14))
            l.fill(Path(ellipseIn: CGRect(x: -r * 1.0, y: -r * 0.92 + r * 0.14, width: r * 2.0, height: r * 2.0)),
                   with: .color(.black.opacity(0.34)))
        }

        var rot = ctx
        rot.rotate(by: .radians(p.heading))
        let sq = 1 + p.squash * 0.04
        rot.scaleBy(x: sq, y: 1 / sq)

        drawSideBrush(rot, hub: CGPoint(x: r * 0.66, y: r * 0.6), r: r, angle: p.brushAngle, style: s)
        drawSideBrush(rot, hub: CGPoint(x: r * 0.66, y: -r * 0.6), r: r, angle: -p.brushAngle + 0.5, style: s)

        let lightBody = s.body.luminance > 0.5
        let shade = s.body.mix(.black, lightBody ? 0.16 : 0.38)
        let rim = s.body.mix(.black, lightBody ? 0.3 : 0.55)
        let highlight = s.body.mix(.white, lightBody ? 0.6 : 0.22)

        // Shell. Lighting stays fixed to the screen's top-left so it doesn't spin with the robot.
        let shell = Path(ellipseIn: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r))
        ctx.fill(shell, with: .color(Color(nsColor: rim)))
        let top = Path(ellipseIn: CGRect(x: -r * 0.965, y: -r * 0.965, width: r * 1.93, height: r * 1.93))
        ctx.fill(top, with: .radialGradient(
            Gradient(colors: [Color(nsColor: highlight), Color(nsColor: s.body), Color(nsColor: shade)]),
            center: CGPoint(x: -r * 0.38, y: -r * 0.42), startRadius: 0, endRadius: r * 1.75))

        // Front bumper: a separate band with a shadow gap behind it.
        var gap = Path()
        gap.addArc(center: .zero, radius: r * 0.8, startAngle: .degrees(-78), endAngle: .degrees(78), clockwise: false)
        rot.stroke(gap, with: .color(.black.opacity(lightBody ? 0.22 : 0.45)), lineWidth: max(1, r * 0.018))
        var bumper = Path()
        bumper.addArc(center: .zero, radius: r * 0.885, startAngle: .degrees(-78), endAngle: .degrees(78), clockwise: false)
        rot.stroke(bumper, with: .color(Color(nsColor: s.body.mix(.black, lightBody ? 0.07 : 0.2)).opacity(0.9)),
                   style: StrokeStyle(lineWidth: r * 0.15, lineCap: .butt))
        // Cliff/IR window on the bumper nose.
        var window = Path()
        window.addArc(center: .zero, radius: r * 0.9, startAngle: .degrees(-11), endAngle: .degrees(11), clockwise: false)
        rot.stroke(window, with: .color(Color(white: 0.1).opacity(0.7)), style: StrokeStyle(lineWidth: r * 0.035, lineCap: .round))

        // Dust bin lid seam at the back.
        var lid = Path()
        lid.addArc(center: CGPoint(x: -r * 0.12, y: 0), radius: r * 0.62, startAngle: .degrees(118), endAngle: .degrees(242), clockwise: false)
        rot.stroke(lid, with: .color(.black.opacity(lightBody ? 0.12 : 0.3)), lineWidth: max(0.8, r * 0.014))

        // Lidar turret near the front, with its own shadow and a spinning glint.
        let tc = CGPoint(x: r * 0.34, y: 0)
        let tr = r * 0.25
        rot.drawLayer { l in
            l.addFilter(.shadow(color: .black.opacity(0.35), radius: r * 0.05, y: r * 0.025))
            l.fill(Path(ellipseIn: CGRect(x: tc.x - tr, y: tc.y - tr, width: tr * 2, height: tr * 2)),
                   with: .color(Color(nsColor: s.body.mix(.black, lightBody ? 0.04 : 0.15))))
        }
        rot.fill(Path(ellipseIn: CGRect(x: tc.x - tr * 0.78, y: tc.y - tr * 0.78, width: tr * 1.56, height: tr * 1.56)),
                 with: .radialGradient(Gradient(colors: [Color(nsColor: highlight), Color(nsColor: s.body)]),
                                       center: CGPoint(x: tc.x - tr * 0.3, y: tc.y - tr * 0.3), startRadius: 0, endRadius: tr * 1.2))
        rot.stroke(Path(ellipseIn: CGRect(x: tc.x - tr * 0.78, y: tc.y - tr * 0.78, width: tr * 1.56, height: tr * 1.56)),
                   with: .color(.black.opacity(0.12)), lineWidth: max(0.6, r * 0.01))
        var glint = Path()
        glint.addArc(center: tc, radius: tr * 0.9, startAngle: .radians(p.lidarAngle - 0.35),
                     endAngle: .radians(p.lidarAngle + 0.35), clockwise: false)
        rot.stroke(glint, with: .color(Color(nsColor: s.lidar).opacity(0.85)),
                   style: StrokeStyle(lineWidth: max(1, r * 0.03), lineCap: .round))

        // Buttons between the turret and the lid: power with its status ring, home.
        for (i, y) in [-r * 0.13, r * 0.13].enumerated() {
            let bc = CGPoint(x: r * 0.02, y: y)
            let br = r * 0.055
            if i == 0 {
                rot.drawLayer { l in
                    l.addFilter(.shadow(color: Color(nsColor: s.accent).opacity(p.glow), radius: r * 0.06))
                    l.stroke(Path(ellipseIn: CGRect(x: bc.x - br * 1.35, y: bc.y - br * 1.35, width: br * 2.7, height: br * 2.7)),
                             with: .color(Color(nsColor: s.accent)), lineWidth: max(1, r * 0.02))
                }
            }
            rot.fill(Path(ellipseIn: CGRect(x: bc.x - br, y: bc.y - br, width: br * 2, height: br * 2)),
                     with: .color(Color(nsColor: shade)))
        }

        if s.bow { drawBow(rot, r: r) }
        if s.googlyEyes { drawEyes(rot, r: r, pupils: p.pupils) }
    }

    private static func drawEyes(_ ctx: GraphicsContext, r: Double, pupils: [CGPoint]) {
        let er = r * EyeSim.eyeRadius
        let pr = er * 0.56
        for (i, c) in EyeSim.eyeCenters.enumerated() {
            let ec = CGPoint(x: c.x * r, y: c.y * r)
            let eye = Path(ellipseIn: CGRect(x: ec.x - er, y: ec.y - er, width: er * 2, height: er * 2))
            ctx.drawLayer { l in
                l.addFilter(.shadow(color: .black.opacity(0.35), radius: r * 0.03, y: r * 0.012))
                l.fill(eye, with: .color(.white))
            }
            ctx.stroke(eye, with: .color(.black.opacity(0.18)), lineWidth: max(0.6, r * 0.012))
            let off = i < pupils.count ? pupils[i] : .zero
            let travel = er * EyeSim.travel
            let pc = CGPoint(x: ec.x + off.x * travel, y: ec.y + off.y * travel)
            ctx.fill(Path(ellipseIn: CGRect(x: pc.x - pr, y: pc.y - pr, width: pr * 2, height: pr * 2)),
                     with: .color(Color(white: 0.06)))
            ctx.fill(Path(ellipseIn: CGRect(x: ec.x - er * 0.55, y: ec.y - er * 0.62, width: er * 0.42, height: er * 0.3)),
                     with: .color(.white.opacity(0.55)))
        }
    }

    /// A ribbon bow on the dust bin lid, seen from above: two loops, a knot and two tails.
    private static func drawBow(_ ctx: GraphicsContext, r: Double) {
        let ribbon = Color(hex: "#FF4F7B")
        let dark = Color(hex: "#C22656")
        let k = CGPoint(x: -r * 0.66, y: 0)
        var layer = ctx
        layer.addFilter(.shadow(color: .black.opacity(0.3), radius: r * 0.03, y: r * 0.015))
        for side in [-1.0, 1.0] {
            var tail = Path()
            tail.move(to: k)
            tail.addLine(to: CGPoint(x: k.x - r * 0.24, y: k.y + side * r * 0.16))
            tail.addLine(to: CGPoint(x: k.x - r * 0.2, y: k.y + side * r * 0.05))
            tail.closeSubpath()
            layer.fill(tail, with: .color(dark))
            var loop = Path()
            loop.move(to: k)
            loop.addCurve(to: CGPoint(x: k.x, y: k.y + side * r * 0.3),
                          control1: CGPoint(x: k.x + r * 0.2, y: k.y + side * r * 0.08),
                          control2: CGPoint(x: k.x + r * 0.16, y: k.y + side * r * 0.32))
            loop.addCurve(to: k,
                          control1: CGPoint(x: k.x - r * 0.16, y: k.y + side * r * 0.32),
                          control2: CGPoint(x: k.x - r * 0.2, y: k.y + side * r * 0.08))
            layer.fill(loop, with: .color(ribbon))
            layer.stroke(loop, with: .color(dark), lineWidth: max(0.6, r * 0.014))
        }
        let kr = r * 0.065
        layer.fill(Path(roundedRect: CGRect(x: k.x - kr, y: k.y - kr * 1.15, width: kr * 2, height: kr * 2.3), cornerRadius: kr * 0.6),
                   with: .color(dark))
    }

    private static func drawSideBrush(_ base: GraphicsContext, hub: CGPoint, r: Double, angle: Double, style s: RobotStyle) {
        var b = base
        b.translateBy(x: hub.x, y: hub.y)
        b.rotate(by: .radians(angle))
        let color = Color(nsColor: s.brush)
        for k in 0..<3 {
            let a = Double(k) * 2 * .pi / 3
            var arm = Path()
            let tip = CGPoint(x: cos(a) * r * 0.5, y: sin(a) * r * 0.5)
            let ctrl = CGPoint(x: cos(a + 0.35) * r * 0.28, y: sin(a + 0.35) * r * 0.28)
            arm.move(to: .zero)
            arm.addQuadCurve(to: tip, control: ctrl)
            b.stroke(arm, with: .color(color.opacity(0.85)), style: StrokeStyle(lineWidth: max(0.8, r * 0.022), lineCap: .round))
            for f in [-0.12, 0.0, 0.12] {
                var bristle = Path()
                bristle.move(to: CGPoint(x: tip.x * 0.82, y: tip.y * 0.82))
                bristle.addLine(to: CGPoint(x: cos(a + f) * r * 0.56, y: sin(a + f) * r * 0.56))
                b.stroke(bristle, with: .color(color.opacity(0.6)), lineWidth: max(0.6, r * 0.012))
            }
        }
        b.fill(Path(ellipseIn: CGRect(x: -r * 0.075, y: -r * 0.075, width: r * 0.15, height: r * 0.15)), with: .color(color))
    }

    /// Charging dock: a low base the robot backs into.
    static func drawDock(_ base: GraphicsContext, at c: CGPoint, radius r: Double, style s: RobotStyle, alpha: Double, time: Double) {
        guard alpha > 0.01 else { return }
        var ctx = base
        ctx.opacity = alpha
        let rect = CGRect(x: c.x - r * 1.2, y: c.y + r * 0.62, width: r * 2.4, height: r * 0.72)
        ctx.drawLayer { l in
            l.addFilter(.shadow(color: .black.opacity(0.35), radius: r * 0.12, y: r * 0.06))
            l.fill(Path(roundedRect: rect, cornerRadius: r * 0.26, style: .continuous), with: .linearGradient(
                Gradient(colors: [Color(nsColor: s.body.mix(.white, 0.2)), Color(nsColor: s.body.mix(.black, 0.25))]),
                startPoint: CGPoint(x: rect.midX, y: rect.minY), endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
        }
        let pulse = 0.5 + 0.5 * sin(time * 3)
        let led = CGRect(x: rect.midX - r * 0.18, y: rect.maxY - r * 0.22, width: r * 0.36, height: r * 0.07)
        ctx.fill(Path(roundedRect: led, cornerRadius: r * 0.035), with: .color(Color(nsColor: s.accent).opacity(0.4 + 0.6 * pulse)))
    }
}
