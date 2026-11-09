import SwiftUI
import WidgetKit

struct BodyEnergyWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetMetricsSnapshot
}

struct BodyEnergyWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> BodyEnergyWidgetEntry {
        BodyEnergyWidgetEntry(date: .now, snapshot: .empty)
    }

    func getSnapshot(in context: Context, completion: @escaping (BodyEnergyWidgetEntry) -> Void) {
        completion(context.isPreview ? BodyEnergyWidgetEntry(date: .now, snapshot: .empty) : currentEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BodyEnergyWidgetEntry>) -> Void) {
        let entry = currentEntry()
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: entry.date)
            ?? entry.date.addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }

    private func currentEntry() -> BodyEnergyWidgetEntry {
        BodyEnergyWidgetEntry(
            date: .now,
            snapshot: WidgetMetricsStore.load() ?? .empty
        )
    }
}

struct BodyEnergyComplicationEntryView: View {
    @Environment(\.widgetFamily) private var family

    let entry: BodyEnergyWidgetProvider.Entry

    var body: some View {
        Group {
            if entry.snapshot.hasData { dataContent } else {
                Text("暂无数据").font(.caption).foregroundStyle(.secondary)
            }
        }
        .widgetURL(URL(string: "bodyenergy://energy"))
        .containerBackground(.background.tertiary, for: .widget)
    }

    @ViewBuilder
    private var dataContent: some View {
        switch family {
        case .accessoryInline:
            Text("\(entry.snapshot.isStale ? "上次电量" : "电量") \(entry.snapshot.energyScore)")
        case .accessoryCircular:
            energyGauge
        case .accessoryCorner:
            energyCornerGauge
        case .accessoryRectangular:
            energyRectangular
#if os(iOS)
        case .systemSmall:
            energySystemSmall
        case .systemMedium:
            energySystemMedium
#endif
        default:
            energyRectangular
        }
    }

    private var energyGauge: some View {
        Gauge(value: Double(entry.snapshot.energyScore), in: 0...100) {
            Image(systemName: "bolt.heart")
        } currentValueLabel: {
            VStack(spacing: 0) {
                Text("\(entry.snapshot.energyScore)")
                if entry.snapshot.isStale { Text("上次").font(.system(size: 8)) }
            }
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(energyTint)
    }

    private var energyCornerGauge: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(entry.snapshot.energyScore)")
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(energyTint)

            Text(energyLevelTitle)
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .widgetLabel {
            Text(energyLevelTitle)
        }
    }

