import SwiftUI

struct NightlyVitalsView: View {
    let vitals: NightlyVitals?
    @State private var showsEvidence = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("夜间身体指标", systemImage: "moon.stars").font(.headline)
            if let vitals, vitals.isFresh(at: .now) {
                Text("本次睡眠结束于 \(AppDateTime.timestamp(vitals.sleepEnd))")
                    .font(.caption).foregroundStyle(.secondary)
                metric("呼吸频率", summary: vitals.respiratoryRate, unit: "次/分")
                Divider()
                metric("睡眠腕温", summary: vitals.wristTemperature, unit: "°C")
                Text("呼吸频率取本次睡眠记录的中位数。腕温是手腕皮肤温度，不是核心体温。")
                    .font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("等待睡眠和夜间数据更新")
                    .font(.subheadline)
                if let vitals, vitals.isValid {
                    Text("上次记录对应 \(AppDateTime.timestamp(vitals.sleepEnd)) 结束的睡眠，记录已过期。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Text("用于查看睡眠期间的变化，不影响电量和压力评分。没有数据时，无法判断这些指标。")
                .font(.caption).foregroundStyle(.secondary)
            Button {
                showsEvidence.toggle()
            } label: {
                Label("数据说明", systemImage: showsEvidence ? "chevron.up" : "chevron.down")
            }
            .buttonStyle(.plain).font(.caption)
            .accessibilityValue(showsEvidence ? "已展开" : "已收起")
            if showsEvidence {
                VStack(alignment: .leading, spacing: 8) {
                    Text("需要支持的设备、睡眠记录和读取权限。呼吸频率可随身体状态变化；腕温也会受环境、月经周期和作息影响。这些变化暂不用于判断疲劳程度。")
                        .font(.caption2).foregroundStyle(.secondary)
                    Text("参考值来自你过去的夜间记录，可能与 Apple 健康显示的腕温参考值不同。")
                        .font(.caption2).foregroundStyle(.secondary)
                    Link("呼吸频率参考研究", destination: URL(string: "https://pubmed.ncbi.nlm.nih.gov/34526602/")!)
                    Link("Apple 睡眠腕温说明", destination: URL(string: "https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/applesleepingwristtemperature")!)
                }.font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20))
    }

    @ViewBuilder
    private func metric(_ title: String, summary: NightlyVitalSummary?, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.weight(.semibold))
            if let summary {
                Text("\(summary.value.formatted(.number.precision(.fractionLength(1)))) \(unit)")
                    .font(.title3).monospacedDigit()
                if let baseline = summary.baselineValue {
                    let difference = summary.value - baseline
                    let delta = difference.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always()))
                    Text("较个人参考值 \(delta) \(unit)")
                        .font(.caption).monospacedDigit()
                    Text("参考值 \(baseline.formatted(.number.precision(.fractionLength(1)))) \(unit) · 近 28 天有 \(summary.baselineNightCount) 天记录")
                        .font(.caption2).foregroundStyle(.secondary)
                } else {
                    Text("还在了解你的平时水平：已记录 \(summary.baselineNightCount) / 7 天")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("本次有 \(summary.sampleCount) 条记录，不代表整夜都有测量。")
                    .font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("本次睡眠暂无可用数据")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
