import SwiftUI
import WidgetKit

/// Calories left today and the logging streak.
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

  var streakText: String {
    streakDays == 1 ? "1 day streak" : "\(formatted(streakDays)) day streak"
  }

  static let preview = CaloriesEntry(
    date: Date(), signedIn: true, eatenKcal: 1240, goalKcal: 2100, streakDays: 12)

  static func read(at date: Date) -> CaloriesEntry {
    let store = WidgetStore()
    // On a new day nothing has been eaten yet, whatever was saved.
    let eaten = store.isSameDay("day", as: date) ? max(store.int("eaten_kcal"), 0) : 0
    return CaloriesEntry(
      date: date, signedIn: store.signedIn, eatenKcal: eaten,
      goalKcal: store.positiveInt("goal_kcal"), streakDays: max(store.int("streak_days"), 0),
      palette: store.palette)
  }
}

struct CaloriesProvider: TimelineProvider {
  func placeholder(in context: Context) -> CaloriesEntry { .preview }

  func getSnapshot(in context: Context, completion: @escaping (CaloriesEntry) -> Void) {
    completion(context.isPreview ? .preview : .read(at: Date()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<CaloriesEntry>) -> Void) {
    completion(untilMidnight(CaloriesEntry.read(at:)))
  }
}

struct CaloriesWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let entry: CaloriesEntry

  private var palette: Palette { entry.palette.tracking(.calories) }

  var body: some View {
    Group {
      if family.isAccessory {
        accessory
      } else if !entry.signedIn {
        MessageView(icon: "flame.fill", text: "Open MyHealthTrackr to sign in.", palette: palette)
      } else if entry.goalKcal == nil {
        MessageView(
          icon: "flame.fill", text: "Finish your profile to get a calorie goal.", palette: palette)
      } else if family == .systemMedium {
        HStack(spacing: 18) {
          ring.frame(width: 104, height: 104)
          VStack(alignment: .leading, spacing: 10) {
            StatView(label: "Eaten", value: "\(formatted(entry.eatenKcal)) kcal", palette: palette)
            StatView(
              label: "Goal", value: "\(formatted(entry.goalKcal ?? 0)) kcal", palette: palette)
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

  // MARK: Home screen

  private var ring: some View {
    let left = entry.leftKcal ?? 0
    return ProgressRing(progress: entry.progress, palette: palette) {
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
    }
  }

  private var streak: some View {
    HStack(spacing: 4) {
      // The app shows the streak in its accent colour.
      Image(systemName: "flame.fill").foregroundStyle(palette.accent)
      Text(entry.streakText)
        .foregroundStyle(palette.text)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
    .font(.system(size: 13, weight: .semibold))
  }

  // MARK: Lock Screen

  @ViewBuilder private var accessory: some View {
    if !entry.signedIn {
      AccessoryMessageView(icon: "flame.fill", text: "Sign in to see calories")
    } else if let left = entry.leftKcal {
      switch family {
      case .accessoryInline:
        Text("\(Image(systemName: "flame.fill")) \(leftText(left))")
      case .accessoryCircular:
        Gauge(value: entry.progress) {
          Image(systemName: "flame.fill")
        } currentValueLabel: {
          Text(formatted(left)).minimumScaleFactor(0.5)
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .widgetAccentable()
      default:
        VStack(alignment: .leading, spacing: 2) {
          Text("\(Image(systemName: "flame.fill")) \(leftText(left))")
            .font(.system(size: 15, weight: .bold))
            .widgetAccentable()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
          Gauge(value: entry.progress) { EmptyView() }
            .gaugeStyle(.accessoryLinearCapacity)
          Text(entry.streakText)
            .font(.system(size: 13, weight: .medium))
            .lineLimit(1)
        }
      }
    } else {
      AccessoryMessageView(icon: "flame.fill", text: "No calorie goal yet")
    }
  }

  private func leftText(_ left: Int) -> String {
    left >= 0 ? "\(formatted(left)) kcal left" : "\(formatted(-left)) kcal over"
  }
}

struct CaloriesWidget: Widget {
  // Must match HomeWidgetSync.iOSWidgetNames in the app.
  let kind = "CaloriesWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: CaloriesProvider()) { entry in
      CaloriesWidgetView(entry: entry)
    }
    .configurationDisplayName("Calories left")
    .description("Today's calories left and your logging streak.")
    .supportedFamilies(allWidgetFamilies)
  }
}
