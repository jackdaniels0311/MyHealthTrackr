import SwiftUI
import WidgetKit

/// Shared with the app. Must match both entitlements files and
/// HomeWidgetSync.appGroupId.
let appGroupId = "group.com.jackdaniels.MyHealthTrackr"

/// Reads what the app saves for the widgets (lib/services/home_widget_sync.dart).
/// The app never writes null: a missing day is '' and a missing goal or
/// weight is 0, and anything never written reads as the same defaults.
struct WidgetStore {
  private let defaults = UserDefaults(suiteName: appGroupId)

  var signedIn: Bool { (defaults?.object(forKey: "signed_in") as? NSNumber)?.boolValue ?? false }

  func string(_ key: String) -> String { defaults?.string(forKey: key) ?? "" }

  func int(_ key: String) -> Int { (defaults?.object(forKey: key) as? NSNumber)?.intValue ?? 0 }

  func double(_ key: String) -> Double {
    let value = (defaults?.object(forKey: key) as? NSNumber)?.doubleValue ?? 0
    return value.isFinite ? value : 0
  }

  /// A positive number from `key`, or nil for 0 (none).
  func positiveInt(_ key: String) -> Int? {
    let value = int(key)
    return value > 0 ? value : nil
  }

  /// Whether the day saved under `key` is the day of `date`. On a new day
  /// the saved totals are yesterday's, so the widgets start from zero.
  func isSameDay(_ key: String, as date: Date) -> Bool { string(key) == dayKey(date) }

  /// The app's Dark or Light mode and accent colour. Dark and orange until
  /// the app has written them.
  var palette: Palette {
    let dark = (defaults?.object(forKey: "dark_mode") as? NSNumber)?.boolValue ?? true
    let accent = (defaults?.object(forKey: "accent_argb") as? NSNumber)
      .map { Palette.colour(argb: $0.intValue) } ?? Palette.orange
    return dark ? .dark(accent: accent) : .light(accent: accent)
  }
}

/// An entry now and another at midnight, so daily totals reset even if the
/// app isn't opened. The app reloads the widgets whenever its numbers change.
func untilMidnight<Entry: TimelineEntry>(_ make: (Date) -> Entry) -> Timeline<Entry> {
  let now = Date()
  let midnight = Calendar.current.startOfDay(
    for: Calendar.current.date(byAdding: .day, value: 1, to: now) ?? now)
  return Timeline(entries: [make(now), make(midnight)], policy: .after(midnight))
}

private let dayFormatter: DateFormatter = {
  let formatter = DateFormatter()
  formatter.calendar = Calendar(identifier: .gregorian)
  formatter.locale = Locale(identifier: "en_US_POSIX")
  formatter.dateFormat = "yyyy-MM-dd"
  return formatter
}()

/// yyyy-MM-dd, as the app writes days.
func dayKey(_ date: Date) -> String { dayFormatter.string(from: date) }

/// A yyyy-MM-dd day from the app, or nil for '' or anything unreadable.
func parseDay(_ key: String) -> Date? { key.isEmpty ? nil : dayFormatter.date(from: key) }

/// What a widget tracks, each with its own colour as in the app.
enum Tracker {
  case calories, water, weight
}

/// The widgets' colours, matching the app's palettes in
/// lib/themes/app_colours.dart.
struct Palette {
  let isDark: Bool
  let background: Color
  let track: Color
  /// The widget's main colour: its tracker's colour once [tracking] is
  /// applied, else the app's accent.
  var primary: Color
  /// The app's accent colour, for things the app shows in it (the streak).
  let accent: Color
  let text: Color
  let subtle: Color

  static let orange = colour(argb: 0xFFDB5A2C)

  static func dark(accent: Color) -> Palette {
    Palette(
      isDark: true, background: colour(argb: 0xFF141619), track: Color.white.opacity(0.1),
      primary: accent, accent: accent, text: colour(argb: 0xFFF3F5F7),
      subtle: colour(argb: 0xFF8F98A1))
  }

