import SwiftUI

/// Draws the measured spectrum only. Permission failures and silence remain still.
struct PlaybackVisualizer: View {
    let style: String
    let playing: Bool
    let visible: Bool
    let reduceMotion: Bool
    let color: Color
    @ObservedObject var spectrum: AudioSpectrum
    var body: some View {
        Group {
            if style == "Bars" {
                GeometryReader { geo in
                    let count = 11
                    let step = geo.size.width / CGFloat(count)
                    ZStack(alignment: .leading) {
                        ForEach(0..<count, id: \.self) { index in
                            let amplitude = playing && visible && !reduceMotion ? CGFloat(spectrum.levels[index]) : 0
                            let height = max(4, geo.size.height * amplitude)
                            let x = step * (CGFloat(index) + 0.5) - 1.7
                            RoundedRectangle(cornerRadius: 1.7)
                                .fill(color.opacity(playing ? 0.95 : 0.3))
                                .frame(width: 3.4, height: height)
                                .position(x: x + 1.7, y: geo.size.height / 2)
                        }
                    }
                    .animation(reduceMotion ? nil : .spring(response: 0.14, dampingFraction: 0.78), value: spectrum.levels)
                }
            } else {
                Canvas { context, size in
                    let count = 11
                    let step = size.width / CGFloat(count)
                    var wave = Path()
                    for index in 0..<count {
                        let amplitude = playing && visible && !reduceMotion ? CGFloat(spectrum.levels[index]) : 0
                        let height = max(4, size.height * amplitude)
                        let x = step * (CGFloat(index) + 0.5)
                        switch style {
                        case "Wave":
                            let y = size.height / 2 + (index.isMultiple(of: 2) ? -1 : 1) * (height - 4) * 0.48
                            if index == 0 { wave.move(to: CGPoint(x: x, y: y)) }
                            else { wave.addLine(to: CGPoint(x: x, y: y)) }
                        case "Dots":
                            for row in 0..<5 {
                                let lit = CGFloat(row) < height / size.height * 6
                                let dot = CGRect(x: x - 1.6, y: size.height - 8 - CGFloat(row) * 8, width: 3.2, height: 3.2)
                                context.fill(Path(ellipseIn: dot), with: .color(color.opacity(lit ? 0.95 : 0.12)))
                            }
                        default:
                            let bar = CGRect(x: x - 1.7, y: (size.height - height) / 2, width: 3.4, height: height)
                            context.fill(Path(roundedRect: bar, cornerRadius: 1.7), with: .color(color.opacity(playing ? 0.95 : 0.3)))
                        }
                    }
                    if style == "Wave" { context.stroke(wave, with: .color(color.opacity(playing ? 0.95 : 0.3)), style: StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round)) }
                }
            }
        }
        .accessibilityHidden(true).allowsHitTesting(false)
    }
}
