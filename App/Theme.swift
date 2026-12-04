import SwiftUI
import AppKit
import CoreText

/// Design tokens from spec §14. Everything visual goes through here.
enum Theme {
    static let bg = Color(hex: 0x071012)
    static let panel = Color(hex: 0x0B1517)
    static let field = Color(hex: 0x0E1B1E)
    static let line = Color(hex: 0x17272A)
    static let lineStrong = Color(hex: 0x22383C)
    static let accent = Color(hex: 0x2EE6B6)
    static let gold = Color(hex: 0xF4C542)
    static let violet = Color(hex: 0xA08BFF)
    static let danger = Color(hex: 0xFF6B78)
    static let warning = Color(hex: 0xFFA24C)
    static let text = Color(hex: 0xE6EEEC)
    static let text2 = Color(hex: 0x8A9A9A)
    static let axis = Color(hex: 0x7A8A8B)
    static let onAccent = Color(hex: 0x04130E)

    static let cardRadius: CGFloat = 10
    static let controlRadius: CGFloat = 7
    static let gap: CGFloat = 10
    /// Where text starts inside a field, a tab strip or a text box. A caps label above a control starts here too,
    /// so the label and the text under it begin on one line.
    static let fieldInset: CGFloat = 10

    // MARK: Fonts

    static func registerBundledFonts() {
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("Fonts"),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for url in files where ["ttf", "otf"].contains(url.pathExtension.lowercased()) {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    private static let hasOswald = NSFontManager.shared.availableFontFamilies.contains("Oswald")
    private static let hasMontserrat = NSFontManager.shared.availableFontFamilies.contains("Montserrat")

    /// Oswald: display, caps headings, numbers. Falls back to condensed system font.
    static func display(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        if hasOswald { return .custom("Oswald", size: size).weight(weight) }
        return .system(size: size, weight: weight).width(.condensed)
    }

    /// Montserrat: UI text and caps labels.
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        if hasMontserrat { return .custom("Montserrat", size: size).weight(weight) }
        return .system(size: size, weight: weight)
    }

    static func mono(_ size: CGFloat) -> Font { .system(size: size, design: .monospaced) }
}

extension Lang {
    /// Dates and times in the interface language, with the system's region (its date order and 12/24 h clock).
    static var locale: Locale {
        let region = Locale.current.region?.identifier
        let base = current == "zh" ? "zh-Hans" : current
        return Locale(identifier: region.map { "\(base)_\($0)" } ?? base)
    }

    /// "5 мин. назад", "5 min ago", "5分钟前".
    static func relative(_ date: Date, to now: Date = Date()) -> String {
        let f = RelativeDateTimeFormatter()
        f.locale = locale
        f.unitsStyle = .short
        return f.localizedString(for: date, relativeTo: now)
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
}

// MARK: - Building blocks
// Titles and labels passed to these components are Russian and translated here with `L` (see L10n.swift).

struct Card<Content: View>: View {
    var title: String?
    var trailing: AnyView?
    var padding: CGFloat = 14
    var highlighted = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                HStack {
                    Text(L(title).uppercased()).font(Theme.ui(11, .semibold)).tracking(1.1).foregroundStyle(Theme.text)
                    Spacer()
                    if let trailing { trailing }
                }
            }
            content
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cardRadius)
                .strokeBorder(highlighted ? Theme.accent.opacity(0.7) : Theme.line, lineWidth: 1)
        )
        .shadow(color: highlighted ? Theme.accent.opacity(0.18) : .clear, radius: 14)
    }
}

struct CapsLabel: View {
    var text: String
    var color: Color = Theme.text2
    var size: CGFloat = 10
    var body: some View {
        Text(L(text).uppercased()).font(Theme.ui(size, .semibold)).tracking(1).foregroundStyle(color)
    }
}

enum Tone {
    case ok, checking, blocked, neutral, unsupported

    var color: Color {
        switch self {
        case .ok: return Theme.accent
        case .checking: return Theme.gold
        case .blocked: return Theme.danger
        case .neutral: return Theme.text2
        case .unsupported: return Theme.axis
        }
    }
}

struct StatusDot: View {
    var tone: Tone
    var glow = true
    var body: some View {
        Circle().fill(tone.color).frame(width: 7, height: 7)
            .shadow(color: glow && tone != .neutral && tone != .unsupported ? tone.color.opacity(0.8) : .clear, radius: 4)
    }
}

