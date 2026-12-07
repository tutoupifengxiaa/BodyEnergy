import Foundation
import SwiftUI

struct HealthMetricDetailView: View {
    let explanation: HealthMetricExplanation
    var activities: ActivityStore? = nil
    var isPressure = false
    var refreshedAt: Date? = nil
    var synchronizedAt: Date? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var isShowingBreathing = false
    @State private var isShowingCheckIn = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                readingCard
                if isPressure, activities != nil { pressureActions }
                if let comparison = explanation.comparison {
                    textCard("个人参考值", text: comparison)
                }
                textCard("指标说明", text: explanation.explanation)
                textCard("对电量与恢复的影响", text: explanation.influence)
                sampleCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(explanation.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("关闭") { dismiss() }
            }
        }
        .sheet(isPresented: $isShowingBreathing) {
            if let activities { ActivitySessionView(store: activities) }
        }
        .sheet(isPresented: $isShowingCheckIn) {
            if let activities { FeelingCheckInView(store: activities) }
        }
    }

    private var readingCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            if isPressure, let score = Int(explanation.value) {
                StressFace(score: score, isAnimated: !explanation.isStale)
                    .frame(width: 84, height: 84)
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
            }
            Text("指标值")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(explanation.value)
                    .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                Text(explanation.unit)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Text(explanation.statusTitle)
                .font(.caption.weight(.medium))
                .foregroundStyle(explanation.isStale ? Color.orange : Color.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    (explanation.isStale ? Color.orange : Color.secondary).opacity(0.12),
                    in: Capsule()
                )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(cardBackground)
    }

    private var sampleCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("采集时间", systemImage: "clock")
                .font(.headline)
            if let sampledAt = explanation.sampledAt {
                Text(AppDateTime.timestamp(sampledAt))
                    .font(.subheadline)
                    .monospacedDigit()
            } else {
                Text("暂无实际采样记录")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let sourceTitle = explanation.sourceTitle {
                Text(sourceTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("采集时间来自该指标的实际健康记录。")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(cardBackground)
    }

    private var pressureActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("此刻可以做什么").font(.headline)
            Button { isShowingBreathing = true } label: {
                Label("呼吸 \(activities?.preferences.settings.breathingMinutes ?? 1) 分钟", systemImage: "wind")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button { isShowingCheckIn = true } label: {
                Label("记录感受", systemImage: "face.smiling")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(.bordered)
        .padding(16)
        .background(cardBackground)
    }

    private func textCard(_ title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
            Text(text)
                .font(.body)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(cardBackground)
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
