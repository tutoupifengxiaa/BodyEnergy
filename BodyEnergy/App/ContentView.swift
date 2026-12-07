import Foundation
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: AppStore
    @State private var isShowingRecommendationDetail = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .largeTitle) private var heroScoreSize: CGFloat = 48
    @State private var selectedHistoryDate: Date?
    @State private var selectedBatteryDate: Date?
    @State private var selectedStressHour: Int?
    @State private var selectedMetric: HealthInsightMetric?
    @State private var isShowingTrainingSession = false
    @State private var isShowingBreathing = false
    @State private var isShowingCheckIn = false
    @State private var isShowingPreferences = false
    @State private var isShowingInsights = false
    @State private var isShowingHistory = false
    @State private var isShowingSettings = false

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.setLocalizedDateFormatFromTemplate("M月d日 EEEE")
        return formatter
    }()

    private var energyScore: Int {
        bounded(store.snapshot.energyScore, to: 0 ... 100)
    }

    private var recoveryScore: Int {
        bounded(store.snapshot.recoveryScore, to: 0 ... 100)
    }

    private var pressureDataStatus: PressureDataStatus {
        PressureDataStatus(health: store.health, pressure: store.pressure)
    }

    private var energyProgress: CGFloat {
        store.hasScore ? CGFloat(energyScore) / 100 : 0
    }

    private var bodyStatus: BodyStatusDescriptor {
        store.bodyStatusDescriptor
    }

    private var accent: Color {
        let theme = store.preferences.settings.theme
        return theme == .forest && colorScheme == .light
            ? Color(red: 0.10, green: 0.46, blue: 0.38) : theme.tint
    }

    private var homeContent: some View {
        VStack(spacing: 0) {
            topHeader

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 14) {
                        heroCard
                            .id("energy")
                        ForEach(store.preferences.settings.homeCards.filter {
                            !store.preferences.settings.hiddenCards.contains($0)
                        }, id: \.self) { card in
                            homeCard(card)
                        }
                        Button {
                            isShowingHistory = true
                        } label: {
                            HStack {
                                Label("活动与感受历史", systemImage: "clock.arrow.circlepath")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .background(cardBackground)
                        }
                        .buttonStyle(.plain)
                        dataTimeSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 28)
                }
                .scrollIndicators(.hidden)
                .refreshable { await store.refreshHealthData() }
                .onOpenURL { url in
                    guard url.scheme == "bodyenergy", let target = url.host, ["energy", "stress"].contains(target) else { return }
                    if target == "stress", store.preferences.settings.hiddenCards.contains(.hourlyStress) {
                        selectedMetric = .pressure
                    } else {
                        withAnimation { proxy.scrollTo(target, anchor: .top) }
                    }
                }
            }
        }
    }

    var body: some View {
        homeContent
        .background {
            Color(.systemGroupedBackground)
                .overlay(store.preferences.settings.theme.background)
                .ignoresSafeArea()
        }
        .tint(accent)
        .sheet(item: $selectedMetric) { metric in
            NavigationStack {
                if metric == .sleep {
                    SleepDetailView(health: store.health, plan: store.sleepPlan)
                } else {
                    HealthMetricDetailView(explanation: metricExplanation(for: metric),
                                           activities: store.activities, isPressure: metric == .pressure,
                                           refreshedAt: store.lastRefreshAt)
                }
            }
            .tint(accent)
        }
        .sheet(isPresented: $isShowingTrainingSession) {
            ActivitySessionView(store: store.activities, recommendation: store.displayedWorkoutRecommendation)
                .tint(accent)
        }
        .sheet(isPresented: $isShowingBreathing) {
            ActivitySessionView(store: store.activities).tint(accent)
        }
        .sheet(isPresented: $isShowingCheckIn) {
            FeelingCheckInView(store: store.activities).tint(accent)
        }
        .sheet(isPresented: $isShowingPreferences) {
            TrainingPreferencesView(store: store.preferences).tint(accent)
        }
        .sheet(isPresented: $isShowingInsights) {
            InsightsView(appStore: store).tint(accent)
        }
        .sheet(isPresented: $isShowingHistory) {
            ActivityHistoryView(store: store.activities).tint(accent)
        }
        .sheet(isPresented: $isShowingSettings) {
            AppSettingsView(store: store.preferences).tint(accent)
        }
        .fullScreenCover(isPresented: $isShowingRecommendationDetail) {
            NavigationStack {
                RecommendationDetailView(recommendation: store.displayedWorkoutRecommendation,
                                         activities: store.activities, preferences: store.preferences)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("关闭") { isShowingRecommendationDetail = false }
                        }
                    }
            }
            .tint(accent)
        }
    }

    @ViewBuilder
    private func homeCard(_ card: HomeCard) -> some View {
        switch card {
        case .recommendation: recommendationCard
        case .actions: ActivityHubView(store: store.activities)
        case .habits: RecoveryHabitsView(store: store.habits)
        case .dataState: systemStateCard
        case .hourlyStress: hourlyStressCard
        case .metrics: metricsSection
        case .battery: batteryInsightsCard
        case .stressTrend: stressInsightsCard
        }
    }

    private var dataTimeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("采集时间", systemImage: "clock").font(.headline)
            if let date = store.health.measuredAt {
                Text(AppDateTime.timestamp(date))
            } else {
                Text("暂无健康采样记录")
            }
            Text("来自最近健康采样，各项指标可能来自不同记录。")
                .font(.caption2)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(cardBackground)
    }

    private var topHeader: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.dayFormatter.string(from: .now))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("身体电量")
                    .font(.title2.bold())
            }
            Spacer()
            Button {
                Task { await store.refreshHealthData() }
            } label: {
                Group {
                    if store.isLoadingHealth {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.body.weight(.semibold))
                    }
                }
                .frame(width: 40, height: 40)
                .background(Color(.secondarySystemGroupedBackground), in: Circle())
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
            }
            .disabled(store.isLoadingHealth)
            .accessibilityLabel("刷新健康数据")
            Button {
                isShowingSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.body.weight(.semibold))
                    .frame(width: 40, height: 40)
                    .background(Color(.secondarySystemGroupedBackground), in: Circle())
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
            }
            .accessibilityLabel("设置首页、主题和提醒")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private var heroCard: some View {
        let themeTint = store.preferences.settings.theme.tint
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("今日电量", systemImage: "bolt.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.92))
                Spacer()
                Text(store.hasScore ? bodyStatus.state.title : "暂无评分")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.white.opacity(0.14), in: Capsule())
            }

            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 18) {
                        scoreRing
                        heroDetails
                    }
                } else {
                    HStack(alignment: .center, spacing: 18) {
                        scoreRing
                        heroDetails
                    }
                }
            }
            .frame(maxWidth: .infinity)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Circle().fill(themeTint).frame(width: 6, height: 6)
                    Text(store.isLoadingHealth ? "读取中" : store.dataStatusTitle)
                    Spacer()
                }
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.78))

                if store.hasScore {
                    Text(store.health.energyEstimateNote)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.68))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Rectangle().fill(.white.opacity(0.12)).frame(height: 1)

            Button {
                isShowingInsights = true
            } label: {
                HStack {
                    Label("电量时间线 · 趋势与周报", systemImage: "chart.xyaxis.line")
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.7))
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(18)
        .foregroundStyle(.white)
        .background {
            ZStack {
                Color(red: 0.08, green: 0.10, blue: 0.12)
                LinearGradient(
                    colors: [themeTint.opacity(0.28), themeTint.opacity(0.08)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(themeTint.opacity(0.24), lineWidth: 1)
        )
    }

    private var scoreRing: some View {
        let themeTint = store.preferences.settings.theme.tint
        return ZStack {
            Circle().stroke(.white.opacity(0.12), lineWidth: 11)
            Circle()
                .trim(from: 0, to: energyProgress)
                .stroke(themeTint.gradient, style: StrokeStyle(lineWidth: 11, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut(duration: 0.4), value: energyProgress)
            VStack(spacing: 2) {
                Text(store.hasScore ? "\(energyScore)" : "—")
                    .font(.system(size: min(heroScoreSize, 60), weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("电量 / 100")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.76))
            }
            .padding(.horizontal, 12)
        }
        .frame(width: 138, height: 138)
        .padding(4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(store.hasScore ? "身体电量，\(energyScore) 分，\(bodyStatus.state.title)" : "身体电量暂无评分")
    }

    private var heroDetails: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                selectedMetric = .recovery
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Text("晨间恢复")
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.76))
                    Text(store.recoveryScoreForDisplay.map(String.init) ?? "—")
                        .font(.system(.title, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("查看恢复分数说明")

            Rectangle().fill(.white.opacity(0.14)).frame(height: 1)

            Button {
                selectedMetric = .pressure
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Text(store.hasPressure && store.isPressureStale ? "上次压力变化" : "最近压力变化")
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.76))

                    if let pressure = store.pressure {
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("\(pressure.score)")
                                    .font(.system(.title, design: .rounded, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(.white)
                                Text(pressure.levelTitle)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.white.opacity(0.92))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(.white.opacity(0.14), in: Capsule())
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(pressure.score)")
                                    .font(.system(.title, design: .rounded, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(.white)
                                Text(pressure.levelTitle)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.white.opacity(0.92))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(.white.opacity(0.14), in: Capsule())
                            }
                        }
                    } else {
                        Text(pressureDataStatus.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white.opacity(0.88))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("查看压力指标说明")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var systemStateCard: some View {
        if !store.hasPressure || store.isPressureStale || store.healthErrorMessage != nil {
            let status = pressureDataStatus
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(accent)
                    Text("数据状态")
                        .font(.headline)
                    Spacer()
                    if store.isLoadingHealth { ProgressView().controlSize(.small) }
                }
                Text(status.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                Text(status.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let message = store.healthErrorMessage {
                    Divider()
                    Label(message, systemImage: "clock.badge.questionmark")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(accent.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(accent.opacity(0.18), lineWidth: 1)
                    )
            )
        }
    }

    private var metricsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("健康指标", systemImage: "heart")
                .font(.headline)
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: dynamicTypeSize.isAccessibilitySize ? 1 : 2),
                spacing: 12
            ) {
                metricTile(.sleep, icon: "moon.zzz.fill", tint: .indigo)
                metricTile(.hrv, icon: "waveform.path.ecg", tint: accent)
                metricTile(.restingHeartRate, icon: "heart.fill", tint: .pink)
                metricTile(.heartRate, icon: "heart", tint: .pink)
                metricTile(.activeEnergy, icon: "flame.fill", tint: .orange)
                metricTile(.pressure, icon: "waveform.path", tint: accent)
            }
        }
    }

    private var batteryInsightsCard: some View {
        let days = HistoryDay.recentWeek(store.batteryHistory)
        let selected = days.first { $0.date == selectedBatteryDate } ?? days.last { $0.metrics != nil } ?? days[6]
        return VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label("电量变化", systemImage: "bolt.heart")
                    .font(.headline)
                Spacer()
                if let change = store.batteryChange, !store.isScoreStale {
                    Text(change > 0 ? "+\(change)" : "\(change)")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(change > 0 ? accent : .secondary)
                }
                Button("详情") { isShowingInsights = true }
                    .font(.caption.weight(.medium))
            }
            chartSummary(score: selected.metrics?.energyScore,
                         detail: AppDateTime.day(selected.date), tint: accent)
            HomeScoreBarChart(
                values: days.enumerated().map { index, day in
                    HomeScoreBarChart.Value(id: index, score: day.metrics?.energyScore,
                        label: "\(Calendar.current.component(.day, from: day.date))", tint: accent,
                        accessibilityLabel: AppDateTime.day(day.date) +
                            (day.metrics.map { "，电量 \($0.energyScore) 分" } ?? "，暂无记录"))
                },
                selectedID: days.firstIndex { $0.date == selected.date }
            ) { selectedBatteryDate = days[$0].date }
            Text("近 7 天 · 每日最后一次有效记录")
                .font(.caption2)
                .foregroundStyle(.secondary)
            if let comparison = metricExplanation(for: .hrv).comparison {
                Text(comparison)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("SDNN 个人参考记录还不够")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let comparison = metricExplanation(for: .restingHeartRate).comparison {
                Text(comparison)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(cardBackground)
    }

    private func metricTile(_ metric: HealthInsightMetric, icon: String, tint: Color) -> some View {
        let explanation = metricExplanation(for: metric)
        return Button {
            selectedMetric = metric
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: icon).foregroundStyle(tint)
                    Text(explanation.title).foregroundStyle(.secondary)
                    Spacer(minLength: 2)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .font(.caption.weight(.medium))
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(explanation.value)
                        .font(.system(.title2, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                    Text(explanation.unit).font(.caption).foregroundStyle(.secondary)
                }
                Text(explanation.statusTitle)
                    .font(.caption2)
                    .foregroundStyle(explanation.isStale ? Color.orange : Color.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: 92, alignment: .topLeading)
            .padding(14)
            .background(cardBackground)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("查看指标说明、个人参考值和记录时间")
    }

    private func metricExplanation(for metric: HealthInsightMetric) -> HealthMetricExplanation {
        HealthMetricExplanation(metric: metric, health: store.health, pressure: store.pressure,
                                recoveryScore: store.hasScore ? recoveryScore : nil,
                                recoveryUpdatedAt: store.hasScore ? store.snapshot.updatedAt : nil,
                                recoveryIsStale: store.isScoreStale)
    }

    private var hourlyStressCard: some View {
        let today = store.hourlyStress.filter { Calendar.current.isDateInToday($0.hour) }
        let scores = Dictionary(today.map { (Calendar.current.component(.hour, from: $0.hour), $0.score) }, uniquingKeysWith: { _, latest in latest })
        let estimatedHours = Set(today.filter { $0.heartRateEstimated == true }.map { Calendar.current.component(.hour, from: $0.hour) })
        let selected = today.isEmpty ? nil : selectedStressHour ?? today.last.map { Calendar.current.component(.hour, from: $0.hour) }
        return VStack(alignment: .leading, spacing: 14) {
            Label("今日逐小时压力", systemImage: "chart.bar.xaxis")
                .font(.headline)

            if today.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    if !store.hasPressure || store.isPressureStale {
                        Text(pressureDataStatus.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                        Text(pressureDataStatus.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("今天暂无逐小时压力记录")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                if let selected, let score = scores[selected] {
                    chartSummary(score: score,
                                 detail: String(format: "%02d:00–%02d:00", selected, selected + 1)
                                    + (estimatedHours.contains(selected) ? " · 估算值" : ""),
                                 tint: pressureChartTint(score), status: StressAnalyzer().level(for: score).title)
                } else if let selected {
                    chartSummary(score: nil,
                                 detail: String(format: "%02d:00–%02d:00 · 无采样", selected, selected + 1),
                                 tint: accent)
                }
                HomeScoreBarChart(
                    values: (0..<24).map { hour in
                        let isEstimated = estimatedHours.contains(hour)
                        return HomeScoreBarChart.Value(id: hour, score: scores[hour], label: "",
                            tint: accent,
                            accessibilityLabel: "\(hour) 点到 \(hour + 1) 点，" +
                                (scores[hour].map { "压力 \($0) 分" + (isEstimated ? "，估算值" : "，HRV 实测") } ?? "无采样"))
                    }, selectedID: selected, isHourly: true
                ) { selectedStressHour = $0 }
                HStack(alignment: .top, spacing: 6) {
                    HStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(accent)
                            .frame(width: 7, height: 7)
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(accent.opacity(0.20))
                            .overlay(
                                RoundedRectangle(cornerRadius: 2, style: .continuous)
                                    .strokeBorder(accent.opacity(0.75), style: StrokeStyle(lineWidth: 1, dash: [2, 1.5]))
                            )
                            .frame(width: 7, height: 7)
                    }
                    .padding(.top, 3)
                    .accessibilityHidden(true)
                    Text("\(today.filter { $0.heartRateEstimated != true }.count) 个小时有 HRV 实测 · 其余为估算（清醒按心率，睡眠沿用上次）")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            pressureActions
        }
        .padding(16)
        .background(cardBackground)
        .id("stress")
    }

    private var stressInsightsCard: some View {
        let days = HistoryDay.recentWeek(store.pressureHistory)
        let selected = days.first { $0.date == selectedHistoryDate } ?? days.last { $0.metrics?.stressScore != nil } ?? days[6]
        let values = days.compactMap { $0.metrics?.stressScore }
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("近 7 天压力", systemImage: "chart.xyaxis.line")
                    .font(.headline)
                Spacer()
                Button("趋势") { isShowingInsights = true }
                    .font(.caption.weight(.medium))
            }
            chartSummary(score: selected.metrics?.stressScore, detail: AppDateTime.day(selected.date),
                         tint: selected.metrics?.stressScore.map(pressureChartTint) ?? accent,
                         status: selected.metrics?.stressScore.map { StressAnalyzer().level(for: $0).title })
            HomeScoreBarChart(
                values: days.enumerated().map { index, day in
                    HomeScoreBarChart.Value(id: index, score: day.metrics?.stressScore,
                        label: "\(Calendar.current.component(.day, from: day.date))",
                        tint: accent,
                        accessibilityLabel: AppDateTime.day(day.date) +
                            (day.metrics?.stressScore.map { "，压力 \($0) 分" } ?? "，暂无记录"))
                }, selectedID: days.firstIndex { $0.date == selected.date }
            ) { selectedHistoryDate = days[$0].date }
            Text("每日最后记录 · 缺少记录的日期留空")
                .font(.caption2)
                .foregroundStyle(.secondary)
            if values.isEmpty {
                Text("首次有效读取后开始记录，缺失日期留空。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Divider()
                HStack {
                    detailChip(title: "均值", value: "\(values.reduce(0, +) / values.count)")
                    detailChip(title: "最高", value: "\(values.max() ?? 0)")
                    detailChip(title: "最低", value: "\(values.min() ?? 0)")
                }
            }
            if let measurement = store.health.pressureMeasurement, let trend = measurement.trend {
                Divider()
                HStack {
                    detailChip(title: "近 7 天 \(measurement.metric.title)", value: "\(Int(trend.recentMedianMS.rounded())) ms")
                    detailChip(title: "此前 53 天 \(measurement.metric.title)", value: "\(Int(trend.referenceMedianMS.rounded())) ms")
                }
            }
        }
        .padding(16)
        .background(cardBackground)
    }

    private var recommendationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("今日建议", systemImage: "figure.run")
                    .font(.headline)
                Spacer()
                Button("偏好") { isShowingPreferences = true }
                    .font(.caption.weight(.medium))
            }
            if !store.hasCurrentRecommendation {
                Text("通用建议 · 健康数据待补充")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Label(store.displayedWorkoutRecommendation.title, systemImage: "figure.run")
                .font(.subheadline.weight(.medium))
            Text(store.displayedWorkoutRecommendation.summary.components(separatedBy: "。").first ?? store.displayedWorkoutRecommendation.summary)
                .font(.subheadline).foregroundStyle(.secondary)
            HStack {
                detailChip(title: "时长", value: store.displayedWorkoutRecommendation.durationText)
                detailChip(title: "强度", value: store.displayedWorkoutRecommendation.intensityText)
            }
            HStack(spacing: 12) {
                Button {
                    if store.activities.active == nil {
                        store.activities.startWorkout(store.displayedWorkoutRecommendation)
                    }
                    isShowingTrainingSession = true
                } label: {
                    Label(store.activities.active == nil ? "开始活动" : "继续计时", systemImage: "timer")
                }
                .buttonStyle(.borderedProminent)
                Button("查看步骤") { isShowingRecommendationDetail = true }
                    .buttonStyle(.bordered)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
    }

    private var pressureActions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                Button { isShowingBreathing = true } label: {
                    Label("呼吸 \(store.preferences.settings.breathingMinutes) 分钟", systemImage: "wind")
                }
                Button { isShowingCheckIn = true } label: {
                    Label("记录感受", systemImage: "face.smiling")
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Button { isShowingBreathing = true } label: {
                    Label("呼吸 \(store.preferences.settings.breathingMinutes) 分钟", systemImage: "wind")
                }
                Button { isShowingCheckIn = true } label: {
                    Label("记录感受", systemImage: "face.smiling")
                }
            }
        }
        .font(.caption.weight(.medium))
        .buttonStyle(.bordered)
    }

    private func detailChip(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.subheadline.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func chartSummary(score: Int?, detail: String, tint: Color, status: String? = nil) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return VStack(alignment: .leading, spacing: 6) {
            layout {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(score.map(String.init) ?? "—")
                        .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                    Text(score == nil ? "暂无记录" : "/ 100")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let status {
                    Text(status)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(tint)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(tint.opacity(0.10), in: Capsule())
                }
            }
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private func pressureChartTint(_ score: Int) -> Color {
        switch StressAnalyzer().level(for: score) {
        case .low, .moderate: return accent
        case .elevated: return .orange
        case .high: return .red
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title).font(.headline)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(Color(.secondarySystemGroupedBackground))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
            )
    }

}

private struct HomeScoreBarChart: View {
    struct Value: Identifiable {
        let id: Int
        let score: Int?
        let label: String
        let tint: Color
        let accessibilityLabel: String
    }

    let values: [Value]
    let selectedID: Int?
    var isHourly = false
    let onSelect: (Int) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var plotHeight: CGFloat { dynamicTypeSize.isAccessibilitySize ? 160 : 140 }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .trailing, spacing: 0) {
                Text("100")
                Spacer(minLength: 0)
                Text("50")
                Spacer(minLength: 0)
                Text("0")
            }
            .font(.caption2)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .frame(height: plotHeight)
            .accessibilityHidden(true)

            VStack(spacing: 8) {
                GeometryReader { geometry in
                    ZStack(alignment: .bottom) {
                        Path { path in
                            for fraction in [0.0, 0.5, 1.0] {
                                let y = geometry.size.height * fraction
                                path.move(to: CGPoint(x: 0, y: y))
                                path.addLine(to: CGPoint(x: geometry.size.width, y: y))
                            }
                        }
                        .stroke(Color.secondary.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                        .accessibilityHidden(true)

                        HStack(alignment: .bottom, spacing: 0) {
                            ForEach(values) { value in
                                bar(value, width: geometry.size.width / CGFloat(max(1, values.count)))
                            }
                        }
                    }
                }
                .frame(height: plotHeight)
                axis
            }
        }
    }

    private func bar(_ value: Value, width: CGFloat) -> some View {
        let isSelected = value.id == selectedID
        let barWidth = min(isHourly ? 8 : 24, max(4, width * 0.6))
        let radius: CGFloat = isHourly ? 3 : 6
        return Button { onSelect(value.id) } label: {
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: isHourly ? 5 : 9, style: .continuous)
                    .fill(value.tint.opacity(isSelected ? 0.14 : 0))
                    .overlay(
                        RoundedRectangle(cornerRadius: isHourly ? 5 : 9, style: .continuous)
                            .strokeBorder(value.tint.opacity(isSelected ? 0.35 : 0), lineWidth: 1)
                    )
                    .padding(.horizontal, isHourly ? 0.5 : 3)
                if let score = value.score {
                    // Every bar leaves room for the selection dot, so heights stay comparable.
                    let dotSpace: CGFloat = isHourly ? 7 : 9
                    let barHeight = max(4, (plotHeight - dotSpace) * CGFloat(bounded(score, to: 0...100)) / 100)
                    VStack(spacing: 3) {
                        if isSelected {
                            Circle()
                                .fill(value.tint)
                                .frame(width: isHourly ? 4 : 6, height: isHourly ? 4 : 6)
                        }
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(LinearGradient(
                                colors: [
                                    value.tint.opacity(isSelected ? 1.0 : 0.78),
                                    value.tint.opacity(isSelected ? 0.62 : 0.32)
                                ],
                                startPoint: .top, endPoint: .bottom))
                            .frame(width: barWidth, height: barHeight)
                    }
                } else {
                    Capsule()
                        .fill(Color.secondary.opacity(isSelected ? 0.45 : 0.18))
                        .frame(width: max(3, barWidth * 0.55), height: 2)
                        .padding(.bottom, 2)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: plotHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(value.accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint("选择并查看该时段数值")
    }

    @ViewBuilder
    private var axis: some View {
        if isHourly {
            HStack(spacing: 0) {
                Text("00")
                Spacer(minLength: 0)
                Text("06")
                Spacer(minLength: 0)
                Text("12")
                Spacer(minLength: 0)
                Text("18")
                Spacer(minLength: 0)
                Text("24")
            }
            .font(.caption2.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        } else {
            HStack(spacing: 0) {
                ForEach(values) { value in
                    Text(value.label)
                        .font(.caption2.weight(value.id == selectedID ? .semibold : .regular))
                        .monospacedDigit()
                        .foregroundStyle(value.id == selectedID ? value.tint : Color.secondary)
                        .padding(.vertical, 3)
                        .frame(maxWidth: .infinity)
                        .background(value.tint.opacity(value.id == selectedID ? 0.14 : 0), in: Capsule())
                }
            }
            .accessibilityHidden(true)
        }
    }
}

private func bounded(_ value: Int, to range: ClosedRange<Int>) -> Int {
    Swift.min(Swift.max(value, range.lowerBound), range.upperBound)
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
            .environmentObject(AppStore(watchSyncPublisher: NoopWatchSyncPublisher()))
    }
}