struct StatusTag: View {
    var tone: Tone
    var text: String
    var body: some View {
        HStack(spacing: 6) {
            StatusDot(tone: tone)
            Text(L(text).uppercased()).font(Theme.ui(10, .semibold)).tracking(0.8).foregroundStyle(tone.color)
        }
    }
}

/// A short value label. Plain coloured text, no box: the owner found boxed pills bulky.
struct Pill: View {
    var text: String
    var color: Color = Theme.accent
    var body: some View {
        Text(text)
            .font(Theme.ui(12, .medium))
            .lineLimit(1).truncationMode(.tail)
            .foregroundStyle(color)
    }
}

struct CodeChip: View {
    var code: String
    var tone: Tone = .ok
    var size: CGFloat = 30

    /// "nl" → 🇳🇱, "nl2" → 🇳🇱 with a small 2. Nil when the code is not a country.
    static func flag(_ code: String) -> (String, String)? {
        let c = code.lowercased()
        let letters = String(c.prefix(2)), rest = String(c.dropFirst(2))
        guard letters.count == 2, letters.allSatisfy({ ("a"..."z").contains($0) }), rest.allSatisfy(\.isNumber) else { return nil }
        let upper = letters.uppercased()
        guard upper == "EU" || Locale.Region.isoRegions.contains(where: { $0.identifier == upper }) else { return nil }
        let flag = String(String.UnicodeScalarView(upper.unicodeScalars.compactMap { UnicodeScalar(0x1F1E6 + $0.value - 65) }))
        return (flag, rest)
    }

    var body: some View {
        Group {
            if let (flag, num) = Self.flag(code) {
                Text(flag).font(.system(size: size * 0.52))
                    .overlay(alignment: .bottomTrailing) {
                        if !num.isEmpty {
                            Text(num).font(Theme.ui(size * 0.24, .bold)).foregroundStyle(Theme.text)
                                .padding(.horizontal, 3).background(Capsule().fill(Theme.panel))
                                .offset(x: size * 0.12, y: size * 0.08)
                        }
                    }
            } else {
                Text(code.uppercased())
                    .font(Theme.display(size * 0.36, .medium))
                    .foregroundStyle(tone.color)
            }
        }
        .frame(width: size, height: size)
        .background(Circle().fill(tone.color.opacity(0.08)))
        .overlay(Circle().strokeBorder(tone.color.opacity(0.5), lineWidth: 1))
    }
}

extension String {
    /// Name without flag emoji (the chip already shows the flag).
    var withoutFlags: String {
        let kept = unicodeScalars.filter { !(0x1F1E6...0x1F1FF).contains($0.value) }
        let s = String(String.UnicodeScalarView(kept)).trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? self : s
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Rendered(configuration: configuration) }

    /// A switched-off button is dimmed, so it never looks clickable.
    private struct Rendered: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var enabled
        var body: some View {
        configuration.label
            .font(Theme.ui(11, .bold)).tracking(1)
            .textCase(.uppercase)
            .foregroundStyle(Theme.onAccent)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 14).frame(height: 30)
            .background(Theme.accent.opacity(configuration.isPressed ? 0.8 : 1), in: RoundedRectangle(cornerRadius: Theme.controlRadius))
            .shadow(color: Theme.accent.opacity(enabled ? 0.35 : 0), radius: 8)
            .opacity(enabled ? 1 : 0.4)
        }
    }
}

struct OutlineButtonStyle: ButtonStyle {
    var color: Color = Theme.text
    func makeBody(configuration: Configuration) -> some View { Rendered(configuration: configuration, color: color) }

    private struct Rendered: View {
        let configuration: Configuration
        let color: Color
        @Environment(\.isEnabled) private var enabled
        var body: some View {
        configuration.label
            .font(Theme.ui(11, .semibold)).tracking(1)
            .textCase(.uppercase)
            .foregroundStyle(color)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 14).frame(height: 30)
            .background(configuration.isPressed ? Theme.field : Color.clear, in: RoundedRectangle(cornerRadius: Theme.controlRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.lineStrong, lineWidth: 1))
            .opacity(enabled ? 1 : 0.4)
        }
    }
}

