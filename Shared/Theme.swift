import SkiCore
import SwiftUI

enum Palette {
    static let snow = Color(hex: 0xEEF2F5)
    static let ink = Color(hex: 0x10161D)
    static let muted = Color(hex: 0x51606E)
    static let line = Color(hex: 0x9AA7B3)
    static let soft = Color(hex: 0xD9E1E8)
    /// The orange of piste marker poles. Used for starting and for the last lift, nothing else.
    static let marker = Color(hex: 0xFF6A13)
    static let unmapped = Color(hex: 0x2E4A62)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

extension PisteDifficulty {
    /// European piste colors.
    var color: Color {
        switch self {
        case .novice: Color(hex: 0x0E7A3D)
        case .easy: Color(hex: 0x0B5FD0)
        case .intermediate: Color(hex: 0xC8202F)
        case .advanced, .expert: Palette.ink
        case .freeride: Color(hex: 0x8F5400)
        }
    }

    /// The darker shade under the slope line.
    var deep: Color {
        switch self {
        case .novice: Color(hex: 0x095C2D)
        case .easy: Color(hex: 0x084AA3)
        case .intermediate: Color(hex: 0xA01522)
        case .advanced, .expert: Color(hex: 0x2B3540)
        case .freeride: Color(hex: 0x6E4000)
        }
    }

    var label: String {
        switch self {
        case .novice: "Green"
        case .easy: "Blue"
        case .intermediate: "Red"
        case .advanced, .expert: "Black"
        case .freeride: "Freeride"
        }
    }
}

extension PisteTag? {
    var color: Color { self?.difficulty?.color ?? Palette.unmapped }
    var deep: Color { self?.difficulty?.deep ?? Color(hex: 0x233A4D) }
    var title: String { self?.title ?? "Off the map" }
}

extension Font {
    /// Tall, narrow figures that stay readable at arm's length.
    static func figure(_ size: CGFloat) -> Font {
        .system(size: size, weight: .heavy).width(.compressed)
    }
}

/// The round sign with the piste number.
struct PisteBadge: View {
    var tag: PisteTag?
    var size: CGFloat = 36
    /// White sign with colored number, for use on the piste color.
    var inverted = false

    var body: some View {
        ZStack {
            Circle().fill(inverted ? Color.white : tag.color)
            if let ref = tag?.ref {
                Text(ref)
                    .font(.figure(size * 0.7))
                    .minimumScaleFactor(0.4)
                    .lineLimit(1)
                    .padding(.horizontal, size * 0.1)
            } else {
                Image(systemName: "mountain.2.fill").font(.system(size: size * 0.38))
            }
        }
        .foregroundStyle(inverted ? tag.color : Color.white)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Fills everything below a line as steep as the slope under your skis.
struct SlopeWedge: Shape {
    var degrees: Double
    /// Where the line crosses the middle, from 0 at the top to 1 at the bottom.
    var level: CGFloat = 0.6

    var animatableData: Double {
        get { degrees }
        set { degrees = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let half = tan(min(60, max(0, degrees)) * .pi / 180) * rect.width / 2
        let middle = rect.minY + rect.height * level
        return Path { p in
            p.move(to: CGPoint(x: rect.minX, y: max(rect.minY, middle - half)))
            p.addLine(to: CGPoint(x: rect.maxX, y: min(rect.maxY, middle + half)))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            p.closeSubpath()
        }
    }
}

/// A gondola on its cable. Apple's cable car symbol is a street tram.
struct Gondola: Shape {
    func path(in rect: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x / 42 * rect.width, y: rect.minY + y / 42 * rect.height)
        }
        return Path { p in
            p.move(to: at(4, 14))
            p.addLine(to: at(38, 4))
            p.move(to: at(21, 9))
            p.addLine(to: at(21, 19))
            p.addRoundedRect(
                in: CGRect(origin: at(10, 19), size: CGSize(width: rect.width * 22 / 42, height: rect.height * 18 / 42)),
                cornerSize: CGSize(width: rect.width * 3 / 42, height: rect.height * 3 / 42)
            )
            p.move(to: at(10, 28))
            p.addLine(to: at(32, 28))
        }
    }
}

/// Gondola on a lift, location arrow while waiting.
struct PhaseIcon: View {
    var onLift: Bool
    var size: CGFloat

    var body: some View {
        Group {
            if onLift {
                Gondola().stroke(style: StrokeStyle(lineWidth: size * 0.085, lineCap: .round, lineJoin: .round))
            } else {
                Image(systemName: "location.fill").font(.system(size: size * 0.7))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The mountain line on the Start button.
struct Ridge: Shape {
    func path(in rect: CGRect) -> Path {
        let points: [(CGFloat, CGFloat)] = [(0, 1), (0.24, 0.2), (0.3, 0.39), (0.42, 0), (0.58, 0.63), (0.65, 0.46), (1, 1)]
        return Path { p in
            for (i, point) in points.enumerated() {
                let place = CGPoint(x: rect.minX + point.0 * rect.width, y: rect.minY + point.1 * rect.height)
                if i == 0 { p.move(to: place) } else { p.addLine(to: place) }
            }
        }
    }
}