    private var energyRectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Label("身体电量", systemImage: "bolt.heart")
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)

                Spacer(minLength: 2)

                Text("\(entry.snapshot.energyScore)")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(energyTint)
            }

            Gauge(value: Double(entry.snapshot.energyScore), in: 0...100) {
                EmptyView()
            }
            .gaugeStyle(.accessoryLinearCapacity)
            .tint(energyTint)

            Text(energyLevelTitle)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(energyTint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

#if os(iOS)
    private var energySystemSmall: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("身体电量", systemImage: "bolt.heart.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            Text("\(entry.snapshot.energyScore)")
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(energyTint)

            Gauge(value: Double(entry.snapshot.energyScore), in: 0...100) {
                EmptyView()
            }
            .tint(energyTint)

            HStack {
                compactMetric(title: "恢复", value: "\(entry.snapshot.recoveryScore)")
                Spacer()
                compactMetric(title: "状态", value: energyLevelTitle)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(.background.tertiary, for: .widget)
    }

    private var energySystemMedium: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Label("身体电量", systemImage: "bolt.heart.fill")
                    .font(.headline)

                Text(energyLevelTitle)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(energyTint)

                Text("采样于 \(entry.snapshot.updatedAt, style: .time)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: 10) {
                Text("\(entry.snapshot.energyScore)")
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .foregroundStyle(energyTint)

                Gauge(value: Double(entry.snapshot.energyScore), in: 0...100) {
                    EmptyView()
                }
                .frame(width: 120)
                .tint(energyTint)

                HStack(spacing: 12) {
                    compactMetric(title: "恢复", value: "\(entry.snapshot.recoveryScore)")
                    compactMetric(title: "压力", value: entry.snapshot.hasStressData ? "\(entry.snapshot.stressScore)" : "—")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerBackground(.background.tertiary, for: .widget)
    }
#endif

    private var energyTint: Color {
        switch entry.snapshot.energyScore {
        case 70...100:
            return .green
        case 40..<70:
            return .yellow
        default:
            return .red
        }
    }

    private var energyLevelTitle: String {
        if entry.snapshot.isSampleData { return "示例数据" }
        if entry.snapshot.isStale { return "上次记录" }
        switch entry.snapshot.energyScore {
        case 70...100:
            return "充足"
        case 40..<70:
            return "平稳"
        default:
            return "偏低"
        }
    }
}

// 压力复杂表盘：用 Lulu 的静态表情图表达压力状态。
// 不使用 StressFace，避免在 widget 进程里加载动画图集和 Canvas 绘制。
struct StressComplicationEntryView: View {
    @Environment(\.widgetFamily) private var family

    let entry: BodyEnergyWidgetProvider.Entry

    private var snapshot: WidgetMetricsSnapshot { entry.snapshot }
    private var hasData: Bool { snapshot.hasStressData }
    private var isStale: Bool { hasData && snapshot.isStressStale }
    private var score: Int { hasData ? min(max(snapshot.stressScore, 0), 100) : 0 }
    private var scoreText: String { hasData ? "\(score)" : "--" }
    private var mood: StressMood { hasData ? StressMood(score: score) : .calm }
    private var tint: Color { hasData ? mood.color : .gray }
    private var moodTitle: String { hasData ? mood.title : "暂无数据" }
    private var statusTitle: String { isStale ? "上次 · \(moodTitle)" : moodTitle }

    var body: some View {
        content.widgetURL(URL(string: "bodyenergy://stress"))
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryInline:
            Text("压力 \(scoreText) · \(statusTitle)")
        case .accessoryCircular:
            circular
        case .accessoryCorner:
            capybara
                .padding(2)
                .widgetLabel {
                    Gauge(value: Double(score), in: 0...100) {
                        Text("\(statusTitle) \(scoreText)")
                    }
                    .tint(tint)
                }
#if os(iOS)
        case .systemSmall:
            systemSmall
        case .systemMedium:
            systemMedium
#endif
        default:
            rectangular
        }
    }

    private var capybara: some View {
        // 复杂表盘快照限制图片尺寸（约 122pt 以内），必须用缩小版素材。
        Image(mood.capybaraImageName + "Widget")
            .resizable()
            .scaledToFit()
            .opacity(hasData && !isStale ? 1 : 0.6)
    }

    private var circular: some View {
        Gauge(value: Double(score), in: 0...100) {
            Text("压力")
        } currentValueLabel: {
            capybara.padding(2)
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(tint)
    }

    private var rectangular: some View {
        HStack(spacing: 8) {
            capybara.frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("压力")
                        .font(.system(size: 11, weight: .semibold))
                    Text(scoreText)
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .widgetAccentable()
                }

                Gauge(value: Double(score), in: 0...100) { EmptyView() }
                    .gaugeStyle(.accessoryLinearCapacity)
                    .tint(tint)

                Text(statusTitle)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

#if os(iOS)
    private var systemSmall: some View {
        VStack(spacing: 6) {
            capybara.frame(maxHeight: .infinity)
            Text(scoreText)
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
            Text(statusTitle)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var systemMedium: some View {
        HStack(spacing: 16) {
            capybara.frame(maxWidth: 110)

            VStack(alignment: .leading, spacing: 6) {
                Text("压力")
                    .font(.headline)
                Text(scoreText)
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(tint)
                Gauge(value: Double(score), in: 0...100) { EmptyView() }
                    .tint(tint)
                Text(statusTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
#endif
}

private func metricLabel(title: String, value: String, tint: Color) -> some View {
    VStack(alignment: .leading, spacing: 1) {
        Text(title)
            .font(.caption2)
            .foregroundStyle(.secondary)

        Text(value)
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint)
            .lineLimit(1)
    }
}

#if os(iOS)
private func compactMetric(title: String, value: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
        Text(title)
            .font(.caption2)
            .foregroundStyle(.secondary)

        Text(value)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
    }
}
#endif

private var energySupportedFamilies: [WidgetFamily] {
#if os(iOS)
    return [
        .systemSmall,
        .systemMedium
    ]
#else
    return [
        .accessoryInline,
        .accessoryCircular,
        .accessoryCorner,
        .accessoryRectangular
    ]
#endif
}

struct BodyEnergyComplication: Widget {
    let kind = "BodyEnergyComplication"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BodyEnergyWidgetProvider()) { entry in
            BodyEnergyComplicationEntryView(entry: entry)
        }
        .configurationDisplayName("身体电量")
        .description("显示当前身体电量与恢复状态。")
        .supportedFamilies(energySupportedFamilies)
    }
}

struct StressComplication: Widget {
    let kind = "StressComplication"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BodyEnergyWidgetProvider()) { entry in
            StressComplicationEntryView(entry: entry)
#if os(watchOS)
                .containerBackground(for: .widget) { Color.clear }
#else
                .containerBackground(.background.tertiary, for: .widget)
#endif
        }
        .configurationDisplayName("压力")
        .description("用 Lulu 的表情显示当前压力状态。")
        .supportedFamilies(stressSupportedFamilies)
    }
}

private var stressSupportedFamilies: [WidgetFamily] { energySupportedFamilies }

#Preview(as: .accessoryRectangular) {
    BodyEnergyComplication()
} timeline: {
    BodyEnergyWidgetEntry(date: .now, snapshot: .preview)
}

private func stressPreviewEntry(_ score: Int) -> BodyEnergyWidgetEntry {
    var snapshot = WidgetMetricsSnapshot.preview
    snapshot.stressScore = score
    snapshot.stress = StressSnapshot(score: score, levelTitle: StressMood(score: score).title,
                                     updatedAt: .now, validUntil: .distantFuture, basis: "预览")
    return BodyEnergyWidgetEntry(date: .now, snapshot: snapshot)
}

#Preview(as: .accessoryRectangular) {
    StressComplication()
} timeline: {
    stressPreviewEntry(20)
    stressPreviewEntry(45)
    stressPreviewEntry(65)
    stressPreviewEntry(88)
}

#Preview(as: .accessoryCircular) {
    StressComplication()
} timeline: {
    stressPreviewEntry(20)
    stressPreviewEntry(45)
    stressPreviewEntry(65)
    stressPreviewEntry(88)
}

#if os(watchOS)
#Preview(as: .accessoryCorner) {
    StressComplication()
} timeline: {
    stressPreviewEntry(20)
    stressPreviewEntry(45)
    stressPreviewEntry(65)
    stressPreviewEntry(88)
}
#endif

#if os(iOS)
#Preview(as: .systemSmall) {
    BodyEnergyComplication()
} timeline: {
    BodyEnergyWidgetEntry(date: .now, snapshot: .preview)
}

#Preview(as: .systemMedium) {
    StressComplication()
} timeline: {
    stressPreviewEntry(20)
    stressPreviewEntry(45)
    stressPreviewEntry(65)
    stressPreviewEntry(88)
}
#endif
