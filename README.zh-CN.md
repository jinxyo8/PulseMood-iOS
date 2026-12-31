# PulseMood

[English](README.md)

一款隐私优先的 iPhone 应用，用来弄清你自己的 Apple 健康历史数据能说明什么、不能说明什么。所有计算都在手机上完成。

> **这不是医疗器械。** PulseMood 不诊断、治疗或监测任何疾病。如果你担心自己的健康，请咨询医生。

| 概览 | 趋势 | 覆盖率 | 可行性 | 校准摘要 |
| --- | --- | --- | --- | --- |
| ![概览界面](docs/images/overview.zh-CN.jpg) | ![趋势界面](docs/images/trends.zh-CN.jpg) | ![覆盖率界面（英文）](docs/images/coverage.en.jpg) | ![可行性界面](docs/images/feasibility.zh-CN.jpg) | ![校准摘要](docs/images/calibration.zh-CN.jpg) |

所有截图均使用虚构数据。

## 为什么做这个

Apple Watch 只是偶尔记录一次心率变异性（HRV）。许多应用却用这少量读数给出一个看似确定的每日评分。PulseMood 先退一步：你的数据究竟多久记录一次，有多少可用，又能如实支持哪些功能？后续功能只建立在这项检查允许的范围内。

## 当前进度

当前版本是一个**数据审计和校准工具**。它不评估恢复情况，不检测压力，也不发送提醒。

| | 状态 |
| --- | --- |
| 读取 90、180 或 365 天的健康历史，只读不写 | 可用 |
| 报告采样、间隔、覆盖率，以及它们能支持什么 | 可用 |
| 点按任意一行或分区可查看说明 | 可用 |
| 标明旧报告和不完整的报告，并保留上一份有效报告 | 可用 |
| 预览一份可自行选择分享的简短校准摘要 | 可用 |
| 在你同意后，在设备上保存读取过的数据 | 可用 |
| 英文和简体中文 | 可用 |
| 根据这份记录显示个人基线与趋势 | 可用，规则是暂定的 |
| 恢复结果、呼吸练习、提醒、心情记录、带表盘的 Apple Watch 应用 | 已实现，并在模拟设备上测试；尚未在真实设备上试用 |
| 日间负荷、小组件 | 计划在之后实现 |

“可用”表示自动化测试在模拟的 iPhone 上通过，并且已在一台真实 iPhone 上试用。尚待检查的内容见[路线图](docs/roadmap/README.zh-CN.md#接下来)。

## 读取哪些数据

HRV（SDNN）、心率、静息心率、睡眠、运动、睡眠手腕温度、呼吸频率、步数、咖啡因、水和正念训练。允许哪些类型由你决定，应用从不请求写入。HealthKit 不会告诉应用你是否拒绝了授权，所以 PulseMood 只说“没有可读数据”，从不猜测原因。

## 运行方法

需要一台装有 Xcode 27 的 Apple 芯片 Mac，以及一部 iOS 18 或更高版本的 iPhone。

1. 克隆仓库，打开 `PulseMood.xcodeproj`。
2. 没有 iPhone 也能试用：选择一个模拟器，运行，然后点 **使用虚构数据**（Use sample data）。模拟器里没有健康历史数据。
3. 使用自己的 iPhone：选中 PulseMood 目标，打开 **Signing & Capabilities**，选择你的团队，并把包标识符（bundle identifier）改成你自己的，因为项目中的标识符属于项目所有者。
4. 运行，然后点 **读取健康数据**（Read Health data）。

使用免费 Apple 账户时，应用 7 天后无法打开，需要重新安装。Xcode 会把你的团队写入项目文件，提交代码时请不要包含这处改动。

计算部分也可以在装有 Swift 6 的 Linux 上运行：

    swift test --package-path Packages/PulseMoodCore
    swift run --package-path Packages/PulseMoodCore pulsemood-audit --days 365 --format zh

第二条命令用虚构数据生成一份报告。`--format json` 输出数据，`--summary plain` 输出校准摘要。

## 结构

| 部分 | 作用 |
| --- | --- |
| `Packages/PulseMoodCore` | 全部计算，纯 Swift。不依赖 Apple 框架，因此可在 Linux 上测试。 |
| `Packages/PulseMoodIngestion` | 读取 HealthKit 数据，生成固定快照，或分小步读取。 |
| `Packages/PulseMoodStore` | 用 SwiftData 保存设备上的记录。 |
| `App/PulseMood` | SwiftUI 应用：今天、趋势和数据。 |
| `App/PulseMoodWatch` | Apple Watch 应用。在你打开相应选项后显示最近的结果。两个应用共用的部分在 `App/Shared`。 |
| `App/PulseMoodFace` | 手表的表盘，需在手表上打开。手表应用交给它的内容由 `App/WatchShared` 处理。 |

没有使用任何第三方库。详见[架构](docs/architecture/README.zh-CN.md)。

## 方法公开

每条规则和每个阈值都有文档：[数据审计](docs/algorithms/data-audit.zh-CN.md)、[校准摘要](docs/algorithms/calibration-summary.zh-CN.md)、[基线与趋势](docs/algorithms/baselines-and-trends.zh-CN.md)、[趋势页面](docs/algorithms/trends-screen.zh-CN.md)、仍在试用的[夜间恢复](docs/algorithms/overnight-recovery.zh-CN.md)、[“今天”页面](docs/algorithms/today-screen.zh-CN.md)、[呼吸练习与提醒](docs/algorithms/breathing-and-reminders.zh-CN.md)、[角色与语气](docs/algorithms/character-and-tone.zh-CN.md)，以及[心情记录](docs/algorithms/mood-notes.zh-CN.md)。主要决策的理由见[决策记录](docs/decisions/README.zh-CN.md)。相同的输入总是得到相同的报告。

## 隐私

应用没有服务器、账户、统计分析，也没有联网代码。你的数据留在 iPhone 上，锁屏时加密，且不进入备份。除非你自己分享报告，或在 Apple Watch 上显示最近的结果，否则任何内容都不会离开手机。详见 [PRIVACY.zh-CN.md](PRIVACY.zh-CN.md)。

## 局限

- 它说明你有多少数据，不说明读数是好是坏。
- 手表记录 HRV 的时间不规律，因此永久排除持续压力监测。
- 阈值是经过推敲的默认值，没有经过临床验证。
- 较旧的手表不记录睡眠阶段，早期的夜晚会缺少部分数据。

## 参与贡献

请先阅读 [CONTRIBUTING.zh-CN.md](CONTRIBUTING.zh-CN.md)。切勿在代码、议题或截图中发布真实的健康数据。安全问题请按 [SECURITY.zh-CN.md](SECURITY.zh-CN.md) 中的方式报告。

## 许可证

版权所有 2026 jinxyo8，采用 [Apache License 2.0](LICENSE) 授权：只要保留声明并说明你的改动，就可以使用、修改和分享代码。代码不附带任何担保。许可证以英文原文为准。
