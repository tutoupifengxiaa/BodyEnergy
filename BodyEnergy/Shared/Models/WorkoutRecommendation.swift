import Foundation

struct WorkoutRecommendation: Codable, Equatable, Sendable {
    var title: String
    var summary: String
    var durationText: String
    var intensityText: String
    var purposeText: String
    var cautionText: String
    var steps: [String]
    var activityType: TrainingActivity? = nil
    var targetMinutes: Int? = nil

    static let empty = WorkoutRecommendation(
        title: "暂无建议", summary: "有健康数据后，这里会显示运动建议。",
        durationText: "—", intensityText: "—", purposeText: "", cautionText: "", steps: []
    )

    static let generalActivity = WorkoutRecommendation(
        title: "轻松步行或舒展", summary: "健康数据还不完整，想活动时可以慢走或轻轻拉伸。",
        durationText: "按舒适程度", intensityText: "轻强度",
        purposeText: "先做些轻松活动，以自己的感受为准。",
        cautionText: "无需完成固定时长；感觉不适时停止活动并休息。",
        steps: [
            "先慢走或原地踏步几分钟，留意呼吸与身体感受。",
            "如果感觉舒适，可继续轻松步行；也可改做肩、髋和小腿的柔和活动。",
            "结束前逐渐放慢，补水并休息；今天不想活动也可以。"
        ]
    )

    static let preview = WorkoutRecommendation(
        title: "稳态有氧训练",
        summary: "约 36 分钟稳态有氧：热身、主训练、放缓和拉伸。",
        durationText: "36 分钟",
        intensityText: "低到中等强度",
        purposeText: "保持适度的有氧运动，累了就放慢。",
        cautionText: "心率持续偏高或觉得很累时，可以改成走路。",
        steps: [
            "先做 5 分钟热身步行或动态活动，让心率逐步抬升。",
            "进入 18 分钟稳态有氧，保持能够完整对话的呼吸节奏。",
            "最后放慢 5 分钟，再做 8 分钟下肢拉伸。"
        ]
    )

    static func fallback(summary: String, energyScore: Int) -> WorkoutRecommendation {
        if energyScore >= 75 {
            return WorkoutRecommendation(
                title: "今日训练建议",
                summary: summary,
                durationText: "35 到 50 分钟",
                intensityText: "中高强度",
                purposeText: "恢复评分较高，可以按计划训练。",
                cautionText: "热身后仍觉得累，就降低强度。",
                steps: [
                    "先热身，慢慢活动开。",
                    "按计划训练，保持动作稳定。",
                    "结束后补水，轻轻拉伸。"
                ]
            )
        }

        if energyScore >= 45 {
            return WorkoutRecommendation(
                title: "今日训练建议",
                summary: summary,
                durationText: "20 到 30 分钟",
                intensityText: "低到中等强度",
                purposeText: "保持适度活动，别练得太累。",
                cautionText: "今天保持均匀节奏，别急着加速。",
                steps: [
                    "先做几分钟热身。",
                    "训练时保持均匀呼吸，吃力时放慢。",
                    "收尾时放缓节奏并简单拉伸。"
                ]
            )
        }

        return WorkoutRecommendation(
            title: "今日恢复建议",
            summary: summary,
            durationText: "15 到 25 分钟",
            intensityText: "轻强度",
            purposeText: "今天放轻松，多留些休息时间。",
            cautionText: "如果疲劳明显，今天不建议追加高强度运动。",
            steps: [
                "先做轻柔活动和简单放松。",
                "安排轻松步行或舒缓活动，不追求速度。",
                "补水并尽量提早休息。"
            ]
        )
    }
}
