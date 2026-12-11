import SwiftUI

/// The Cartridge palette: the twelve tokens from the design spec, plus the few colours the mockup uses
/// for the (always dark) sidebar and the amber "reconnecting" dot.
enum Token {
  case window, titleBar, panel, sidebar, sidebarSelection, separator, text, muted, accent, accentText, hint, track
  case tileTop, tileBottom, onAccent, shadow
  case amber, sidebarText, sidebarMuted, statusCard, statusBorder
}

enum Theme {
  static func color(_ token: Token, _ scheme: ColorScheme) -> Color {
    let dark = scheme == .dark
    switch token {
    case .window: return Color(hex: dark ? 0x1f1b16 : 0xfbf7ef)
    case .titleBar: return Color(hex: dark ? 0x26211a : 0xf3ecdf)
    case .panel: return Color(hex: dark ? 0x2b261e : 0xffffff)
    case .sidebar: return Color(hex: dark ? 0x142b26 : 0x1f3a34)
    case .sidebarSelection: return Color(hex: dark ? 0x24493f : 0x2f5a50)
    case .separator: return Color(hex: dark ? 0x3b3429 : 0xe6dccb)
    case .text: return Color(hex: dark ? 0xf3ebdc : 0x2a2620)
    case .muted: return Color(hex: dark ? 0xa39a88 : 0x6f6859)  // light darkened from the spec's #8c8475 for contrast
    case .accent: return Color(hex: dark ? 0x3ecf9d : 0x18a077)
    case .accentText: return Color(hex: dark ? 0x63e0b4 : 0x0f7a5a)
    case .hint: return Color(hex: dark ? 0xf0946a : 0xc0562f)
    case .track: return Color(hex: dark ? 0x3b3429 : 0xe9dfcd)
    case .tileTop: return Color(hex: 0x5fe0a8)
    case .tileBottom: return Color(hex: 0x0c7a58)
    case .onAccent: return dark ? Color(hex: 0x1f1b16) : Color(hex: 0xffffff)
    case .shadow: return Color(hex: 0x000000).opacity(0.18)
    case .amber: return Color(hex: 0xd99a2b)
    case .sidebarText: return Color(hex: 0xe9f3ef)
    case .sidebarMuted: return Color(hex: dark ? 0x8fb3a8 : 0x9dbdb3)
    case .statusCard: return Color(hex: dark ? 0x1c3a33 : 0x284a42)
    case .statusBorder: return Color(hex: dark ? 0x2b5248 : 0x355e54)
    }
  }
}

extension Color {
  init(hex: UInt32) {
    self.init(red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255)
  }
}

extension Font {
  static func rounded(_ size: CGFloat) -> Font { .system(size: size, weight: .bold, design: .rounded) }
}

/// 10 pt tall bar with round ends. Hidden from accessibility: the text beside it says the same thing.
struct ProgressBar: View {
  let done: Int
  let total: Int
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    GeometryReader { geo in
      ZStack(alignment: .leading) {
        Capsule().fill(Theme.color(.track, scheme))
        Capsule().fill(Theme.color(.accent, scheme))
          .frame(width: total > 0 ? geo.size.width * CGFloat(done) / CGFloat(total) : 0)
      }
    }
    .frame(height: 10)
    .accessibilityHidden(true)
  }
}

struct Pill: View {
  enum Style { case accent, muted, hint, onDark }
  let text: String
  let style: Style
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    let base: Color = switch style {
    case .accent: Theme.color(.accent, scheme)
    case .muted: Theme.color(.muted, scheme)
    case .hint: Theme.color(.hint, scheme)
    case .onDark: Theme.color(.sidebarText, scheme)
    }
    let foreground: Color = switch style {
    case .accent: Theme.color(.accentText, scheme)
    case .onDark: Theme.color(.sidebarText, scheme)
    default: base
    }
    Text(text)
      .font(.system(size: 11, weight: .medium))
      .foregroundStyle(foreground)
      .padding(.horizontal, 9).padding(.vertical, 2)
      .background(base.opacity(0.16), in: Capsule())
      .fixedSize()
  }
}

/// Cartridge-styled segmented control: rounded track, selected segment on a panel-coloured chip.
struct Segmented<Value: Hashable>: View {
  let options: [Value]
  let label: (Value) -> String
  @Binding var selection: Value
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    HStack(spacing: 0) {
      ForEach(options, id: \.self) { option in
        let on = option == selection
        Button { selection = option } label: {
          Text(label(option))
            .font(.system(size: 12))
            .foregroundStyle(Theme.color(on ? .text : .muted, scheme))
            .padding(.horizontal, 12).padding(.vertical, 4)
            .background {
              if on {
                RoundedRectangle(cornerRadius: 6).fill(Theme.color(.panel, scheme))
                  .shadow(color: Theme.color(.shadow, scheme), radius: 1, y: 1)
              }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label(option))
        .accessibilityAddTraits(on ? .isSelected : [])
      }
    }
    .padding(2)
    .background(Theme.color(.track, scheme), in: RoundedRectangle(cornerRadius: 8))
  }
}