  static func light(accent: Color) -> Palette {
    Palette(
      isDark: false, background: colour(argb: 0xFFFFFFFF), track: colour(argb: 0xFFE3E6EA),
      primary: accent, accent: accent, text: colour(argb: 0xFF15181C),
      subtle: colour(argb: 0xFF68717B))
  }

  /// This palette with [primary] in the tracker's colour, as the app uses
  /// it: calories in accentMeal (Trends), water in accentHydration (Water
  /// card, Trends) and weight in accentLime (the weight chart's line).
  func tracking(_ tracker: Tracker) -> Palette {
    var copy = self
    switch tracker {
    case .calories: copy.primary = Palette.colour(argb: isDark ? 0xFFF2A65A : 0xFFE08A2E)
    case .water: copy.primary = Palette.colour(argb: isDark ? 0xFF5DA2FF : 0xFF2F80ED)
    case .weight: copy.primary = Palette.colour(argb: isDark ? 0xFF9CDE68 : 0xFF6DB33F)
    }
    return copy
  }

  static func colour(argb: Int) -> Color {
    Color(
      red: Double((argb >> 16) & 0xFF) / 255, green: Double((argb >> 8) & 0xFF) / 255,
      blue: Double(argb & 0xFF) / 255)
  }
}

func formatted(_ value: Int) -> String {
  let formatter = NumberFormatter()
  formatter.numberStyle = .decimal
  return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
}

/// One decimal place, like the app's weights: 81.3.
func oneDecimal(_ value: Double) -> String { String(format: "%.1f", value) }

/// A progress ring with a label in the middle, for the small and medium
/// home screen widgets.
struct ProgressRing<Label: View>: View {
  let progress: Double
  let palette: Palette
  @ViewBuilder let label: Label

  var body: some View {
    ZStack {
      Circle().stroke(palette.track, lineWidth: 9)
      Circle()
        .trim(from: 0, to: min(max(progress, 0), 1))
        .stroke(palette.primary, style: StrokeStyle(lineWidth: 9, lineCap: .round))
        .rotationEffect(.degrees(-90))
      label.padding(.horizontal, 12)
    }
  }
}

/// A label and value pair for the medium widgets.
struct StatView: View {
  let label: String
  let value: String
  let palette: Palette

  var body: some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(palette.subtle)
      Text(value)
        .font(.system(size: 15, weight: .bold))
        .foregroundStyle(palette.text)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
  }
}

/// What a home screen widget shows when it has nothing to show yet.
struct MessageView: View {
  let icon: String
  let text: String
  let palette: Palette

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Image(systemName: icon).foregroundStyle(palette.primary)
      Text(text)
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(palette.text)
      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// What a Lock Screen widget shows when it has nothing to show yet. iOS
/// tints the Lock Screen itself, so these don't use the app's colours.
struct AccessoryMessageView: View {
  @Environment(\.widgetFamily) private var family
  let icon: String
  let text: String

  var body: some View {
    switch family {
    case .accessoryInline:
      Text("\(Image(systemName: icon)) \(text)")
    case .accessoryCircular:
      ZStack {
        AccessoryWidgetBackground()
        Image(systemName: icon).font(.system(size: 20, weight: .semibold))
      }
    default:
      HStack(alignment: .top, spacing: 6) {
        Image(systemName: icon).widgetAccentable()
        Text(text).font(.system(size: 14, weight: .semibold))
        Spacer(minLength: 0)
      }
      .frame(maxHeight: .infinity, alignment: .top)
    }
  }
}

extension WidgetFamily {
  var isAccessory: Bool {
    switch self {
    case .accessoryCircular, .accessoryRectangular, .accessoryInline: return true
    default: return false
    }
  }
}

/// Every widget's families: home screen small and medium, and the three
/// Lock Screen sizes.
let allWidgetFamilies: [WidgetFamily] = [
  .systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline,
]

@main
struct MyHealthTrackrWidgets: WidgetBundle {
  var body: some Widget {
    CaloriesWidget()
    WaterWidget()
    WeightWidget()
  }
}
