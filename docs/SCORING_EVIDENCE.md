# 压力与身体电量：文献依据、评分边界与后续验证

初次检索与整理：2026-10-26；本次更新：2026-10-29。

初始审查基准为提交 `414b62f`，其中 `BodyBatteryScorer.algorithmVersion == 3`。下方列出当前工作区 v5 的有效规则，保留旧 v3 审查和 v4 实机验收记录供追溯，不能将不同版本直接比较。夜间指标和反馈对照的实现范围见文末；构建、公式回放及安装成功不代表评分准确度得到验证。

## 结论

**现有 HRV、心率、睡眠和活动数据具有研究价值，但这不等于当前压力和身体电量的 0–100 公式已经准确。**本轮未找到对本 App 评分、权重、分档或“剩余电量”含义的直接验证。

- **保留并加强：**测量质量控制、同指标与同条件比较、个人历史趋势、多日睡眠信息。测量指南支持这些原则，不规定本 App 的具体窗口或分数。[S01](https://pubmed.ncbi.nlm.nih.gov/38873876/)、[S02](https://pubmed.ncbi.nlm.nih.gov/42495990/)、[S11](https://pubmed.ncbi.nlm.nih.gov/20815182/)
- **应重新检验：**“低 HRV 就是心理压力”“高 HRV 总代表恢复更好”“固定热量等于固定疲劳”“固定速率充放电”。这些假设不能由现有研究直接推出。[S06](https://pubmed.ncbi.nlm.nih.gov/35925662/)、[S13](https://pubmed.ncbi.nlm.nih.gov/36622531/)、[S16](https://pubmed.ncbi.nlm.nih.gov/26640275/)
- **值得比较的替代方案：**UMP/2B-Alert 对睡眠相关警觉性具有比任意充放电公式更明确的建模和验证基础；它预测反应任务表现，不能直接替换心理压力、肌肉恢复或综合电量。[S18](https://pubmed.ncbi.nlm.nih.gov/26518594/)、[S22](https://pubmed.ncbi.nlm.nih.gov/35521938/)、[S23](https://pubmed.ncbi.nlm.nih.gov/32973159/)
- **目前不能说“升级后更准多少”：**必须先确定预测对象，再用本 App 的真实采集链路和独立数据比较。文献里的 AUROC、解释方差、反应时误差，都不是本 App 的准确率。

## 检索范围与证据使用方法

以 PubMed 为入口，并阅读可访问的 PMC、原始期刊全文及官方资料；覆盖基础方法、Apple Watch 测量研究、自然生活压力研究、睡眠限制、运动恢复和 UMP 验证，并补查至检索日可获得的近期研究。检索主题包括：

- `Apple Watch heart rate variability validation`、`ultra short RMSSD SDNN validity`；
- `wearable HRV perceived stress ecological momentary assessment`、`personalized stress prediction`；
- `nocturnal HRV morning fitness recovery`、`HRV guided training overreaching`；
- `sleep restriction recovery sleep regularity`、`wearable sleep polysomnography`；
- `unified model of performance 2B-Alert validation`、`individual alertness prediction`。

这是针对产品问题的定向证据审查，不是完成预注册、穷尽筛选或偏倚量表评价的系统综述。文后逐项注明阅读范围；只核对摘要的研究，不据此声称已审查全部验证方法。列入负面、弱关联和独立验证结果，避免只挑支持算法的研究。S01–S24 为初始学术来源，S25–S28 为夜间指标补充，S29–S33 为本轮精力、恢复和测量误差补查，T01 为技术许可资料，A01/A02 为平台接口资料。

判断时分开四件事：

| 问题 | 需要的证据 | 不能替代它的证据 |
| --- | --- | --- |
| 原始测量是否可靠？ | 在相应设备、场景和处理流程下，与 ECG、PSG 等参照比较 | 另一型号或另一采集方式的验证 |
| 指标与目标是否有关？ | HRV 与同时段感知压力、表现等结果的关联 | 仅证明心率或 HRV 测得准 |
| 最终模型是否预测准确？ | 锁定模型后，在独立未来日期或新参与者上检验 | 训练集拟合、调参集成绩或单一相关系数 |
| 使用建议是否有益？ | 对相关行为或结果的干预研究 | 分数变化看起来合理 |

以下“建议”属于结合文献和代码审查作出的工程判断，不是论文已经验证的 App 设计。

## 当前工作区实现（v5，2026-10-29）

主链路由 `HealthManager.fetchLatestSnapshot` 构建晨间恢复、训练负荷和区间电量；不能把旧组合评分函数的总权重当作界面电量的完整算法。表中路径用于定位符号，历史行号仅供参考。未特别注明为论文原式的参数均为工程设定。

v5 修正两项具体问题：旧睡眠子项在目标 8 小时、实睡 6 小时时归零；整夜中位数容易由集中采样的短时段主导。现在分别使用睡眠目标完成比例、每个睡眠四分段中位数的中位数。前者是可解释的目标完成量，后者是减少采样密度偏差的汇总选择，**均不等于经人体数据验证的新恢复模型**。6/8=75% 仅指睡眠目标完成度，不表示恢复了 75%。原有权重、睡眠历史扣分及充放电速率仍保留为待验证假设。

日常精力与运动恢复分别解释：电量是日内恢复/消耗线索；运动安排还使用已有晨间恢复、心率负荷、力量训练间隔和主观用力程度。现有“疲惫/还不错”反馈只作日常感受对照，不能证明肌肉恢复或认知警觉性；运动后 RPE 也不是肌肉恢复的金标准。[S29](https://pubmed.ncbi.nlm.nih.gov/40732543/)、[S30](https://pubmed.ncbi.nlm.nih.gov/41755264/)、[S32](https://pubmed.ncbi.nlm.nih.gov/41369808/) 支持分别核对这些结果，不提供本 App 的权重。

两端结果选择：手机与手表可各自读取健康数据，但历史覆盖可能不同。手表优先采用同一睡眠周期、有效且评分时间距今不超过 15 分钟的手机结果；本机查询稍晚不会覆盖它。过期后按原有时间规则采用本机结果，手表新一晚睡眠也可替换手机旧夜结果。15 分钟是同步一致性的工程窗口，按 `scoredAt` 计算，重发不延长；不属于生理评分参数。独立压力记录仍按自己的采样时间合并，不会据此推进电量的计算时间。选中结果同时用于手表首页、当前明细和小组件；已有历史记录不重写。

手表独立计算：手机通过现有同步包附带 `ScoringHistory`，手表持久化后用于后续本机健康读取，断连或 App 重启不要求再次取得手机结果。它包含 32 天查询范围内的合格夜间 HRV/心率摘要、最近 9 天睡眠区间、前 28 天合格日活动能量和当次晨间恢复；图表历史另走原有通道，不用于反推基线。历史夜按醒来日期合并，重叠日期采用手机摘要；活动按日去重；睡眠区间取并集。原有 30 天晨间基线、7 天睡眠债及 28 天活动窗口随日期推进，新记录继续由手表采集。相同睡眠起止、时长和睡眠目标才复用当次晨间恢复；下一次主睡眠必须使用新的本机观测重新计算。旧算法版本、时区不一致、超过 32 天或无效的历史包不参与计算；迟到包不回退缓存。只传汇总值与睡眠区间，不复制原始心率序列、不写入 HealthKit，手表回传本机结果时不回传整份手机历史。

这次同步补齐输入历史，保留 v5 公式。相同历史、当前观测、设置和计算时间才能得到相同结果；两端最新活动/压力记录、睡眠修订或采样覆盖不同仍可能有差异。压力继续使用已有的指标/状态匹配基线机制，训练历史和夜间呼吸/腕温分析不因这次电量历史同步而改写。代码位置：`HealthExtras.ScoringHistory`、`HealthManager.fetchLatestSnapshot`、`MorningRecoveryScorer.assess`、`BatteryCalibrationScorer.assess`、`WatchConnectivityManager.rememberPhoneScoringHistory`。

| 项目 | 当前实际规则 | 依据与适用边界 | 实现位置 |
| --- | --- | --- | --- |
| 压力指标与基线 | 本地优先使用有独立基线、6 小时内的合格 RMSSD，否则使用 SDNN；单次本地刷新保持卡片与小时图指标一致。30 天历史、至少 7 个有效日、同睡眠状态、时段 ±3 小时及日中位数规则保留。跨端观测携带自己的指标与基线；晨间恢复仍用 SDNN | [S01](https://pubmed.ncbi.nlm.nih.gov/38873876/)–[S05](https://pubmed.ncbi.nlm.nih.gov/33859568/) 支持区分测量指标和条件，不直接验证这组窗口和质量门槛 | `Health/HealthManager.swift:312`、`:402`、`:613`；`Energy/StressAnalyzer.swift:121` |
| 压力映射 | 仍为 `100 × sigmoid(log(0.4/0.6) − log(HRV/基线)/离散度)`，加静息心率 `8 × tanh((当前−基线)/6)` 修正及最多 +12 的急性心率项；分档 30/55/75 | [S06](https://pubmed.ncbi.nlm.nih.gov/35925662/) 提示生理量不能直接等同感知压力；40 分中心、修正幅度及分档没有直接效度验证 | `Energy/StressAnalyzer.swift:218`、`:249` |
| 晨间采样质量 | SDNN 至少 2 次、睡眠心率至少 6 次；两者覆盖值均至少 0.5。覆盖值取“命中的睡眠四分段比例”与“首末采样跨度/窗口”较小者；较充分标记要求两者至少 0.75 且基线权重至少 0.5。每个有记录的四分段先取中位数，再对时段中位数汇总；当前夜和历史夜使用相同规则 | [S01](https://pubmed.ncbi.nlm.nih.gov/38873876/)、[S13](https://pubmed.ncbi.nlm.nih.gov/36622531/) 支持重视采集条件。四分段汇总是工程选择；覆盖值不能证明连续覆盖整夜，阈值不是文献标准 | `MorningRecoveryScorer.markers`；`RecoveryQuality` |
| 晨间基线与恢复 | 从 60 ms / 55 bpm 参考值按 `w=min(合格历史日数/14,1)` 渐进混合至个人基线，HRV 在对数空间混合。HRV/心率子项以 0.8 为参考点，标准化偏离系数分别为 0.5/0.35；睡眠/HRV/心率权重仍为 38%/37%/25% | [S13](https://pubmed.ncbi.nlm.nih.gov/36622531/)–[S16](https://pubmed.ncbi.nlm.nih.gov/26640275/) 支持研究个人趋势，不验证 14 日、参考值、系数或权重。HRV 子项仍单调加分，不能据此宣称高 HRV 一律代表恢复更好 | `Energy/EnergyScorer.swift:71`、`:471`；`Energy/EnergyConfig.swift:5`、`:48` |
| 主睡眠与时长 | 候选睡眠 0.5–16 小时，间隔不超 90 分钟合并，结束后等 90 分钟；距上一主睡眠结束不足 12 小时且不足 6 小时的片段不作为下一主睡眠。新睡眠机会距上次醒来至少 12 小时可使旧恢复失效；用户目标限 7–9 小时。睡眠子项为 `min(实际时长/目标,1)`，不再采用目标减 2 小时归零或额外短睡扣分；原有历史修正另算 | [S10](https://pubmed.ncbi.nlm.nih.gov/25979105/)、[S11](https://pubmed.ncbi.nlm.nih.gov/20815182/) 支持充足睡眠与关注累积不足，不给出这些边界、线性目标比例或综合分权重。短睡仍减少目标完成度，不据此声称 6 小时已经足够 | `EnergyScorer.sleepScore`、`PhysiologyIntervals`；`HealthManager.useSleepGoal` |
| 多日睡眠历史 | 7 天窗口、至少 3 个有效记录日；缺日不当作零睡眠。债务上限 12 小时、超额睡眠按 50% 抵偿且每日最多 2 小时；晨间只扣带入债务，避免当夜短缺重复扣分。规律性只比较相邻有记录日期；债务/规律性最多扣 12/6 分 | [S11](https://pubmed.ncbi.nlm.nih.gov/20815182/)、[S12](https://pubmed.ncbi.nlm.nih.gov/37684151/) 支持考虑历史及规律性，不验证“偿债”比例或扣分 | `Energy/EnergyScorer.swift:375`；`Energy/EnergyConfig.swift:32` |
| 睡眠质量 | 仅明确记录的清醒区间产生清醒时长，缺测不视为清醒；记录覆盖至少 90% 时，清醒比例超过 10% 的部分每增加 20 个百分点扣满 4 分。有效床上时间可用于效率展示，深睡/REM 未另设恢复权重 | [S24](https://pubmed.ncbi.nlm.nih.gov/40303381/) 提示需验证腕表的清醒及分期测量，不直接支持这些门槛和扣分 | `Energy/EnergyScorer.swift:440`、`:497` |
| 活动消耗换算 | 前 28 天合格日活动能量中位数相对 650 kcal，比例限 0.8–1.2；7 个有效日时个人权重为零，之后增加，21 日达完整权重，使换算限于 20–30 kcal/点。合格日要求至少 12 条、跨度至少 8 小时及 50–4000 kcal | [S17](https://pubmed.ncbi.nlm.nih.gov/39728259/) 支持审慎处理能耗估计误差，不验证热量到身体储备的换算。这不是从主观感受学习得到的个人疲劳模型 | `Energy/EnergyScorer.swift:675` |
| 电量重放与版本 | v5 从有效晨间分数重算到当前，锚点最长保留 36 小时；清醒每小时扣 0.35 点，睡眠每小时补 `7 × (0.35+0.65×晨间分/100)`；压力观测支持后续最多 15 分钟，高压力消耗/低压力静息恢复最多 1.5 点/小时。快照和账本必须同为当前版本才作为当前评分；历史保留，跨版本时间线提示规则变化，感受对照只纳入当前版本 | [S11](https://pubmed.ncbi.nlm.nih.gov/20815182/)、[S18](https://pubmed.ncbi.nlm.nih.gov/26518594/) 支持睡眠影响后续状态，不验证上述速率与上限。[S31](https://pubmed.ncbi.nlm.nih.gov/41513748/) 进一步提示热量估计误差。腕温、呼吸摘要不参与这些系数 | `BodyBatteryScorer`、`HealthSnapshot.validUntil`、`WatchSyncPayload.availableBatteryAssessment` |
| 运动心率负荷 | 只积分运动区间内间隔不超 120 秒的相邻心率；成人年龄参考最大心率 `208−0.7×年龄`，无合格年龄回退 190。50/60/70/80/90% 分区权重 0–5，以 `100×(1−exp(−加权分钟/180))` 映射；有运动时覆盖至少 70% 才评分，至少 95% 才标可靠；另保存 28 天历史与连续高负荷天数 | 最大心率原式来自 [S28](https://pubmed.ncbi.nlm.nih.gov/11153730/)，是健康成人的群体预测，非个人实测上限。回退值、分区、覆盖门槛和最终映射仍为工程设定；[S14](https://pubmed.ncbi.nlm.nih.gov/26909534/)–[S16](https://pubmed.ncbi.nlm.nih.gov/26640275/)、[S27](https://pubmed.ncbi.nlm.nih.gov/38956784/) 不能替其背书 | `Energy/EnergyScorer.swift:545`、`:734`；`Shared/Models/HealthExtras.swift:124` |

## 初始审查基准中的数据与自定义规则（v3）

下表仅描述 `414b62f`。关键实现位于仓库内 `BodyEnergy/Energy/StressAnalyzer.swift`、`EnergyScorer.swift`、`EnergyConfig.swift` 与 `BodyEnergy/Health/HealthManager.swift`；复核时应使用该提交，而非正在变化的工作区。

主数据链路由 `HealthManager` 构建晨间恢复和区间电量，`AppStore` 使用相关结果。不能仅看 `EnergyScorer` 中旧的组合评分权重，就认定那是界面电量的全部计算。

| 项目 | 审查基准中的做法 | 文献能支持什么 | 尚不能支持什么／后续建议 |
| --- | --- | --- | --- |
| 压力 HRV | RMSSD 质量合格时可用，SDNN 为另一来源；指标与来源分开比较 | HRV 可提供自主神经活动相关线索；指标、采集和上下文应一致。[S01](https://pubmed.ncbi.nlm.nih.gov/38873876/)、[S03](https://pubmed.ncbi.nlm.nih.gov/30103376/) | RMSSD 与 SDNN 不能直接互换，测量有效也不等于心理压力分数有效 |
| 超短 RMSSD | 30–60 秒；至少 20 个相邻差；覆盖率至少 80%；剔除比例不超过 10%；RR 范围 0.3–2 秒等 | 超短 RMSSD 在部分受控条件下有可行性，效果依赖状态。[S04](https://pubmed.ncbi.nlm.nih.gov/26414314/)、[S05](https://pubmed.ncbi.nlm.nih.gov/33859568/) | 这些具体门槛的组合是产品质量规则，未被上述论文直接验证；不能称“文献标准” |
| 压力个人基线 | 前 30 天、至少 7 个有效日、区分睡眠/清醒、相近时段 ±3 小时、按日中位数 | 标准化条件与个人内比较有方法学依据。[S01](https://pubmed.ncbi.nlm.nih.gov/38873876/)、[S02](https://pubmed.ncbi.nlm.nih.gov/42495990/) | 30 天、7 天、3 小时和最小离散度 0.15 都需验证；有个人基线不等于已完成个人预测模型校准 |
| 压力分数 | HRV 相对基线经对数偏差和 sigmoid 映射，基线对应 40；静息心率修正最多约 ±8，急性心率项最多 +12 | 本轮文献未直接支持该映射 | 40 分不是人群正常值，修正幅度也不是研究估计的效应量 |
| 压力分档与时效 | 30/55/75 分界；可显示最长 6 小时内的合格 HRV；排除运动及运动后 30 分钟等情境 | 应控制活动等干扰并标明采样时刻。[S01](https://pubmed.ncbi.nlm.nih.gov/38873876/)、[S05](https://pubmed.ncbi.nlm.nih.gov/33859568/) | 分界、6 小时、30 分钟均是工程选择；旧样本不能自动代表当前心理状态 |
| 晨间恢复输入 | 主睡眠内的 SDNN 与睡眠心率中位数、睡眠时长；HRV 至少 2 次且跨度 30 分钟，心率至少 6 次且跨度 60 分钟 | 夜间 HRV 有一定研究用途，但对主观体能的预测有限。[S13](https://pubmed.ncbi.nlm.nih.gov/36622531/) | 样本数和首尾跨度不能证明覆盖整夜；睡眠心率也不等于 HealthKit 日静息心率 |
| 晨间恢复权重 | 睡眠 38%、HRV 37%、睡眠心率 25%；生理指标等于目标时子分数为 0.8 | 没有直接验证这组权重的研究 | 不能标为医学权重；新权重同样要估计和验证 |
| 冷启动 | 历史有效夜不足 7 天时，HRV/心率目标回退到 60 ms/55 bpm；目标睡眠 8 小时 | 成人睡眠共识支持充足睡眠，具体需求有差异。[S10](https://pubmed.ncbi.nlm.nih.gov/25979105/) | 60/55 不是每个人的正常值；固定 8 小时与得分曲线也不是共识给出的公式。应展示基线建立状态，并检验回退及切换偏差 |
| 睡眠历史 | 7 天窗口、至少 3 个记录日；债务上限 12 小时，超额睡眠按 50% 偿还且每日最多 2 小时；最多扣 12 分；时间偏移 180 分钟对应最多扣 6 分 | 连续睡眠限制、恢复不完全、规律性值得考虑。[S11](https://pubmed.ncbi.nlm.nih.gov/20815182/)、[S12](https://pubmed.ncbi.nlm.nih.gov/37684151/) | 这些“债务”和分数不是临床测量；共识没有给出固定偿还比例或扣分值 |
| 电量消耗 | 每 25 kcal 扣 1 点，清醒每小时扣 0.35 点 | 活动能耗可以是负荷线索，腕表估计本身存在误差。[S17](https://pubmed.ncbi.nlm.nih.gov/39728259/) | kcal 不是疲劳单位；未找到将其按该比例换成剩余身体储备的直接依据 |
| 电量恢复 | 每小时睡眠增加 `7 × (0.35 + 0.65 × 晨间分数 / 100)`；睡眠阶段设晨间分数 +10 等上限 | 睡眠有恢复作用，但历史与节律也影响后续警觉性。[S11](https://pubmed.ncbi.nlm.nih.gov/20815182/)、[S18](https://pubmed.ncbi.nlm.nih.gov/26518594/) | “晨间分越高，之后每小时补得越快”及这些速率/上限均缺乏直接验证 |
| 压力对电量的修正 | 每次压力观察支持最多 15 分钟；高于 55 时额外消耗最多 1.5 点/小时，低于 30 且有配对心率、低活动时可恢复最多 1.5 点/小时 | 限制单次观察的外推范围具有工程合理性 | 15 分钟及速率未获直接验证；缺观察时修正为零不意味着确知没有压力，应同时表达覆盖不足 |
| 主睡眠识别 | 3–16 小时、结束至少 90 分钟等条件；最近主睡眠锚点最长保留 36 小时 | 需要处理分段睡眠、午睡和日间主睡眠 | 时长边界会切换“新恢复起点/旧起点后补眠”分支；不是医学定义，应检查边界连续性及短夜后的旧起点失效 |

尤其应避免把上述规则换成另一套未经检验的常数，然后仅因旁边有论文链接就称为“循证算法”。原则、公式、参数和最终输出要分别追溯。

## 更有依据的改进方向

### 压力：先表达生理偏离，再验证心理解释

测量指南与自然生活研究共同提示：HRV 不能与某一种心理状态一一对应。在信息工作者研究中，HRV 对感知压力的解释力很小；这限制了“HRV 直接读出心理压力”的表述，也不等于 HRV 对所有人都无用。[S01](https://pubmed.ncbi.nlm.nih.gov/38873876/)、[S06](https://pubmed.ncbi.nlm.nih.gov/35925662/)

建议先保留可解释的同条件个人偏离与趋势，把“生理唤醒/负荷线索”和“用户感受到的压力”分开。如果要预测后者，可研究短时自报（生态瞬时评估，EMA）及活动、姿势、时间等上下文。只在这些输入使独立测试结果改善时增加复杂度；没有标签时，不声称已学会个人心理压力。

个人化是候选方向，不是已被普遍证实的升级：2023 年考试周研究的标签是周类型，且因信号不足弃用了 HRV 时域特征；2026 年较高 AUROC 的研究未用 HRV，并重复使用同一后段数据调参与评估。它们支持继续研究，不能给现有 Apple HRV 公式背书。[S07](https://pubmed.ncbi.nlm.nih.gov/37856180/)、[S09](https://pubmed.ncbi.nlm.nih.gov/42103987/)

### 睡眠相关疲劳：把 UMP 作为离线对照候选

UMP（Unified Model of Performance）把睡眠/清醒历史与昼夜节律等纳入模型；部分版本扩展咖啡因作用。输出针对心理运动警觉任务（PVT）的反应时或注意力失误，不是“体内剩余能量百分比”。公开论文提供了方程及参数出处。[S18](https://pubmed.ncbi.nlm.nih.gov/26518594/)、[S19](https://pubmed.ncbi.nlm.nih.gov/27397562/)

| 比较项 | 固定充放电规则 | UMP / 2B-Alert 候选 |
| --- | --- | --- |
| 预测目标 | 自定义综合电量，尚缺外部参照定义 | 明确的 PVT 表现 |
| 时间因素 | 固定每小时增减，辅以睡眠历史扣分 | 睡眠历史、清醒积累、昼夜节律；具体依模型版本 |
| 个体化 | 个人 HRV/心率基线并非 PVT 校准 | 2B-Alert 通过重复 PVT 更新个人参数 |
| 验证基础 | 本轮未找到本 App 的独立效度研究 | 有开发团队多研究检验与前瞻验证，也有独立研究指出个体预测不足 |
| 接入代价 | 已有产品输入 | 需要明确初值、睡眠记录质量；按版本需要咖啡因记录，个人化需要可靠 PVT |

支持它作为候选，不代表已证明它对本 App 更准。多研究评估报告群体平均反应时 RMSE 43 ms、个人预测平均 RMSE 64 ms；“81% 受试者达到作者标准”不是 81% 准确率。独立 NASA 研究的个体预测也弱于群体表现。[S22](https://pubmed.ncbi.nlm.nih.gov/35521938/)、[S23](https://pubmed.ncbi.nlm.nih.gov/32973159/)

后续若实施，应先选定版本、复现论文曲线，再比较睡眠日记和腕表输入的影响。无咖啡因记录不能解释为实际未摄入；无 PVT 校准不能沿用个体化验证成绩。PVT 本身还需要验证设备触摸和计时延迟。2023 年前瞻研究包含频繁 PVT 和受控完全睡眠剥夺，明显不同于普通用户只戴表的条件。[S20](https://pubmed.ncbi.nlm.nih.gov/30033688/)、[S21](https://pubmed.ncbi.nlm.nih.gov/36987747/)

本轮未找到“Apple Watch 自动睡眠输入 → UMP → 本 App 输出”的端到端验证。即使复现 UMP 正确，再映射成 0–100 电量也会新增一个未验证步骤。本轮不提出咖啡因剂量建议。

### 运动恢复：个人趋势需要结合训练与感受

HRV 引导训练的干预研究支持继续探索个人趋势，但人群和目标主要是耐力训练。晨间与夜间 HRV 的反应不完全相同；特定过度负荷实验中，HRV 上升既可出现于表现受损阶段，也可出现于恢复改善阶段。因此不能采用“越高越好”的普遍解释。[S14](https://pubmed.ncbi.nlm.nih.gov/26909534/)、[S15](https://pubmed.ncbi.nlm.nih.gov/39503915/)、[S16](https://pubmed.ncbi.nlm.nih.gov/26640275/)

建议把训练负荷、同条件 HRV/心率趋势、睡眠及主观疲劳分项保留，并用目标运动表现或训练耐受性验证。若仍展示综合电量，应明确它是产品汇总估计，不能借用某一分项研究的准确度。

### 输入质量：睡眠阶段也需要设备层验证

腕表总睡眠时间、清醒检出和睡眠阶段是不同测量任务。与 PSG 的比较不能被概括成“睡眠检测准确”，再用于任意阶段权重。设备代际、固件、人群和测量场景变化后需要重新核对适用性。[S24](https://pubmed.ncbi.nlm.nih.gov/40303381/)、[S33](https://pubmed.ncbi.nlm.nih.gov/39460013/) 显示分期有测量误差，但不证明这些数据完全无用。当前 iPhone / Watch 已读取并展示核心、深睡和 REM；这些阶段计入有效睡眠时长，未另设阶段加权，也不会把缺少分期当成零深睡。睡眠详情说明这一边界，趋势页提供研究链接。在建立可比个人历史及独立的次日感受/表现验证前，不采用“深睡越多电量越高”或单晚占比低就扣分的规则。

## 后续验证与来源标注约定

以下是效度研究的建议验收方法；本次工程验证不等于已经完成这些人体研究。

1. **锁定目标和比较对象。**心理压力用匹配时窗的感知压力标签；警觉性用可靠 PVT；体能恢复用相关表现/耐受性结果。EMA 是主观压力的测量，不是所有生理应激的金标准。分数曲线更平滑不能替代预测改善。
2. **先验证采集链路。**在同一时段比较 Apple 实际获得的 SDNN/RMSSD 与参照，区分静息、活动后和睡眠等状态；报告误差、系统偏差、一致性界限与有效数据比例，不能只报告相关性。睡眠和能耗输入另行评估，不把实验室参照输入的成绩当成腕表输入成绩。
3. **把建模与最终测试分开。**个人模型在前段数据建立基线与调参，锁定后评价未来日期；面向新用户的模型另做按参与者留出。处理窗口重叠和时间自相关，避免相邻片段泄漏。基线、标准化、阈值和缺失处理都不能利用未来测试信息。S09 的局限正说明仅按时间分段仍不足以保证独立评价。
4. **先比简单方案。**对照当前规则、只用时间/睡眠的方案、个人历史常值及简单统计模型。用删去某一输入的比较，检验 HRV、心率和活动是否确实增加预测价值。主观自报若用于定义标签，不要同时把同一次自报当作预测该标签的输入。
5. **按终点报告。**连续结果报告 MAE/RMSE、偏差及区间覆盖；分类报告 AUROC/AUPRC，并在预先锁定的阈值下报告敏感度、特异度和误报；概率输出还应检查校准。均给出个体差异与不确定性，不能把 AUROC 0.85 写成 85% 准确。
6. **检验缺失与适用人群。**分别报告佩戴/采样覆盖、不可评分比例、冷启动与设备切换表现；不能通过不输出困难样本隐藏误差。按目标用户中的年龄、作息、训练水平和相关状态检查误差，但不凭少量子组数据宣布普遍适用。先按预期误差与差异设计样本量，不把某篇小样本研究的人数直接当作本项目标准。

后续实现至少需要检查这些与本次证据审查直接相关的边界：

- 2.9 与 3.0 小时等主睡眠边界；短夜到来后是否错误延用上一次高起点；分段睡眠、午睡、轮班和时区变化。
- 没有记录、明确清醒与真正零睡眠的区别；缺 HRV/心率/活动数据时不得冒充正常或零负荷。
- 基线建立前后，SDNN/RMSSD 切换，设备/来源/采样长度变化时是否产生人为跳分。
- 同样的生理轨迹，因压力采样稀疏或密集是否产生不可解释的电量差异；采样覆盖与分数同时输出。
- 高 HRV 与训练疲劳并存；睡眠时长增加但仍有累积表现缺损；简单增加时长是否错误保证恢复。

后续代码或界面的依据说明可采用以下结构，不应只放一个笼统“科学依据”链接：

> 指标/规则：……；来源：Sxx（PMID/DOI）；来源实际支持：……；本项目额外假设：……；参数来源：论文原值／本地拟合／工程设定；验证人群与设备：……；验证状态：未验证／内部回放／独立前瞻验证。

可用表述：“根据个人同条件 HRV、心率与睡眠趋势估计，评分参数仍待本产品验证。”不应写“医学认证压力值”“电量准确率 85%”，或把 UMP 的验证结果冠到综合电量上。

## 注释参考文献

### HRV 测量与压力

**S01 — Quigley KS et al., 2024.** *Publication guidelines for human heart rate and heart rate variability studies in psychophysiology—Part 1: Physiological underpinnings and foundations of measurement.* [PubMed PMID 38873876](https://pubmed.ncbi.nlm.nih.gov/38873876/)；[DOI 10.1111/psyp.14604](https://doi.org/10.1111/psyp.14604)。阅读：全文。方法学指南，强调记录条件、处理流程和生理解释边界；支持标准化测量，未验证任何 App 分数。

**S02 — Carter JR et al., 2026.** *Guidelines for rigor and reproducibility of heart rate variability within human cardiovascular research.* [PubMed PMID 42495990](https://pubmed.ncbi.nlm.nih.gov/42495990/)；[期刊全文／DOI 10.1152/ajpheart.00041.2026](https://journals.physiology.org/doi/full/10.1152/ajpheart.00041.2026)。阅读：官方全文的可检索段落、表 2/3；PMC 直读受限，未完成全文逐段审读。推荐标准化、通常至少 5 分钟记录等做法；不能推导所有更短片段均无效，也不能据此认定当前 30–60 秒规则已通过验证。

**S03 — Hernando D et al., 2018.** *Validation of the Apple Watch for Heart Rate Variability Measurements during Relax and Mental Stress in Healthy Subjects.* [PubMed PMID 30103376](https://pubmed.ncbi.nlm.nih.gov/30103376/)；[DOI 10.3390/s18082619](https://doi.org/10.3390/s18082619)。阅读：全文。20 名健康者、受控放松与认知任务，Apple Watch 与 Polar H7 比较；支持特定条件下获取 HRV 的可行性。小样本、信号缺口及设备版本限制其向全天压力评分外推。

**S04 — Muñoz ML et al., 2015.** *Validity of (Ultra-)Short Recordings for Heart Rate Variability Measurements.* [PubMed PMID 26414314](https://pubmed.ncbi.nlm.nih.gov/26414314/)；[DOI 10.1371/journal.pone.0138921](https://doi.org/10.1371/journal.pone.0138921)。阅读：全文。3,387 名成人，安静仰卧，比较超短与较长记录，RMSSD 较 SDNN 更适合研究短时测量。信号来自指端血压脉搏，短片段嵌套于长记录；不能直接验证 Apple 自由活动采样或本 App 质量门槛。

**S05 — Kim et al., 2021.** *Is Ultra-Short-Term Heart Rate Variability Valid in Non-static Conditions?* [PubMed PMID 33859568](https://pubmed.ncbi.nlm.nih.gov/33859568/)；[DOI 10.3389/fphys.2021.596060](https://doi.org/10.3389/fphys.2021.596060)。阅读：摘要与可访问正文。30 人 ECG，比较静息、运动和恢复条件；超短测量的适用长度依状态和指标而变。不能给出通用的“运动后 30 分钟即可排除干扰”规则。

**S06 — Martinez GJ et al., 2022.** *Alignment Between Heart Rate Variability From Fitness Trackers and Perceived Stress …* [PubMed PMID 35925662](https://pubmed.ncbi.nlm.nih.gov/35925662/)；[DOI 10.2196/33754](https://doi.org/10.2196/33754)。阅读：摘要。657 名信息工作者、8 周、14,695 次 EMA，另有随访。HRV 模型的平均 marginal R² 约 0.01，工作时段约 0.022，提示关联有限。R² 是解释方差，不是准确率；不能据此断言所有人 HRV 都无用。

**S07 — Tutunji R et al., 2023.** *Detecting Prolonged Stress in Real Life Using Wearable Biosensors and Ecological Momentary Assessments: Naturalistic Experimental Study.* [PubMed PMID 37856180](https://pubmed.ncbi.nlm.nih.gov/37856180/)；[全文／DOI 10.2196/39995](https://www.jmir.org/2023/1/e39995/)。阅读：全文。83 名学生、考试周与对照周；个体化生理、EMA、合并模型错误率分别为 36.11%、33.45%、29.87%。标签是周类型；IBI 检出不足导致弃用 HRV 时域分析。逐次提示留一验证不等于未来周独立验证；适合支持研究心理情境，不适合背书当前 HRV 分数。

**S08 — Dai R et al., 2021.** *Comparing stress prediction models using smartwatch physiological signals and participant self-reports.* [PubMed PMID 34161847](https://pubmed.ncbi.nlm.nih.gov/34161847/)；[DOI 10.1016/j.cmpb.2021.106207](https://doi.org/10.1016/j.cmpb.2021.106207)。阅读：摘要，全文入口受限。32 名健康者完成实验任务，采用任务标签、自报标签和个人阈值会得到不同成绩。支持先明确压力标签；本次未完整核查其测试拆分，不作为真实生活个人化优效的定论。

**S09 — Kargarandehkordi A et al., 2026.** *Personalized modeling of stress and blood pressure reactivity using mobile health data.* [PubMed PMID 42103987](https://pubmed.ncbi.nlm.nih.gov/42103987/)；[全文／DOI 10.1038/s44184-026-00210-9](https://pmc.ncbi.nlm.nih.gov/articles/PMC13396679/)。阅读：全文。20 名自报高血压成人，Fitbit 心率/步数、Omron 血压与 EMA；压力任务参与者层面分析列出 16 人。未用 HRV。同一后段数据用于模型选择、阈值调节和最终估计，作者承认可能高估个人化收益。报告 AUROC 0.849 只能视为探索性结果，不是 84.9% 准确率。

### 睡眠、恢复和活动输入

**S10 — Watson NF et al., 2015.** *Recommended Amount of Sleep for a Healthy Adult: A Joint Consensus Recommendation of the American Academy of Sleep Medicine and Sleep Research Society.* [PubMed PMID 25979105](https://pubmed.ncbi.nlm.nih.gov/25979105/)；[DOI 10.5664/jcsm.4758](https://doi.org/10.5664/jcsm.4758)。阅读：共识正文。面向 18–60 岁成人，建议经常获得至少 7 小时睡眠；不是人人恰好 8 小时的证据，也未给出电量得分曲线。该联合共识的平行刊载不计为另一项独立研究。

**S11 — Banks S et al., 2010.** *Neurobehavioral dynamics following chronic sleep restriction: dose-response effects of one night for recovery.* [PubMed PMID 20815182](https://pubmed.ncbi.nlm.nih.gov/20815182/)；[DOI 10.1093/sleep/33.8.1013](https://doi.org/10.1093/sleep/33.8.1013)。阅读：摘要与全文相关方法、结果。159 名健康成人；连续限制睡眠后，一晚增加睡眠机会仍未完全消除部分表现损害。支持考虑累积历史；床上时间/睡眠机会不等于腕表测得的睡眠时长，也不支持线性“债务偿还”常数。

**S12 — Sletten TL et al., 2023.** *The importance of sleep regularity: a consensus statement of the National Sleep Foundation sleep timing and variability panel.* [PubMed PMID 37684151](https://pubmed.ncbi.nlm.nih.gov/37684151/)；[DOI 10.1016/j.sleh.2023.07.016](https://doi.org/10.1016/j.sleh.2023.07.016)。阅读：摘要。支持重视睡眠时间规律性；不能据此推出“偏移 180 分钟扣 6 分”，也不能把本项目的相邻作息偏移分等同于经过研究的所有规律性指标。

**S13 — de Vries H et al., 2023.** *Does Wearable-Measured Heart Rate Variability During Sleep Predict Perceived Morning Mental and Physical Fitness?* [PubMed PMID 36622531](https://pubmed.ncbi.nlm.nih.gov/36622531/)；[DOI 10.1007/s10484-022-09578-8](https://doi.org/10.1007/s10484-022-09578-8)。阅读：全文。63 名军人、571 次观察；夜间 HRV 对晨间主观身体状态的增量预测较小，未显著预测精神状态。完整固定效应模型 marginal R² 0.031 包含 HRV、睡眠时长和睡眠心率，不能写成“HRV 单独解释 3.1%”；也不是 Apple 电量模型验证。

**S14 — Vesterinen V et al., 2016.** *Individual Endurance Training Prescription with Heart Rate Variability.* [PubMed PMID 26909534](https://pubmed.ncbi.nlm.nih.gov/26909534/)；[DOI 10.1249/MSS.0000000000000910](https://doi.org/10.1249/MSS.0000000000000910)。阅读：摘要。40 名业余跑者，通过个人 HRV 范围调整训练。支持 HRV 引导训练的研究方向；不能由组内改善直接断言组间优效，更不能推出通用恢复分的权重。

**S15 — Nuuttila OP et al., 2024.** *Morning versus Nocturnal Heart Rate and Heart Rate Variability Responses to Intensified Training in Recreational Runners.* [PubMed PMID 39503915](https://pubmed.ncbi.nlm.nih.gov/39503915/)；[DOI 10.1186/s40798-024-00779-5](https://doi.org/10.1186/s40798-024-00779-5)。阅读：摘要与全文相关段落。24 名跑者经历基线和强化训练；晨间与夜间指标的响应不同。研究的夜间 lnRMSSD/设备协议不能直接替换为 Apple SDNN，并继承相同效度。

**S16 — Bellenger CR et al., 2016（在线 2015）.** *Contextualizing Parasympathetic Hyperactivity in Functionally Overreached Athletes With Perceptions of Training Tolerance.* [PubMed PMID 26640275](https://pubmed.ncbi.nlm.nih.gov/26640275/)；[DOI 10.1123/ijspp.2015-0495](https://doi.org/10.1123/ijspp.2015-0495)。阅读：摘要及作者接受稿。22 名男性跑者/铁三运动员招募，15 人纳入分析；重负荷及减量阶段的站立 RMSSD 均可升高，而表现方向不同。小样本、特定体位及分析方法限制外推；不意味着高夜间 HRV 可以诊断过度训练，也不能据此直接建立夜间 SDNN 倒 U 型扣分。

**S17 — Chase SE et al., 2024.** *Accuracy of the Apple Watch Series 9 for Measures of Energy Expenditure and Heart Rate at Rest and During Exercise: Impact of Skin Pigmentation.* [PubMed PMID 39728259](https://pubmed.ncbi.nlm.nih.gov/39728259/)；[DOI 10.3390/jfmk9040275](https://doi.org/10.3390/jfmk9040275)。阅读：摘要与全文相关方法、结果。30 名年轻健康者，短时静息/跑台协议与参照比较，能耗估计表现并不一致。不能外推为每个用户全天固定误差，更不能证明 kcal 与疲劳的固定换算。

### 睡眠相关警觉性候选模型

**S18 — Ramakrishnan S et al., 2016.** *A Unified Model of Performance: Validation of its Predictions across Different Sleep/Wake Schedules.* [PubMed PMID 26518594](https://pubmed.ncbi.nlm.nih.gov/26518594/)；[全文／DOI 10.5665/sleep.5358](https://pmc.ncbi.nlm.nih.gov/articles/PMC4678351/)。阅读：全文相关方法、方程表所在章节及文字说明、验证结果；未逐式复核图片公式。使用一个研究建立模型，预测另外 5 个研究、4 个实验室的条件；验证目标为警觉表现，包含睡眠限制/剥夺和小睡。跨研究验证并非综合身体电量验证。

**S19 — Ramakrishnan S et al., 2016.** *A Unified Model of Performance for Predicting the Effects of Sleep and Caffeine.* [PubMed PMID 27397562](https://pubmed.ncbi.nlm.nih.gov/27397562/)；[全文／DOI 10.5665/sleep.6164](https://pmc.ncbi.nlm.nih.gov/articles/PMC5020365/)。阅读：全文模型说明、方程 1–6 与表 2 的相关文字、验证方法；未逐式复核图片中的公式。公开基础模型及咖啡因扩展，检验 14 种条件。复现要记录初值、基线校正和 PVT 时长转换；不能只抽取时间常数再称为完整 UMP。

**S20 — Reifman J et al., 2019（在线 2018）.** *2B-Alert App: A mobile application for real-time individualized prediction of alertness.* [PubMed PMID 30033688](https://pubmed.ncbi.nlm.nih.gov/30033688/)；[全文／DOI 10.1111/jsr.12725](https://pmc.ncbi.nlm.nih.gov/articles/PMC7378949/)。阅读：全文相关输入、个体化与前瞻验证部分。21 人、62 小时完全睡眠剥夺；通过睡眠、咖啡因和重复 PVT 更新个人模型。来自开发团队，不能表述为独立第三方全面验证；个人化不是仅凭 HRV 自动完成。

**S21 — Vital-Lopez FG et al., 2023.** *2B-Alert App 2.0: personalized caffeine recommendations for optimal alertness.* [PubMed PMID 36987747](https://pubmed.ncbi.nlm.nih.gov/36987747/)；[DOI 10.1093/sleep/zsad080](https://doi.org/10.1093/sleep/zsad080)。阅读：全文相关前瞻方法与结果。21 名健康成人，家庭期频繁 PVT 后进入 62 小时完全睡眠剥夺；用前 36 小时挑战数据个体化，预测后 26 小时。RMSE 与预测区间覆盖描述反应时预测，不能转成身体电量准确率，也不能外推为无 PVT 校准的被动腕表效果。

**S22 — Priezjev NV et al., 2023（在线 2022）.** *Assessment of the unified model of performance: accuracy of group-average and individualised alertness predictions.* [PubMed PMID 35521938](https://pubmed.ncbi.nlm.nih.gov/35521938/)；[DOI 10.1111/jsr.13626](https://doi.org/10.1111/jsr.13626)。阅读：摘要与可访问方法/结果。12 项研究、22 种条件、301 人，评估群体及个人预测，个人差异明显。开发团队评估应与独立研究共同解释；达到作者标准的受试者比例不是通用准确率。

**S23 — Flynn-Evans EE et al., 2020.** *Changes in performance and bio-mathematical model performance predictions during 45 days of sleep restriction in a simulated space mission.* [PubMed PMID 32973159](https://pubmed.ncbi.nlm.nih.gov/32973159/)；[全文／DOI 10.1038/s41598-020-71929-4](https://pmc.ncbi.nlm.nih.gov/articles/PMC7515915/)。阅读：全文相关输入、尺度转换和讨论。独立 NASA 研究比较包括 UMP 在内的 4 类模型；20 人参加、16 人完成。群体平均预测较有用，个人预测较弱；缺少咖啡因剂量/时间记录等条件也限制了简单模型排名。

**S24 — Schyvens AM et al., 2025.** *A performance validation of six commercial wrist-worn wearable sleep-tracking devices for sleep stage scoring compared to polysomnography.* [PubMed PMID 40303381](https://pubmed.ncbi.nlm.nih.gov/40303381/)；[DOI 10.1093/sleepadvances/zpaf021](https://doi.org/10.1093/sleepadvances/zpaf021)。阅读：期刊全文。总样本 62 名成人，包括健康者和疑似睡眠呼吸暂停患者；Apple Watch Series 8 仅有 20 份有效记录，另有 15 份失败。该子样本总睡眠时长 MAE 27.75 分钟，睡眠敏感性 96.27%、清醒特异性 52.15%。单夜、男性偏多及设备数据缺失限制外推；不能把每分钟分期当作真值，也不支持固定睡眠充电系数。

## UMP / 2B-Alert 的复现与许可边界

论文可公开阅读、方程可查看、工具可在线使用和软件具有开源许可证是不同事项。本轮核实了公开方程，但未核实到可直接复用的完整代码开源许可证。美国 DHA 的资料列出 2B-Alert 非独占许可及相关专利，说明有技术许可路径；这本身不决定每种独立实现的法律状态。正式集成前应核实所选软件和实现的具体权利范围。[T01：DHA 2024 技术转移资料](https://technologytransfer.health.mil/assets/docs/conference_handouts/Roadshow_Featured_Software.pdf)

本文提供后续研究和实现的来源清单，不意味着本轮已选择商用实现、完成许可审查或验证最终评分。

## 第一阶段实现说明（2026-10-26）

本阶段新增夜间呼吸频率和睡眠腕温的可选读取、个人历史对照，以及已有主观感受与评分的回顾性核对；入口位于 iPhone / Watch 的“趋势与周报”。新指标不参与电量、压力或训练建议的加减分，也未引入 UMP、HRR、血氧或周期评分。原有并行开发的其他评分改动不属于本节交付。

| 功能 | 实际使用方式 | 依据与边界 |
| --- | --- | --- |
| 夜间呼吸频率 | HealthKit `respiratoryRate`，单位次/分，仅将符合睡眠区间条件的记录用于当前主睡眠摘要 | [A01：Apple 接口](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/respiratoryrate)；[S25](https://pubmed.ncbi.nlm.nih.gov/34526602/) 支持研究状态变化，不证明当前电量或压力增益 |
| 睡眠腕温 | 只读 `appleSleepingWristTemperature`，摄氏度；显示绝对腕温及相对本 App 基线的差值 | [A02：Apple 接口](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/applesleepingwristtemperature) 说明保存绝对值，支持设备可在第一夜产生记录；不是核心体温，本 App 基线也不等于 Apple 健康的基线 |
| 个人历史 | 当前夜各来源分别处理，选最新记录所属来源；过去 28 个起床日期，每日期取一个有数据的主睡眠摘要，至少 7 日期才给基线；当夜不进入基线 | 28/7 是工程设定；源键使用写入应用、设备型号和可取得的设备标识。设备标识缺失时不能保证区分两块同型号设备；没有验证统一“正常区间” |
| 缺测与同步 | 两项可单独为空；失败不影响核心评分；摘要随旧有快照保存、跨端同步。两端按睡眠窗口与采样时间合并，同夜可补单项，新夜空摘要使旧夜失效 | 未授权、未产生数据与不支持设备都可能表现为无记录，不能据此判断具体原因，更不能当作正常；旧 JSON 缺新字段按空值处理 |
| 感受对照 | 疲惫/还不错对应电量，紧绷/放松对应压力；分别显示配对次数、日期数和均分，不把其他类别强行视作相反标签 | [S06](https://pubmed.ncbi.nlm.nih.gov/35925662/)、[S27](https://pubmed.ncbi.nlm.nih.gov/38956784/) 支持检验主观与生理信息的关系，未验证本 App 的四分类自报量表 |

夜间筛选和时效也属于工程规则：使用现有主睡眠选择、结束 90 分钟后和 36 小时时效；区间样本至少半数与实际睡眠重叠，距睡眠边缘不超 90 分钟，单样本最长 16 小时；点样本须位于睡眠内。呼吸 `(0, 120]`、腕温 `(0, 60]` 仅为宽松的数据合法性检查，不是医学正常范围。去重、按日等权和来源隔离减少明显重复或混合，不能证明采样覆盖整夜。

感受对照查看最近 28 天：选择自报之前最近的电量（最多相隔 30 分钟）或压力（最多 15 分钟），同一观测最多配对一次，优先配给时间最近的后续相关自报；仅使用当前算法版本，压力指标 SDNN/RMSSD 分开，剔除已知睡眠压力。**历史记录缺少独立入库/展示时间，睡眠状态也不完整，因此它只是回顾性描述，不是前瞻验证。**时窗是产品规则，均分不是准确率，不能用这些统计自动拟合或调整个人分数。

### 补充来源

**S25 — Natarajan A et al., 2021.** *Measurement of respiratory rate using wearable devices and applications to COVID-19 detection.* [PubMed PMID 34526602](https://pubmed.ncbi.nlm.nih.gov/34526602/)；[DOI 10.1038/s41746-021-00493-6](https://doi.org/10.1038/s41746-021-00493-6)。阅读：摘要及 PMC 方法/讨论。Fitbit 研究包含 28 人睡眠参照验证，以及常态与自报感染队列，支持夜间呼吸频率的状态变化研究。设备、厂商背景和自报感染限制外推；不直接验证 Apple Watch，更没有验证本 App 的疲劳/压力提升。

**S26 — Aubry A et al., 2015.** *The Development of Functional Overreaching Is Associated with a Faster Heart Rate Recovery in Endurance Athletes.* [PubMed PMID 26488766](https://pubmed.ncbi.nlm.nih.gov/26488766/)；[DOI 10.1371/journal.pone.0139754](https://doi.org/10.1371/journal.pone.0139754)。阅读：原文。31 名男性铁三运动员，标准化力竭骑行后观察一分钟 HRR；部分过度负荷者表现下降、疲劳增加时 HRR 反而加快。作为第二阶段 HRR 的解释限制，不支持“恢复越快电量越高”，本阶段未接入该指标。

**S27 — Nuuttila OP et al., 2024.** *Monitoring fatigue state with heart rate-based and subjective methods during intensified training in recreational runners.* [PubMed PMID 38956784](https://pubmed.ncbi.nlm.nih.gov/38956784/)；[DOI 10.1002/ejsc.12115](https://doi.org/10.1002/ejsc.12115)。阅读：摘要。24 名跑者接受基线、过负荷和恢复观察，夜间心率、主观准备度与运动响应可提供信息。小样本且疲劳分组包含主观恢复，不能把其中判别成绩当作独立验证了自报标签或本 App 准确率；本阶段仅借此明确收集/对照不同结果的方向。

**S28 — Tanaka H, Monahan KD, Seals DR, 2001.** *Age-predicted maximal heart rate revisited.* [PubMed PMID 11153730](https://pubmed.ncbi.nlm.nih.gov/11153730/)；[DOI 10.1016/S0735-1097(00)01054-8](https://doi.org/10.1016/S0735-1097(00)01054-8)。阅读：PubMed 摘要，经 NCBI E-utilities 核对。汇总 351 项研究、18,712 人的组均值，并以 514 名健康受试者实验室数据交叉核对，提出健康成人最大心率的年龄预测式 `208−0.7×年龄`。它是当前运动心率负荷参考式的来源，不是个人实测最大心率，也不验证本 App 的分区权重、缺年龄时的 190 bpm 回退或 0–100 负荷评分。

### 2026-10-29 补查来源

**S29 — Hannon J et al., 2025.** *Associations Between Daily Heart Rate Variability and Self-Reported Wellness: A 14-Day Observational Study in Healthy Adults.* [PubMed PMID 40732543](https://pubmed.ncbi.nlm.nih.gov/40732543/)；[DOI 10.3390/s25144415](https://doi.org/10.3390/s25144415)。阅读：摘要。41 人、14 天、标准化晨间 5 分钟 Polar H10 RMSSD；与睡眠感受、疲劳及压力的关联较小，个体差异明显，未发现肌肉酸痛关联。不是稀疏夜间 Apple SDNN 或本 App 复合分的验证，不能直接移用系数。

**S30 — Ungaro CT et al., 2026.** *Disconnection Between Self-Reported Wellbeing and Heart Rate Variability from Wearables.* [PubMed PMID 41755264](https://pubmed.ncbi.nlm.nih.gov/41755264/)；[PMC 全文](https://pmc.ncbi.nlm.nih.gov/articles/PMC12944331/)。阅读：全文方法、结果及局限。39 人、3 个月 Whoop 夜间 RMSSD；压力、紧张及精力感与 HRV 的关系未遵循简单的“越高越好”。小样本、二元自报、探索性单项 ANOVA、未充分处理重复观测与混杂，作者均为 PepsiCo 员工；不能由此建立反向扣分公式。支持分别记录感受和生理线索。

**S31 — Lambe R et al., 2026.** *The accuracy of Apple Watch measurements: a living systematic review and meta-analysis.* [PubMed PMID 41513748](https://pubmed.ncbi.nlm.nih.gov/41513748/)；[DOI 10.1038/s41746-025-02238-1](https://doi.org/10.1038/s41746-025-02238-1)。阅读：摘要。82 项研究、14 类指标；心率、睡眠与热量的误差特征不同，能耗误差不一致且常较大。汇总人数不能当作每个指标的样本量。它不验证“每 20–30 kcal 扣 1 分”；当前保留该换算为待验证工程规则，不称个人疲劳校准。

**S32 — Spetz L et al., 2025.** *Validating Subjective Ratings with Wearable Data for a Nuanced Understanding of Load-Recovery Status in Elite Endurance Athletes.* [PubMed PMID 41369808](https://pubmed.ncbi.nlm.nih.gov/41369808/)；[DOI 10.1186/s40798-025-00958-y](https://doi.org/10.1186/s40798-025-00958-y)。阅读：摘要与利益冲突说明，PMC 正文访问受限。20 名精英耐力运动员随访一年，观察主观条目与客观指标，个体关系存在差异。研究未分析 RA App 的最终 Readiness Score，且作者与 svexa 存在利益关系；不能把题名中的“验证”解释为综合分已获验证，也不能直接外推普通用户。

**S33 — Robbins R et al., 2024.** *Accuracy of Three Commercial Wearable Devices for Sleep Tracking in Healthy Adults.* [PubMed PMID 39460013](https://pubmed.ncbi.nlm.nih.gov/39460013/)；[全文／DOI 10.3390/s24206532](https://pmc.ncbi.nlm.nih.gov/articles/PMC11511193/)。阅读：摘要、全文设备输出与分期方法、讨论局限及利益冲突说明。35 名健康成人的单夜 PSG 对照，Apple Watch Series 8 使用原生输出；各阶段测量表现不同，研究中 Apple 深睡总量偏低。健康样本、固定 8 小时床上时段、设备缺失及部分作者与 Oura 等公司的利益关系限制解释；不能外推所有型号/固件，也不提供深睡/REM 对本 App 电量的加减分系数。

### 工程验证记录（v4）

- 构建命令：`xcodebuild -project BodyEnergy.xcodeproj -scheme BodyEnergy -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath <临时目录>/DerivedData CODE_SIGNING_ALLOWED=NO build`。通过，包含 iOS 与嵌入的 Watch App。首次发现 watchOS 不支持 `DisclosureGroup`，替换为两端可用的按钮展开后构建通过。本机没有 XcodeGen 可执行文件，本轮仅同步更新被 Git 忽略的本地生成工程以纳入新增文件；规范来源仍是 `project.yml`。
- 纯 Swift 验证命令：`xcrun swiftc -warnings-as-errors <从生产源提取的模型依赖> <相关生产 Swift 文件> <临时 main.swift> -o <临时可执行文件>`，随后执行。夜间聚合覆盖同来源、基线排除当夜、重复日期、日间/未来/无效样本与时效；合并覆盖交换顺序、幂等、新夜空摘要和同夜补齐；反馈覆盖类别分离、窗口、去重和算法版本。
- 主代理另以真实 `HealthSnapshot`、`WatchSyncPayload` 和评分模型完成 17 条兼容/集成断言：旧 JSON 缺字段、新旧数据解码、无核心评分的同步包、同夜补齐、新夜失效、未来/非法摘要过滤，以及新增上下文不改变电量和压力计算。全部通过。
- 临时 iPhone 模拟器检查了“趋势与周报”的空数据卡片和来源说明展开；没有用模拟器结果宣称真实传感器采集有效。临时测试源码、fixture、二进制、构建目录及本轮创建的模拟器均在验证后清理。
- 未验证：真机新增读取授权后的实际夜间样本、佩戴/设备覆盖、真实 iPhone–Watch 消息传输与后台唤醒、有人体标签的预测准确度。本阶段没有提交、推送或发布。

### 最终复核与真机验收状态（2026-10-26）

- 独立只读复核未发现本轮夜间指标及反馈对照的阻断问题；iPhone 首次前台激活/手动刷新和 Watch 前台启动均可请求新增类型授权，两端趋势页均能到达新卡片。
- 新睡眠尚未完成结束后 90 分钟的等待时，旧夜摘要可能继续保留至 36 小时时效；卡片显示所属睡眠结束时间。新夜形成空摘要后才会替换旧夜，不能将前者误称为新夜测量。
- 真机签名构建命令：`xcodebuild -project BodyEnergy.xcodeproj -scheme BodyEnergy -configuration Debug -destination 'generic/platform=iOS' -derivedDataPath <临时目录>/DerivedData -allowProvisioningUpdates build`。构建成功；iOS App、Watch App 和两个 Widget 的签名校验通过，两端健康读取说明与 HealthKit entitlement、描述文件有效性检查通过。
- 安装尝试未完成：iPhone 的 CoreDevice 连接建立后立即失效，报设备不可达（错误 4000）；Watch 显示不可用。签名构建成功不能视作已安装或真机采样/同步验收完成。需要两台设备恢复连接后继续；尚未声称新增权限已获批准或实际读取到夜间数据。
- 本轮临时真机构建目录和日志已清理，以上保留了复现命令与结果；源码未提交、未推送。

### 真机安装与数据验收补充（2026-10-28）

2026-10-26 的设备断连阻塞已解除。本次从当前工作区重新执行上述真机签名构建，安装 `1.0.0 (6)` 到 iPhone 16 Pro Max 和 Apple Watch Ultra 2；两个 App 及嵌入 Widget 的签名检查通过。用户确认已在两端完成系统健康读取授权。

- **真实快照与缺测：**安装前两端缓存均无 `nightlyVitals`；安装后正常启动产生了时间推进的 v4 快照，并保存实际睡眠对应的呼吸频率摘要和满足显示条件的个人基线。两端最后一次读取错误时间均早于新快照。本次没有返回可用腕温摘要，不能据此判定是没有产生记录、读取可用性还是筛选条件所致；也不能将缺测解释为体温正常。腕温有真实样本时的端到端显示仍未实测。
- **iPhone → Watch：**核对手机 `watch.outgoing.payload.v2.sentAt` 与手表 `watch.phone.lastSentAt.v1` 一致，手表 `watch.phone.lastReceipt.v1` 晚于本轮验收开始；不是仅以手机“发送成功”作为收到的证明。
- **Watch → iPhone：**在手机 `WatchSyncPublisheriOS.receiveHealthPayload` 回调中观察到的 `sentAt`，与本轮手表保存的 `watch.outgoing.health.payload.v1` 匹配。该包的来源为 `appleWatch`、包含夜间摘要，发送时间晚于本轮验收开始；不能把更早的启动回放作为本轮传输证据。
- **保存与正常运行：**退出调试并重新正常启动后，再次读取两端 App 偏好文件，两端夜间摘要一致、评分版本为 v4、快照时间推进；进程检查确认手机 App、手表 App 和 Watch Widget 在运行。调试会话曾出现 SIGKILL 中断，未检索到对应的当日手机 App 崩溃报告；这里仅记录正常重启后的短时检查，不对中断原因或长期稳定性下结论。
- **复核方式：**使用 `xcrun devicectl device install app`、`device process launch`、`device info processes`；通过 `device copy from --domain-type appDataContainer --domain-identifier <BundleID> --source Library/Preferences/<BundleID>.plist --destination <临时文件>` 取得前后偏好文件，仅核对时间、版本、是否有摘要和计数，不在本文保存实际心率、呼吸频率或腕温数值。JSON 日期以 2001 年为基准，`watch.phone.lastSentAt.v1` 为 Unix 秒，比较时已换算。
- **剩余验证边界：**本轮完成安装、授权确认、真实呼吸数据路径和双向消息/摘要保存检查；没有连续多日后台唤醒、实际腕温样本或人体预测准确率的验证结果。这些不能由构建成功或一次同步代替。未提交、未推送、未发布到应用商店。

### v5 优化与真机检查（2026-10-29）

- 用修改前的生产评分源码复现：目标 8 小时、实际睡眠 6 小时，旧睡眠子项为零。v5 改为 75% 的目标完成度；这不是恢复完成度，也不是经验证的线性疲劳关系。
- 纯 Swift 回归与集成检查 **34 项通过**：目标边界和单调性、夜间集中采样与去重、缺测及覆盖门槛、电量回放、旧 JSON 读取、跨端评分版本、采样不足时的训练限制、感受对照版本筛选。命令为 `xcrun swiftc -O -warnings-as-errors <生产 Energy 与 Shared/Models 文件> <ActivityModels/AppPreferences/UserFeaturesState/EnergyInsights 依赖> <从 RecoveryHabits 提取的模型定义> <临时检查入口> -o <临时可执行文件>`，随后执行；使用合成数据，不在仓库保存个人健康数值。
- 真机签名构建：`xcodebuild -quiet -project BodyEnergy.xcodeproj -scheme BodyEnergy -destination 'generic/platform=iOS' -derivedDataPath <临时目录>/device-build -allowProvisioningUpdates build` 通过，包含 iPhone、Watch 及 Widget。两个 App 的 `codesign --verify --deep --strict <App路径>` 通过。保留已有的 iPad 屏幕方向构建警告；没有修改相关配置。首次使用的展开控件在 watchOS 不可用，已改为两端支持的静态说明后重新构建通过。
- 分别用 `xcrun devicectl device install app`、`device process launch` 和 `device info apps --bundle-id <BundleID>` 验证 iPhone 16 Pro Max / Apple Watch Ultra 2：两端均安装、启动成功，应用版本均为 `1.0.0 (6)`；评分规则版本为 **v5**，与应用版本号区分。
- 临时读取两端 App 偏好文件，仅核对版本、时间和状态：两端最新本地健康快照及电量账本均为 v5，Watch 当前接收包也为 v5；手机最新发送时间与手表记录的接收包发送时间一致，接收发生在本轮安装之后。未将真实健康数值写入本文。
- 本轮未逐页检查两端实际屏幕排版，未重新验证 Watch → iPhone 的实时传输、长期后台稳定性或带独立人体标签的预测表现。新旧评分变化包含规则调整影响，不能视为生理改善或准确率提升。
- `git diff --check` 通过；临时检查代码、健康数据副本、构建目录和日志在验收后清理。保留已有无关改动，未暂存、提交、推送或发布。

### v5 两端评分不一致修复（2026-10-29）

- 真机复现：两端评分版本相同，手机与手表的历史覆盖和晨间基线不同。手表已接收手机数据包，却因本机查询晚约一秒而保留另一套电量。仅核对版本及收到消息不足以证明评分一致，上一轮验收未覆盖这一点。
- 修复 `WatchSyncPayload.prefersPhoneScore`、`WatchConnectivityManager.apply` 和 `AppStore.applySyncedInsights`：采用上述手机结果优先窗口，移除当前明细对已选中结果的二次时间拒绝；本机完成刷新后仍重新应用选中评分到当前明细和小组件。评分公式、算法版本和既有历史保持不变。
- **21 项同步回归通过**。使用生产模型及从生产代码提取的接收/本机刷新方法体，替换传输、存储和 WidgetKit 边界为临时测试接收器；覆盖查询时差、重复本机刷新、当前明细及小组件回写、独立本机包保留、旧版本不获得手机优先权、重发不延长窗口、过期回退、重新连接、新睡眠周期与压力独立更新。命令：`xcrun swiftc -O -warnings-as-errors <生产 Energy/Shared 模型及依赖> <临时接收器与检查入口> -o <临时可执行文件>`，随后执行。
- 两端真机签名构建及 `codesign --verify --deep --strict` 通过。首次手表安装遇到 CoreDevice 4000 / 隧道超时；用户解锁并恢复连接后，两端均完成安装和启动，版本为 `1.0.0 (6)`。
- 实机比对完成：首次刷新后，两端当前电量、恢复、计算时间、电量账本和同步包时间一致，Watch 小组件共享存储也一致。随后重启 Watch 并确认本机查询时间推进，选中的评分仍来自手机；其账本与手机相同计算时间的历史记录匹配，接收时间记录对应选中的包，当前分数及小组件仍一致。独立本机包继续保留，未覆盖显示中的评分。
- 比对按同一计算时间/同步包进行；手机在传输过程中继续计算时，最新发送包不一定已经送达手表，不能要求非同时读取的快照逐字段相等。本轮核对持久化状态及界面绑定路径，未逐页截屏验收，也未覆盖长时间离线和全天后台传输。临时接收器、检查入口、健康数据副本、构建缓存和日志在完成后删除；未暂存、提交或推送。
- **清理：**已退出调试器，删除本轮临时构建目录、调试脚本和复制到 Mac 的设备偏好文件；设备上的 App 及用户数据保留。

### v5 手表独立计算的历史同步（2026-10-29）

- **33 项针对性回归通过**。合成数据先复现完整历史与 5 天本机历史的恢复偏差，再核对导入手机历史后的晨间恢复、活动换算及完整电量账本；还覆盖新增本机活动、下一夜计算、滚动日期窗口、睡眠目标变更、去重、版本/时区/时效、非法及空包、旧 JSON、缓存保存、迟到包和手表回传不携带整份手机历史。单独编译修改前的生产评分文件作为对照，确认未导入历史时手机计算结果保持一致。
- 检查命令：`xcrun swiftc -O -warnings-as-errors <生产 Energy/Shared 模型及依赖> <从生产接收/发送方法提取的缓存检查器> <临时检查入口> -o <临时可执行文件>`，随后执行；修改前对照额外传入 `-D LEGACY`。本轮不保留临时测试代码和 fixture。
- 真机签名构建沿用上方 `xcodebuild ... -destination 'generic/platform=iOS' ... -allowProvisioningUpdates build`，iPhone/Watch 及 Widget 构建成功；两个 App 的 `codesign --verify --deep --strict` 通过，仍仅有已有 iPad 屏幕方向警告。两端分别完成安装、启动和版本查询，均为 `1.0.0 (6)`，计算规则仍为 v5。
- 实际手机发送包携带 24 个合格夜摘要、49 个睡眠区间、28 个活动日；手表缓存与该包历史内容完全相同。历史 JSON 约 7.9 KB，实际整个同步包约 28.4 KB，经现有同步通道成功收到；没有增加文件传输或后台组件。
- 核对 `watch.outgoing.health.payload.v1` 中明确标为手表本机采集的结果：晨间有效基线从 5 夜补齐到 22 夜，活动校准从 8 日补齐到 28 日；晨间恢复与手机一致，活动换算一致（日能量汇总仅有约 `1e-13` 的浮点差）。当前取整电量相同，账本的剩余差值恰好等于两次计算间隔对应的清醒消耗，活动/压力/睡眠/静息各项一致。此次检查独立本机输出，不仅核对选中的手机显示结果。
- 重启验收已补齐：电脑自动重启遇到 CoreDevice 4000 后，用户关闭并重新打开手表 App。北京时间 13:38:29 生成新的 `appleWatch` 本机 v5 结果，13:38:30 完成读取；使用的历史仍为 13:29:23 的缓存，最后一次手机接收时间为 13:29:46，此次刷新没有收到新手机包。最新本机快照所用历史与持久化缓存一致，晨间恢复及 22 夜基线、28 日活动校准与缓存对应手机结果一致。相对九分钟前的手机结果，电量变化完全由新增本机活动消耗和经过的清醒时间解释，未冻结旧分数。
- 验证边界：已完成缓存持久化、App 重启后的独立计算及无新手机包时继续更新的实机核对；未实际关闭无线连接进行多日离线测试，也未覆盖逐页界面及长期后台传输。不能把此次检查说成真实断连或生理预测准确率验收。
- `git diff --check` 通过；临时测试代码、fixture、二进制、构建缓存、日志和设备健康数据副本均在验证后删除。保留用户已有改动，未暂存、提交或推送。
