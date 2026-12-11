import SwiftUI
import WidgetKit

/// The latest weigh-in and how weight has moved over about a month.
struct WeightEntry: TimelineEntry {
  let date: Date
  let signedIn: Bool
  /// nil with no weigh-ins.
  let latestKg: Double?
  let weighedOn: Date?
  let changeKg: Double
  /// 0 when there's only one weigh-in, so no trend yet.
  let changeDays: Int
  /// Oldest first.
  let recentKg: [Double]
  var palette: Palette = .dark(accent: Palette.orange)

  var hasTrend: Bool { changeDays > 0 }

  var trendIcon: String {
    if abs(changeKg) < 0.05 { return "arrow.right" }
    return changeKg < 0 ? "arrow.down.right" : "arrow.up.right"
  }

  /// "2.1 kg in 31 days", "No change in 31 days" or "First weigh-in".
  var trendText: String {
    guard hasTrend else { return "First weigh-in" }
    let days = changeDays == 1 ? "1 day" : "\(changeDays) days"
    if abs(changeKg) < 0.05 { return "No change in \(days)" }
    return "\(oneDecimal(abs(changeKg))) kg in \(days)"
  }

  /// "Today", "Yesterday" or "3 days ago", from this entry's date.
  var whenText: String {
    guard let weighedOn else { return "" }
    let calendar = Calendar.current
    let days =
      calendar.dateComponents(
        [.day], from: calendar.startOfDay(for: weighedOn), to: calendar.startOfDay(for: date)
      ).day ?? 0
    switch days {
    case ..<1: return "Today"
    case 1: return "Yesterday"
    default: return "\(days) days ago"
    }
  }

  static let preview = WeightEntry(
    date: Date(), signedIn: true, latestKg: 81.3, weighedOn: Date(), changeKg: -2.1,
    changeDays: 31, recentKg: [84.2, 83.8, 83.9, 83.4, 82.9, 82.6, 82.7, 82.0, 81.6, 81.3])

  static func read(at date: Date) -> WeightEntry {
    let store = WidgetStore()
    let latest = store.double("weight_kg")
    let recent = store.string("weight_recent_kg")
      .split(separator: ",")
      .compactMap { Double($0) }
      .filter { $0.isFinite && $0 > 0 }
    return WeightEntry(
      date: date, signedIn: store.signedIn, latestKg: latest > 0 ? latest : nil,
      weighedOn: parseDay(store.string("weight_day")), changeKg: store.double("weight_change_kg"),
      changeDays: max(store.int("weight_change_days"), 0), recentKg: recent,
      palette: store.palette)
  }
}

struct WeightProvider: TimelineProvider {
  func placeholder(in context: Context) -> WeightEntry { .preview }

  func getSnapshot(in context: Context, completion: @escaping (WeightEntry) -> Void) {
    completion(context.isPreview ? .preview : .read(at: Date()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<WeightEntry>) -> Void) {
    // Midnight moves "Today" on to "Yesterday".
    completion(untilMidnight(WeightEntry.read(at:)))
  }
}

struct WeightWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let entry: WeightEntry

  private var palette: Palette { entry.palette.tracking(.weight) }

  var body: some View {
    Group {
      if family.isAccessory {
        accessory
      } else if !entry.signedIn {
        MessageView(icon: "scalemass.fill", text: "Open MyHealthTrackr to sign in.", palette: palette)
      } else if let latest = entry.latestKg {
        if family == .systemMedium {
          HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
              header(showWhen: true)
              Spacer(minLength: 4)
              weight(latest)
              trend.padding(.top, 4)
            }
            sparkline.frame(maxWidth: .infinity, maxHeight: .infinity)
          }
        } else {
          // Too narrow for the date in the header, so it goes at the bottom.
          VStack(alignment: .leading, spacing: 0) {
            header(showWhen: false)
            Spacer(minLength: 4)
            weight(latest)
            trend.padding(.top, 4)
            Text(entry.whenText)
              .font(.system(size: 12, weight: .medium))
              .foregroundStyle(palette.subtle)
              .lineLimit(1)
              .padding(.top, 2)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      } else {
        MessageView(
          icon: "scalemass.fill", text: "Log a weight to see it here.", palette: palette)
      }
    }
    .containerBackground(palette.background, for: .widget)
  }

  // MARK: Home screen

  private func header(showWhen: Bool) -> some View {
    HStack(spacing: 4) {
      Image(systemName: "scalemass.fill").foregroundStyle(palette.primary)
      Text("Weight").foregroundStyle(palette.text)
      Spacer(minLength: 4)
      if showWhen {
        Text(entry.whenText).foregroundStyle(palette.subtle).lineLimit(1)
      }
    }
    .font(.system(size: 13, weight: .semibold))
  }

