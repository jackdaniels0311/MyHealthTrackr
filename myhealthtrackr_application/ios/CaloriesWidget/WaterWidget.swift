import SwiftUI
import WidgetKit

/// Today's water against the goal.
struct WaterEntry: TimelineEntry {
  let date: Date
  let signedIn: Bool
  let drunkMl: Int
  let goalMl: Int?
  var palette: Palette = .dark(accent: Palette.orange)

  /// 0...1 of the goal drunk.
  var progress: Double {
    guard let goal = goalMl, goal > 0 else { return 0 }
    return min(max(Double(drunkMl) / Double(goal), 0), 1)
  }

  var leftMl: Int? { goalMl.map { max($0 - drunkMl, 0) } }

  var reachedGoal: Bool { (goalMl ?? 0) > 0 && drunkMl >= (goalMl ?? 0) }

  /// "1,250 ml to go" or "Goal reached".
  var statusText: String {
    guard let left = leftMl else { return "No water goal yet" }
    return reachedGoal ? "Goal reached" : "\(formatted(left)) ml to go"
  }

  /// Litres with one decimal place, for the small Lock Screen circle.
  var litres: String { "\(oneDecimal(Double(drunkMl) / 1000))L" }

  static let preview = WaterEntry(date: Date(), signedIn: true, drunkMl: 1250, goalMl: 2500)

  static func read(at date: Date) -> WaterEntry {
    let store = WidgetStore()
    // On a new day nothing has been drunk yet, whatever was saved.
    let drunk = store.isSameDay("water_day", as: date) ? max(store.int("water_ml"), 0) : 0
    return WaterEntry(
      date: date, signedIn: store.signedIn, drunkMl: drunk,
      goalMl: store.positiveInt("water_goal_ml"), palette: store.palette)
  }
}

struct WaterProvider: TimelineProvider {
  func placeholder(in context: Context) -> WaterEntry { .preview }

  func getSnapshot(in context: Context, completion: @escaping (WaterEntry) -> Void) {
    completion(context.isPreview ? .preview : .read(at: Date()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<WaterEntry>) -> Void) {
    completion(untilMidnight(WaterEntry.read(at:)))
  }
}

struct WaterWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let entry: WaterEntry

  private var palette: Palette { entry.palette.tracking(.water) }

  var body: some View {
    Group {
      if family.isAccessory {
        accessory
      } else if !entry.signedIn {
        MessageView(icon: "drop.fill", text: "Open MyHealthTrackr to sign in.", palette: palette)
      } else if family == .systemMedium {
        HStack(spacing: 18) {
          ring.frame(width: 104, height: 104)
          VStack(alignment: .leading, spacing: 10) {
            StatView(label: "Drunk", value: "\(formatted(entry.drunkMl)) ml", palette: palette)
            StatView(
              label: "Goal", value: entry.goalMl.map { "\(formatted($0)) ml" } ?? "Not set",
              palette: palette)
            status
          }
          Spacer(minLength: 0)
        }
      } else {
        VStack(alignment: .leading, spacing: 8) {
          ring.frame(maxWidth: .infinity, maxHeight: .infinity)
          status
        }
      }
    }
    .containerBackground(palette.background, for: .widget)
  }

  // MARK: Home screen

  private var ring: some View {
    ProgressRing(progress: entry.progress, palette: palette) {
      VStack(spacing: 0) {
        Text(formatted(entry.drunkMl))
          .font(.system(size: 22, weight: .bold, design: .rounded))
          .foregroundStyle(palette.text)
          .minimumScaleFactor(0.6)
          .lineLimit(1)
        Text(entry.goalMl.map { "of \(formatted($0)) ml" } ?? "ml today")
          .font(.system(size: 11, weight: .medium))
          .foregroundStyle(palette.subtle)
          .minimumScaleFactor(0.7)
          .lineLimit(1)
      }
    }
  }

  private var status: some View {
    HStack(spacing: 4) {
      Image(systemName: entry.reachedGoal ? "checkmark.circle.fill" : "drop.fill")
        .foregroundStyle(palette.primary)
      Text(entry.statusText)
        .foregroundStyle(palette.text)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
    .font(.system(size: 13, weight: .semibold))
  }

  // MARK: Lock Screen

  @ViewBuilder private var accessory: some View {
    if !entry.signedIn {
      AccessoryMessageView(icon: "drop.fill", text: "Sign in to see water")
    } else {
      switch family {
      case .accessoryInline:
        Text("\(Image(systemName: "drop.fill")) \(amountText)")
      case .accessoryCircular:
        Gauge(value: entry.progress) {
          Image(systemName: "drop.fill")
        } currentValueLabel: {
          Text(entry.litres).minimumScaleFactor(0.5)
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .widgetAccentable()
      default:
        VStack(alignment: .leading, spacing: 2) {
          Text("\(Image(systemName: "drop.fill")) \(amountText)")
            .font(.system(size: 15, weight: .bold))
            .widgetAccentable()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
          Gauge(value: entry.progress) { EmptyView() }
            .gaugeStyle(.accessoryLinearCapacity)
          Text(entry.statusText)
            .font(.system(size: 13, weight: .medium))
            .lineLimit(1)
        }
      }
    }
  }

  /// "1,250 / 2,500 ml", or "1,250 ml" with no goal.
  private var amountText: String {
    if let goal = entry.goalMl {
      return "\(formatted(entry.drunkMl)) / \(formatted(goal)) ml"
    }
    return "\(formatted(entry.drunkMl)) ml"
  }
}

struct WaterWidget: Widget {
  // Must match HomeWidgetSync.iOSWidgetNames in the app.
  let kind = "WaterWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: WaterProvider()) { entry in
      WaterWidgetView(entry: entry)
    }
    .configurationDisplayName("Water")
    .description("How much water you've had today against your goal.")
    .supportedFamilies(allWidgetFamilies)
  }
}
