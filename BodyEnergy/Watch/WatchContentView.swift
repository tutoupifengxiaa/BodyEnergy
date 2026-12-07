import SwiftUI

struct WatchContentView: View {
    @EnvironmentObject private var viewModel: WatchEnergyViewModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedPage = 0
    @State private var selectedHistoryDate: Date?
    @State private var selectedStressHour: Int?
    @State private var selectedMetric: HealthInsightMetric?
    @State private var selectedFeature: WatchFeature?

    @ScaledMetric(relativeTo: .title2) private var watchEnergyScoreSize: CGFloat = 32
    @ScaledMetric(relativeTo: .title3) private var watchStressScoreSize: CGFloat = 24
    private var mint: Color { viewModel.activities.preferences.settings.theme.tint }
    private var cardColor: Color { Color.white.opacity(0.09) }

    var body: some View {
        TabView(selection: $selectedPage) {
            overviewPage.tag(0)
            Group { if viewModel.hasPressure { stressPage } else { emptyPressureCard } }.tag(1)
            metricsPage.tag(2)
            workoutPage.tag(3)
        }
        .tabViewStyle(.page(indexDisplayMode: .automatic))
        .background(Color.black)
        .tint(mint)
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            viewModel.onAppear()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(180)) } catch { return }
                viewModel.refresh()
            }
        }
        .onOpenURL { url in if url.host == "stress" { selectedPage = 1 } }
        .onReceive(viewModel.$notificationDestination) { destination in
            guard let destination else { return }
            if destination == "breathing" { selectedMetric = nil; selectedFeature = .breathing }
            else { selectedFeature = nil; selectedMetric = nil; selectedPage = 1 }
            viewModel.clearNotificationDestination()
        }
        .fullScreenCover(item: $selectedMetric) { metric in
            WatchMetricDetailView(explanation: viewModel.explanation(for: metric),
                                  sleepDetails: metric == .sleep ? viewModel.metrics.health?.sleepDetails : nil)
                .tint(mint)
        }
        .fullScreenCover(item: $selectedFeature) { feature in
            Group {
                switch feature {
                case .breathing: ActivitySessionView(store: viewModel.activities)
                case .feeling: FeelingCheckInView(store: viewModel.activities)
                case .insights: InsightsView(appStore: viewModel.appStore)
                case .history: ActivityHistoryView(store: viewModel.activities)
                case .settings: AppSettingsView(store: viewModel.appStore.preferences)
                }
            }
            .tint(mint)
        }
    }

    private var overviewPage: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 10) {
                HStack {
                    pageTitle("身体电量")
                    Spacer(minLength: 4)
                    Button { selectedFeature = .settings } label: {
                        Image(systemName: "gearshape")
                            .font(.caption.weight(.semibold))
                            .frame(width: 28, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("打开设置")
                    Button(action: viewModel.refresh) {
                        Group {
                            if viewModel.isRefreshingHealth { ProgressView().tint(mint) }
                            else { Image(systemName: "arrow.clockwise").font(.caption.weight(.semibold)) }
                        }
                        .foregroundStyle(mint)
                        .frame(width: 32, height: 32)
                        .background(cardColor, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.isRefreshingHealth)
                    .accessibilityLabel("刷新健康数据")
                    .accessibilityValue(viewModel.isRefreshingHealth ? "读取中" : "")
                }

                if viewModel.hasScore { scoreCard }
                else if viewModel.hasPressure { Text("电量数据待补充").font(.caption2).foregroundStyle(.secondary) }
                else { emptyScoreCard }

                Button { selectedPage = 3 } label: {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(viewModel.hasCurrentRecommendation ? "今日建议" : "通用建议 · 健康数据待补充")
                                .font(.caption2).foregroundStyle(.secondary)
                            Text(viewModel.shortRecommendation)
                                .font(.caption.weight(.medium))
                                .multilineTextAlignment(.leading)
                                .lineLimit(3)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(cardColor, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityHint("查看训练安排与完整建议")

                ActivityHubView(store: viewModel.activities)
                RecoveryHabitsView(store: viewModel.appStore.habits)

                if viewModel.hasPressure { Button { selectedPage = 1 } label: {
                    HStack(spacing: 10) {
                        StressFace(score: viewModel.metrics.stressScore,
                                   isAnimated: selectedPage == 0 && !viewModel.isPressureStale)
                            .frame(width: 38, height: 38)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(viewModel.isPressureStale ? "上次压力变化" : "最近压力变化").font(.caption2).foregroundStyle(.secondary)
                            Text("\(viewModel.metrics.stressScore) · \(stressMood.title)")
                                .font(.caption.weight(.semibold))
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .background(cardColor, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityHint("打开卡通表情与压力详情")
                }

                syncFooter(sampledAt: viewModel.metrics.health?.measuredAt ?? viewModel.pressure?.updatedAt)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 24)
        }
    }

    private var scoreCard: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().stroke(.white.opacity(0.14), lineWidth: 7)
                    Circle()
                        .trim(from: 0, to: CGFloat(min(max(viewModel.snapshot.energyScore, 0), 100)) / 100)
                        .stroke(mint.gradient, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text("\(viewModel.snapshot.energyScore)")
                            .font(.system(size: min(watchEnergyScoreSize, 38), weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text("电量 / 100")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .padding(.horizontal, 6)
                }
                .frame(width: 72, height: 72)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("身体电量 \(viewModel.snapshot.energyScore) 分")

                VStack(alignment: .leading, spacing: 6) {
                    Text(viewModel.isStale ? "上次记录" : viewModel.bodyStatus.state.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("恢复 \(viewModel.explanation(for: .recovery).value)")
                            .font(.caption2.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.85))
                        if viewModel.hasPressure {
                            Button { selectedPage = 1 } label: {
                                Text("\(viewModel.metrics.stressScore) · \(stressMood.title)")
                                    .font(.caption2.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(mint)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Text((viewModel.metrics.health ?? .empty).energyEstimateNote)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(
                colors: [mint.opacity(0.24), mint.opacity(0.10)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(mint.opacity(0.26), lineWidth: 1)
        )
    }

    private var stressPage: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 10) {
                pageTitle(viewModel.isPressureStale ? "上次压力变化" : "压力状态")

                VStack(spacing: 5) {
                    StressFace(score: viewModel.metrics.stressScore,
                               isAnimated: selectedPage == 1 && !viewModel.isPressureStale)
                        .frame(width: 76, height: 76)
                        .accessibilityHidden(true)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(viewModel.metrics.stressScore)")
                            .font(.system(size: min(watchStressScoreSize, 30), weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Text(stressMood.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(stressMood.color)
                    }
                    Text("压力 / 100")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(stressMood.color.opacity(0.10), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(stressMood.color.opacity(0.22), lineWidth: 1)
                )
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("压力估算 \(viewModel.metrics.stressScore) 分，\(stressMood.title)")

                Button("查看压力说明") { selectedMetric = .pressure }
                    .font(.caption2)
                    .buttonStyle(.plain)
                    .foregroundStyle(mint)

                HStack(spacing: 6) {
                    statPill(title: viewModel.pressureHRVTitle, value: viewModel.pressureHRVValue == "—" ? "—" : "\(viewModel.pressureHRVValue) ms")
                    statPill(title: "静息心率", value: viewModel.metrics.health?.missingMetrics.contains(.restingHeartRate) == true ? "—" : "\(Int(viewModel.metrics.restingHeartRateBPM.rounded())) bpm")
                }
                pressureActions
                hourlyStressCard
                stressTrendCard
                syncFooter(sampledAt: viewModel.pressure?.updatedAt)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 24)
        }
    }

    private var emptyScoreCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("暂无可用评分").font(.headline)
            Text(viewModel.statusMessage ?? "评分所需数据尚不完整，请等待新的健康记录。")
                .font(.caption2).foregroundStyle(.secondary)
            Button("刷新", action: viewModel.refresh)
                .disabled(viewModel.isRefreshingHealth)
        }
        .appCard()
    }

    private var emptyPressureCard: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(viewModel.pressureDataStatus.title).font(.headline)
                    Text(viewModel.pressureDataStatus.detail)
                        .font(.caption2).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("查看说明") { selectedMetric = .pressure }
                        .font(.caption2)
                        .foregroundStyle(mint)
                        .buttonStyle(.plain)
                    Button("刷新", action: viewModel.refresh)
                        .disabled(viewModel.isRefreshingHealth)
                }
                .appCard()
                pressureActions
                syncFooter(sampledAt: viewModel.pressure?.updatedAt)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 24)
        }
    }

    private var stressTrendCard: some View {
        let days = HistoryDay.recentWeek(viewModel.pressureHistory)
        let point = days.first { $0.date == selectedHistoryDate } ?? days.last { $0.metrics != nil } ?? days[6]
        return VStack(alignment: .leading, spacing: 8) {
            Text("近 7 天压力").font(.caption.weight(.semibold))
            Text(point.metrics?.stressScore.map { "\($0) 分" } ?? "暂无记录").font(.headline).monospacedDigit()
            Text(AppDateTime.day(point.date)).font(.caption2).foregroundStyle(.secondary)
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(days) { day in
                    Button { selectedHistoryDate = day.date } label: {
                        VStack(spacing: 5) {
                            if let score = day.metrics?.stressScore {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(day.date == point.date ? mint : mint.opacity(0.30))
                                    .frame(height: max(4, CGFloat(score) * 0.56))
                                    .frame(height: 56, alignment: .bottom)
                            } else {
                                Capsule()
                                    .fill(Color.secondary.opacity(0.25))
                                    .frame(width: 8, height: 2)
                                    .frame(height: 56, alignment: .bottom)
                            }
                            Text("\(Calendar.current.component(.day, from: day.date))")
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(day.date == point.date ? mint : .secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .appCard()
    }

    private var hourlyStressCard: some View {
        let today = viewModel.hourlyStress.filter { Calendar.current.isDateInToday($0.hour) }
        let scores = Dictionary(today.map { (Calendar.current.component(.hour, from: $0.hour), $0.score) }, uniquingKeysWith: { _, latest in latest })
        let estimatedHours = Set(today.filter { $0.heartRateEstimated == true }.map { Calendar.current.component(.hour, from: $0.hour) })
        let selected = today.isEmpty ? nil : selectedStressHour ?? today.last.map { Calendar.current.component(.hour, from: $0.hour) }
        return VStack(alignment: .leading, spacing: 8) {
            Label("今日逐小时压力", systemImage: "chart.bar.xaxis")
                .font(.caption.weight(.semibold))
            Text(selected.map { hour in scores[hour].map { "\(hour):00  \($0) 分" } ?? "\(hour):00 无采样" } ?? "今天暂无逐小时压力记录")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
            if !today.isEmpty {
                GeometryReader { geometry in
                    let slotWidth = geometry.size.width / 24
                    let barWidth = max(2.5, slotWidth * 0.62)
                    ZStack(alignment: .bottom) {
                        Rectangle().fill(.white.opacity(0.12)).frame(height: 1)
                        HStack(alignment: .bottom, spacing: 0) {
                            ForEach(0..<24, id: \.self) { hour in
                                let isSelected = hour == selected
                                let isEstimated = estimatedHours.contains(hour)
                                Button { selectedStressHour = hour } label: {
                                    Group {
                                        if let score = scores[hour] {
                                            let barHeight = max(3, CGFloat(min(max(score, 0), 100)) * 0.48)
                                            RoundedRectangle(cornerRadius: 1.5)
                                                .fill(isSelected ? mint : mint.opacity(0.55))
                                                .frame(width: barWidth, height: barHeight)
                                        } else {
                                            Color.clear.frame(width: barWidth, height: 1)
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 50, alignment: .bottom)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(hour) 点到 \(hour + 1) 点，" + (scores[hour].map { "压力 \($0) 分" + (isEstimated ? "，估算值" : "，HRV 实测") } ?? "无采样"))
                            }
                        }
                    }
                }
                .frame(height: 50)
                HStack(spacing: 0) {
                    Text("00")
                    Spacer()
                    Text("06")
                    Spacer()
                    Text("12")
                    Spacer()
                    Text("18")
                    Spacer()
                    Text("24")
                }
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            }
        }
        .padding(10)
        .background(cardColor, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var metricsPage: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                pageTitle("健康指标")
                Button { selectedFeature = .insights } label: {
                    Label("查看趋势与睡眠详情", systemImage: "chart.xyaxis.line")
                        .font(.caption)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: dynamicTypeSize.isAccessibilitySize ? 1 : 2),
                    spacing: 6
                ) {
                    ForEach(viewModel.metricCards) { card in
                        metricTile(card)
                    }
                }
                syncFooter(sampledAt: viewModel.metrics.health?.measuredAt)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 24)
        }
    }

    private var workoutPage: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                pageTitle("训练安排")
                if !viewModel.hasCurrentRecommendation {
                    Text("通用建议 · 健康数据待补充")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "figure.run")
                        .font(.title3).foregroundStyle(mint)
                    Text(viewModel.recommendationTitle)
                        .font(.headline)
                    Text(viewModel.displayedWorkoutRecommendation.summary)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .appCard()

                HStack(spacing: 6) {
                    statPill(title: "时长", value: viewModel.recommendationDurationText)
                    statPill(title: "强度", value: viewModel.recommendationIntensityText)
                }

                WatchWorkoutTimingEntry(store: viewModel.activities,
                                        recommendation: viewModel.displayedWorkoutRecommendation)
                Button { selectedFeature = .history } label: {
                    Label("查看活动记录", systemImage: "clock.arrow.circlepath")
                        .font(.caption)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)

                Text(viewModel.displayedWorkoutRecommendation.purposeText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .appCard()

                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(viewModel.displayedWorkoutRecommendation.steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(index + 1)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(mint)
                                .frame(width: 20, height: 20)
                                .background(mint.opacity(0.14), in: Circle())
                            Text(step)
                                .font(.caption2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .appCard()

                Text(viewModel.displayedWorkoutRecommendation.cautionText)
                    .font(.caption2).foregroundStyle(.secondary)
                syncFooter(sampledAt: viewModel.metrics.health?.measuredAt)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 24)
        }
    }

    private var stressMood: StressMood {
        StressMood(score: viewModel.metrics.stressScore)
    }

    private func pageTitle(_ title: String) -> some View {
        HStack(spacing: 4) {
            Text(title).font(.headline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 4)
    }

    private func syncFooter(sampledAt: Date?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("采集时间").font(.caption2.weight(.semibold))
            if let sampledAt {
                Text(AppDateTime.timestamp(sampledAt)).monospacedDigit()
            } else { Text("暂无采集记录") }
            if viewModel.isRefreshingHealth { Text("正在读取手表健康数据…") }
            else if let note = viewModel.localRefreshNote { Text(note) }
            Text(viewModel.phoneSyncNote ?? viewModel.connectionNote)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    private var syncLabel: String {
        switch viewModel.syncBadge {
        case .waiting: return "等待健康数据"
        case .connected: return "已连接·待数据"
        case .active: return "数据已更新"
        case .error: return "同步失败"
        }
    }

    private var pressureActions: some View {
        VStack(spacing: 8) {
            Button { selectedFeature = .breathing } label: {
                Label("舒缓呼吸", systemImage: "wind")
                    .font(.caption)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button { selectedFeature = .feeling } label: {
                Label("记录感受", systemImage: "face.smiling")
                    .font(.caption)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(.bordered)
    }

    private func statPill(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            Text(value).font(.caption2.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
        }
        .appCard(padding: 8, cornerRadius: 14)
    }

    private func metricTile(_ card: WatchMetricCard) -> some View {
        let metric: HealthInsightMetric = ["hrv": .hrv, "resting": .restingHeartRate, "sleep": .sleep,
            "currentHeartRate": .heartRate, "activity": .activeEnergy, "stress": .pressure][card.id] ?? .recovery
        let explanation = viewModel.explanation(for: metric)
        return Button { selectedMetric = metric } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: card.symbol)
                        .font(.caption).foregroundStyle(mint)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Text(explanation.title).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(explanation.value)
                        .font(.system(.title3, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                    Text(explanation.unit).font(.caption2).foregroundStyle(.secondary).minimumScaleFactor(0.75)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                Text(explanation.statusTitle)
                    .font(.caption2).foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .appCard(padding: 8)
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("查看指标解释与采样时间")
    }

}

private enum WatchFeature: String, Identifiable {
    case breathing, feeling, insights, history, settings
    var id: String { rawValue }
}

private struct WatchWorkoutTimingEntry: View {
    @ObservedObject var store: ActivityStore
    let recommendation: WorkoutRecommendation
    @State private var capturedRecommendation: WorkoutRecommendation?
    @State private var showingSession = false

    var body: some View {
        Button {
            capturedRecommendation = recommendation
            showingSession = true
        } label: {
            Text(store.active == nil ? "开始计时" : "继续当前计时")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .fullScreenCover(isPresented: $showingSession) {
            ActivitySessionView(store: store, recommendation: capturedRecommendation)
        }
    }
}

struct WatchContentView_Previews: PreviewProvider {
    static var previews: some View {
        WatchContentView()
            .environmentObject(WatchEnergyViewModel())
    }
}