  private func weight(_ kg: Double) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 3) {
      Text(oneDecimal(kg))
        .font(.system(size: 32, weight: .bold, design: .rounded))
        .foregroundStyle(palette.text)
        .minimumScaleFactor(0.6)
        .lineLimit(1)
      Text("kg")
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(palette.subtle)
    }
  }

  private var trend: some View {
    HStack(spacing: 4) {
      if entry.hasTrend {
        Image(systemName: entry.trendIcon).foregroundStyle(palette.primary)
      }
      Text(entry.trendText)
        .foregroundStyle(entry.hasTrend ? palette.text : palette.subtle)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }
    .font(.system(size: 13, weight: .semibold))
  }

  /// The recent weigh-ins as a line, latest marked with a dot.
  @ViewBuilder private var sparkline: some View {
    if entry.recentKg.count >= 2 {
      Sparkline(values: entry.recentKg, palette: palette)
        .padding(.vertical, 8)
    } else {
      Text("Log more weights to see a trend.")
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(palette.subtle)
        .multilineTextAlignment(.center)
    }
  }

  // MARK: Lock Screen

  @ViewBuilder private var accessory: some View {
    if !entry.signedIn {
      AccessoryMessageView(icon: "scalemass.fill", text: "Sign in to see weight")
    } else if let latest = entry.latestKg {
      switch family {
      case .accessoryInline:
        if entry.hasTrend {
          Text(
            "\(Image(systemName: "scalemass.fill")) \(oneDecimal(latest)) kg \(Image(systemName: entry.trendIcon)) \(oneDecimal(abs(entry.changeKg)))"
          )
        } else {
          Text("\(Image(systemName: "scalemass.fill")) \(oneDecimal(latest)) kg")
        }
      case .accessoryCircular:
        ZStack {
          AccessoryWidgetBackground()
          VStack(spacing: 0) {
            Text(oneDecimal(latest))
              .font(.system(size: 17, weight: .bold, design: .rounded))
              .minimumScaleFactor(0.6)
              .lineLimit(1)
              .widgetAccentable()
            if entry.hasTrend {
              HStack(spacing: 1) {
                Image(systemName: entry.trendIcon)
                Text(oneDecimal(abs(entry.changeKg)))
              }
              .font(.system(size: 11, weight: .semibold))
              .minimumScaleFactor(0.6)
            } else {
              Text("kg").font(.system(size: 11, weight: .semibold))
            }
          }
          .padding(.horizontal, 4)
        }
      default:
        VStack(alignment: .leading, spacing: 1) {
          HStack(spacing: 4) {
            Image(systemName: "scalemass.fill")
            Text("Weight")
            Spacer(minLength: 4)
            Text(entry.whenText).lineLimit(1)
          }
          .font(.system(size: 13, weight: .semibold))
          .widgetAccentable()
          Text("\(oneDecimal(latest)) kg")
            .font(.system(size: 20, weight: .bold, design: .rounded))
            .lineLimit(1)
          HStack(spacing: 3) {
            if entry.hasTrend { Image(systemName: entry.trendIcon) }
            Text(entry.trendText).lineLimit(1).minimumScaleFactor(0.8)
          }
          .font(.system(size: 13, weight: .medium))
        }
      }
    } else {
      AccessoryMessageView(icon: "scalemass.fill", text: "No weight logged yet")
    }
  }
}

/// A small line chart of weights, scaled to their own range.
struct Sparkline: View {
  let values: [Double]
  let palette: Palette

  var body: some View {
    GeometryReader { geometry in
      let points = points(in: geometry.size)
      ZStack {
        Path { path in
          guard let first = points.first else { return }
          path.move(to: first)
          for point in points.dropFirst() { path.addLine(to: point) }
        }
        .stroke(palette.primary, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        if let last = points.last {
          Circle()
            .fill(palette.primary)
            .frame(width: 8, height: 8)
            .position(last)
        }
      }
    }
  }

  private func points(in size: CGSize) -> [CGPoint] {
    guard values.count >= 2, let low = values.min(), let high = values.max() else { return [] }
    // A flat line sits in the middle rather than on an edge.
    let range = max(high - low, 0.5)
    let middle = (high + low) / 2
    let inset: CGFloat = 4
    let width = max(size.width - inset * 2, 1)
    let height = max(size.height - inset * 2, 1)
    return values.enumerated().map { index, value in
      let x = inset + width * CGFloat(index) / CGFloat(values.count - 1)
      let y = inset + height * CGFloat(0.5 - (value - middle) / range)
      return CGPoint(x: x, y: y)
    }
  }
}

struct WeightWidget: Widget {
  // Must match HomeWidgetSync.iOSWidgetNames in the app.
  let kind = "WeightWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: WeightProvider()) { entry in
      WeightWidgetView(entry: entry)
    }
    .configurationDisplayName("Weight")
    .description("Your latest weight and how it's moved over the last month.")
    .supportedFamilies(allWidgetFamilies)
  }
}
