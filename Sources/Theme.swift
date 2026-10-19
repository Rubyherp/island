import SwiftUI

/// A named accent palette plus optional decorative motifs.
/// `primary` stays a single solid tint so every existing call site keeps working;
/// `start`/`end` only diverge for the two motif themes (start == end elsewhere).
struct AccentTheme {
    let name: String
    let primary: Color
    let start: Color
    let end: Color
    let startPoint: UnitPoint
    let endPoint: UnitPoint

    enum Motif { case none, catEars, aurora }
    let motif: Motif

    // Optional aurora glow.
    let blur: CGFloat?
    let opacity: Double?
    let height: CGFloat?
    // Optional shimmer.
    let period: TimeInterval?
    let minOpacity: Double?

    init(name: String,
         primary: Color,
         start: Color,
         end: Color,
         startPoint: UnitPoint = .top,
         endPoint: UnitPoint = .bottom,
         motif: Motif = .none,
         blur: CGFloat? = nil,
         opacity: Double? = nil,
         height: CGFloat? = nil,
         period: TimeInterval? = nil,
         minOpacity: Double? = nil) {
        self.name = name
        self.primary = primary
        self.start = start
        self.end = end
        self.startPoint = startPoint
        self.endPoint = endPoint
        self.motif = motif
        self.blur = blur
        self.opacity = opacity
        self.height = height
        self.period = period
        self.minOpacity = minOpacity
    }

    var gradient: LinearGradient {
        LinearGradient(colors: [start, end], startPoint: startPoint, endPoint: endPoint)
    }

    var glow: (blur: CGFloat, opacity: Double, height: CGFloat)? {
        guard let blur, let opacity, let height else { return nil }
        return (blur, opacity, height)
    }

    static func named(_ accent: String) -> AccentTheme {
        switch accent {
        case "Lilac":
            let c = Color(red: 0.77, green: 0.68, blue: 1.00)
            return AccentTheme(name: accent, primary: c, start: c, end: c)
        case "Sky":
            let c = Color(red: 0.49, green: 0.77, blue: 1.00)
            return AccentTheme(name: accent, primary: c, start: c, end: c)
        case "Peach":
            let c = Color(red: 1.00, green: 0.72, blue: 0.53)
            return AccentTheme(name: accent, primary: c, start: c, end: c)
        case "Cozy Cat":
            let primary = Color(red: 0.9569, green: 0.6510, blue: 0.6510)
            let honey = Color(red: 0.949, green: 0.784, blue: 0.475)
            return AccentTheme(name: accent, primary: primary, start: honey, end: primary,
                               startPoint: .top, endPoint: .bottom, motif: .catEars)
        case "Midnight Aurora":
            let primary = Color(red: 0.2745, green: 0.8784, blue: 0.7843)
            let violet = Color(red: 0.655, green: 0.545, blue: 0.980)
            return AccentTheme(name: accent, primary: primary, start: primary, end: violet,
                               startPoint: .leading, endPoint: .trailing, motif: .aurora,
                               blur: 24, opacity: 0.30, height: 130,
                               period: 2.6, minOpacity: 0.55)
        default:
            let c = Color(red: 0.60, green: 0.96, blue: 0.78)
            return AccentTheme(name: accent, primary: c, start: c, end: c)
        }
    }
}

/// Rounded-tip triangle: 16pt base, nominal 11pt height, apex tilted 3pt outward
/// (toward the negative-x side). Mirror with `scaleEffect(x: -1)` for the right ear.
struct EarCap: Shape {
    func path(in rect: CGRect) -> Path {
        let r: CGFloat = 3
        let baseLeft = CGPoint(x: rect.minX, y: rect.maxY)
        let baseRight = CGPoint(x: rect.maxX, y: rect.maxY)
        let apex = CGPoint(x: rect.midX - 3, y: rect.minY)

        let leftEdge = CGPoint(x: baseLeft.x - apex.x, y: baseLeft.y - apex.y)
        let rightEdge = CGPoint(x: baseRight.x - apex.x, y: baseRight.y - apex.y)
        let leftLen = sqrt(leftEdge.x * leftEdge.x + leftEdge.y * leftEdge.y)
        let rightLen = sqrt(rightEdge.x * rightEdge.x + rightEdge.y * rightEdge.y)
        let leftStart = CGPoint(x: apex.x + leftEdge.x / leftLen * r, y: apex.y + leftEdge.y / leftLen * r)
        let rightStart = CGPoint(x: apex.x + rightEdge.x / rightLen * r, y: apex.y + rightEdge.y / rightLen * r)

        var path = Path()
        path.move(to: leftStart)
        path.addLine(to: baseLeft)
        path.addLine(to: baseRight)
        path.addLine(to: rightStart)
        path.addQuadCurve(to: leftStart, control: apex)
        path.closeSubpath()
        return path
    }
}

/// Hairline plus two short tilted whisker tips hanging below it, tinted by the theme's light end.
/// Zero layout impact: the parent overlays this on the header's bottom edge.
struct WhiskerDivider: View {
    let theme: AccentTheme
    var color: Color { theme.start.opacity(0.18) }
    var body: some View {
        ZStack(alignment: .bottom) {
            Capsule().fill(color).frame(height: 1).frame(maxWidth: .infinity)
            HStack {
                Capsule().fill(color).frame(width: 1, height: 8).rotationEffect(.degrees(10), anchor: .bottom)
                Spacer()
                Capsule().fill(color).frame(width: 1, height: 8).rotationEffect(.degrees(-10), anchor: .bottom)
            }
        }
    }
}

/// Soft ellipse glow across the top of the panel for the aurora motif.
struct AuroraGlow: View {
    let theme: AccentTheme
    var body: some View {
        Ellipse()
            .fill(theme.gradient)
            .frame(height: theme.glow?.height ?? 0)
            .opacity(theme.glow?.opacity ?? 0)
            .blur(radius: theme.glow?.blur ?? 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