struct Tabs: View {
    var items: [String]
    @Binding var selection: Int
    var body: some View {
        HStack(spacing: 2) {
            ForEach(items.indices, id: \.self) { i in
                Button { selection = i } label: {
                    Text(L(items[i]).uppercased()).font(Theme.ui(10, .semibold)).tracking(0.8)
                        .foregroundStyle(selection == i ? Theme.onAccent : Theme.text2)
                        // 2 pt strip padding + 8 = Theme.fieldInset: the first title starts under a caps label.
                        .padding(.horizontal, Theme.fieldInset - 2).frame(height: 22)
                        .background(selection == i ? Theme.accent : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.line, lineWidth: 1))
    }
}

struct Sparkline: View {
    var values: [Double]
    var color: Color = Theme.accent
    var fill = true

    var body: some View {
        GeometryReader { geo in
            let pts = points(in: geo.size)
            ZStack {
                if fill, pts.count > 1 {
                    Path { p in
                        p.move(to: CGPoint(x: pts[0].x, y: geo.size.height))
                        pts.forEach { p.addLine(to: $0) }
                        p.addLine(to: CGPoint(x: pts.last!.x, y: geo.size.height))
                        p.closeSubpath()
                    }
                    .fill(LinearGradient(colors: [color.opacity(0.25), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                }
                Path { p in
                    guard let first = pts.first else { return }
                    p.move(to: first)
                    pts.dropFirst().forEach { p.addLine(to: $0) }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
            }
        }
    }

    private func points(in size: CGSize) -> [CGPoint] {
        let v = values.isEmpty ? [0, 0] : (values.count == 1 ? [values[0], values[0]] : values)
        let maxV = max(v.max() ?? 1, 0.0001), minV = min(v.min() ?? 0, 0)
        let span = max(maxV - minV, 0.0001)
        return v.enumerated().map { i, value in
            CGPoint(x: size.width * CGFloat(i) / CGFloat(v.count - 1),
                    y: size.height - 2 - (size.height - 4) * CGFloat((value - minV) / span))
        }
    }
}

/// Glowing ring: `value / total` with the number in the middle.
struct ProgressRing: View {
    var value: Int
    var total: Int
    var caption: String
    var size: CGFloat = 150
    var tone: Tone = .ok
    var showTotal = true

    var body: some View {
        let fraction = total == 0 ? 0 : Double(value) / Double(total)
        ZStack {
            Circle().stroke(Theme.line, lineWidth: 8)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(tone.color, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: tone.color.opacity(0.6), radius: 8)
            VStack(spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(value)").font(Theme.display(size * 0.26, .medium)).foregroundStyle(Theme.text)
                    if showTotal { Text("/ \(total)").font(Theme.display(size * 0.13)).foregroundStyle(Theme.text2) }
                }
                CapsLabel(text: caption, size: 9)
            }
        }
        .frame(width: size, height: size)
    }
}

struct KeyValueRow: View {
    var key: String
    var value: String
    var mono = false
    /// Off for the last row: dividers go between rows, not under the last one.
    var divider = true
    var body: some View {
        HStack {
            Text(L(key)).font(Theme.ui(11)).foregroundStyle(Theme.text2)
            Spacer()
            Text(value).font(mono ? Theme.mono(11) : Theme.ui(11, .medium)).foregroundStyle(Theme.text).lineLimit(1).truncationMode(.middle)
        }
        .padding(.vertical, 5)
        // lineStrong: Theme.line is lost on the card fill.
        .overlay(alignment: .bottom) { if divider { Rectangle().fill(Theme.lineStrong).frame(height: 1) } }
    }
}

struct ThemedField: View {
    var label: String
    @Binding var text: String
    var placeholder = ""
    var secure = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            CapsLabel(text: label, size: 9)
            Group {
                if secure { SecureField(L(placeholder), text: $text) } else { TextField(L(placeholder), text: $text) }
            }
            .textFieldStyle(.plain)
            .font(Theme.ui(12))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, Theme.fieldInset).frame(height: 30)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: Theme.controlRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.line, lineWidth: 1))
        }
    }
}

struct Divider1: View {
    var body: some View { Rectangle().fill(Theme.line).frame(height: 1) }
}

extension UInt64 {
    var byteString: String {
        let f = ByteCountFormatter()
        f.countStyle = .binary
        f.allowedUnits = [.useKB, .useMB, .useGB]
        return f.string(fromByteCount: Int64(clamping: self))
    }
}
