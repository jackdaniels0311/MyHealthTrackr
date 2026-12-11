import SwiftUI
import WidgetKit

/// Calories left today and the logging streak, from the numbers the app
/// saves in the shared app group (see lib/services/home_widget_sync.dart).
private let appGroupId = "group.com.jackdaniels.MyHealthTrackr"

struct CaloriesEntry: TimelineEntry {
  let date: Date
  let signedIn: Bool
  let eatenKcal: Int
  let goalKcal: Int?
  let streakDays: Int
  var palette: Palette = .dark(accent: Palette.orange)

  var leftKcal: Int? { goalKcal.map { $0 - eatenKcal } }

  /// 0...1 of the goal eaten, for the ring.
  var progress: Double {
    guard let goal = goalKcal, goal > 0 else { return 0 }
    return min(max(Double(eatenKcal) / Double(goal), 0), 1)
  }

  static let preview = CaloriesEntry(
    date: Date(), signedIn: true, eatenKcal: 1240, goalKcal: 2100,
    streakDays: 12)
}

struct CaloriesProvider: TimelineProvider {
  func placeholder(in context: Context) -> CaloriesEntry { .preview }

  func getSnapshot(in context: Context, completion: @escaping (CaloriesEntry) -> Void) {
    completion(context.isPreview ? .preview : entry(at: Date()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<CaloriesEntry>) -> Void) {
    let now = Date()
    // A second entry at midnight resets the day's calories even if the app
    // isn't opened. The app reloads the widget whenever its numbers change.
    let midnight = Calendar.current.startOfDay(
      for: Calendar.current.date(byAdding: .day, value: 1, to: now) ?? now)
    completion(
      Timeline(entries: [entry(at: now), entry(at: midnight)], policy: .after(midnight)))
  }

  private func entry(at date: Date) -> CaloriesEntry {
    var entry = counts(at: date)
    entry.palette = palette()
    return entry
  }

  /// The app's Dark or Light mode and accent colour (written by
  /// HomeWidgetSync). Dark and orange until the app has written them.
  private func palette() -> Palette {
    let defaults = UserDefaults(suiteName: appGroupId)
    let dark = defaults?.object(forKey: "dark_mode") as? Bool ?? true
    let accent = (defaults?.object(forKey: "accent_argb") as? Int).map(Palette.colour(argb:))
      ?? Palette.orange
    return dark ? .dark(accent: accent) : .light(accent: accent)
  }

  private func counts(at date: Date) -> CaloriesEntry {
    let defaults = UserDefaults(suiteName: appGroupId)
    let signedIn = defaults?.bool(forKey: "signed_in") ?? false
    let savedDay = defaults?.string(forKey: "day")
    // The app writes 0 when there is no goal.
    let goal = (defaults?.object(forKey: "goal_kcal") as? Int).flatMap { $0 > 0 ? $0 : nil }
    let sameDay = savedDay == dayKey(date)
    // On a new day nothing has been eaten yet, whatever was saved.
    let eaten = sameDay ? (defaults?.integer(forKey: "eaten_kcal") ?? 0) : 0
    return CaloriesEntry(
      date: date, signedIn: signedIn, eatenKcal: eaten, goalKcal: goal,
      streakDays: defaults?.integer(forKey: "streak_days") ?? 0)
  }

  private func dayKey(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: date)
  }
}

/// The widget's colours, matching the app's palettes in
/// lib/themes/app_colours.dart.
struct Palette {
  let background: Color
  let track: Color
  let primary: Color
  let text: Color
  let subtle: Color

  static let orange = colour(argb: 0xFFDB5A2C)

  static func dark(accent: Color) -> Palette {
    Palette(
      background: colour(argb: 0xFF141619), track: Color.white.opacity(0.1), primary: accent,
      text: colour(argb: 0xFFF3F5F7), subtle: colour(argb: 0xFF8F98A1))
  }

  static func light(accent: Color) -> Palette {
    Palette(
      background: colour(argb: 0xFFFFFFFF), track: colour(argb: 0xFFE3E6EA), primary: accent,
      text: colour(argb: 0xFF15181C), subtle: colour(argb: 0xFF68717B))
  }

  static func colour(argb: Int) -> Color {
    Color(
      red: Double((argb >> 16) & 0xFF) / 255, green: Double((argb >> 8) & 0xFF) / 255,
      blue: Double(argb & 0xFF) / 255)
  }
}

private func formatted(_ value: Int) -> String {
  let formatter = NumberFormatter()
  formatter.numberStyle = .decimal
  return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
}

struct CaloriesWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let entry: CaloriesEntry

  private var palette: Palette { entry.palette }

  var body: some View {
    Group {
      if !entry.signedIn {
        message("Open MyHealthTrackr to sign in.")
      } else if entry.goalKcal == nil {
        message("Finish your profile to get a calorie goal.")
      } else if family == .systemMedium {
        HStack(spacing: 18) {
          ring.frame(width: 104, height: 104)
          VStack(alignment: .leading, spacing: 10) {
            stat(label: "Eaten", value: "\(formatted(entry.eatenKcal)) kcal")
            stat(label: "Goal", value: "\(formatted(entry.goalKcal ?? 0)) kcal")
            streak
          }
          Spacer(minLength: 0)
        }
      } else {
        VStack(alignment: .leading, spacing: 8) {
          ring.frame(maxWidth: .infinity, maxHeight: .infinity)
          streak
        }
      }
    }
    .containerBackground(palette.background, for: .widget)
  }

  private var ring: some View {
    let left = entry.leftKcal ?? 0
    return ZStack {
      Circle().stroke(palette.track, lineWidth: 9)
      Circle()
        .trim(from: 0, to: entry.progress)
        .stroke(palette.primary, style: StrokeStyle(lineWidth: 9, lineCap: .round))
        .rotationEffect(.degrees(-90))
      VStack(spacing: 0) {
        Text(formatted(abs(left)))
          .font(.system(size: 22, weight: .bold, design: .rounded))
          .foregroundStyle(palette.text)
          .minimumScaleFactor(0.6)
          .lineLimit(1)
        Text(left >= 0 ? "kcal left" : "kcal over")
          .font(.system(size: 11, weight: .medium))
          .foregroundStyle(palette.subtle)
      }
      .padding(.horizontal, 12)
    }
  }

  private var streak: some View {
    HStack(spacing: 4) {
      Image(systemName: "flame.fill").foregroundStyle(palette.primary)
      Text(
        entry.streakDays == 1 ? "1 day streak" : "\(formatted(entry.streakDays)) day streak"
      )
      .foregroundStyle(palette.text)
      .lineLimit(1)
      .minimumScaleFactor(0.8)
    }
    .font(.system(size: 13, weight: .semibold))
  }

  private func stat(label: String, value: String) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(palette.subtle)
      Text(value).font(.system(size: 15, weight: .bold)).foregroundStyle(palette.text)
    }
  }

  private func message(_ text: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Image(systemName: "flame.fill").foregroundStyle(palette.primary)
      Text(text)
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(palette.text)
      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct CaloriesWidget: Widget {
  // Must match HomeWidgetSync.iOSWidgetName in the app.
  let kind = "CaloriesWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: CaloriesProvider()) { entry in
      CaloriesWidgetView(entry: entry)
    }
    .configurationDisplayName("Calories left")
    .description("Today's calories left and your logging streak.")
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}

@main
struct CaloriesWidgetBundle: WidgetBundle {
  var body: some Widget {
    CaloriesWidget()
  }
}
