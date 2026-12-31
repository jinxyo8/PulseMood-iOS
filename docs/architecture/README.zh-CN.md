# 架构

[English](README.md)

## 原则

- **只在本地。** 读取、计算和存储都在 iPhone 上完成，没有服务器，也没有联网代码。
- **只读不写。** 应用只向 HealthKit 请求读取权限。
- **相同输入，相同输出。** 计算不使用时钟、随机数或文件。报告会写明生成它的参数。
- **不猜测。** 缺失的数据如实报告为缺失，绝不填补间隔，也从不声称知道缺失的原因。
- **没有第三方代码。** 只使用 Swift 和 Apple 的框架。

## 组成部分

| 部分 | 依赖 | 作用 |
| --- | --- | --- |
| `PulseMoodCore` | Foundation | 数据类型、清洗、统计、审计、校准摘要、报告和说明 |
| `pulsemood-audit` | `PulseMoodCore` | 命令行工具，用虚构数据或快照文件生成报告 |
| `pulsemood-simulation` | `PulseMoodCore` | 命令行工具，用虚构历史测试[渐进变化](../algorithms/gradual-change.zh-CN.md)和[夜间恢复](../algorithms/overnight-recovery.zh-CN.md)的规则 |
| `PulseMoodIngestion` | HealthKit、`PulseMoodCore` | 把健康数据转换为快照 |
| `PulseMoodStore` | SwiftData、`PulseMoodCore` | 保存设备上的记录 |
| `PulseMood` | SwiftUI、Charts、以上软件包 | iPhone 应用 |
| `PulseMoodUITests` | XCTest | 在模拟 iPhone 上运行的按钮测试 |

核心部分不使用 Apple 专有框架，因此测试可在 Linux 上约一分钟内完成。原因见 [ADR-0003](../decisions/ADR-0003-platform-free-core.zh-CN.md)。

## 从健康数据到报告

1. **读取。** `HealthKitReader` 以 30 天为一段，读取截至最近一个午夜的完整日期。结果是 `HealthSnapshot`，一份不会再改变的固定副本。
2. **准备。** `PreparedData` 去除设备之间的重复数据，找出每个夜晚，确定每一刻所在的时区，并为每个 HRV 读数标注情境和可能的排除原因。
3. **审计。** `AuditEngine` 据此生成只含汇总数字的 `AuditReport`。
4. **摘要。** `AuditEngine.calibration` 生成可以分享的简短摘要。
5. **展示。** 应用显示报告、说明和分享菜单。

第 2、3 步的规则见[数据审计](../algorithms/data-audit.zh-CN.md)，第 4 步见[校准摘要](../algorithms/calibration-summary.zh-CN.md)。

## 设备上的记录

记录保存读取了什么，以及首次看到的时间。只有用户同意后才会存在。“趋势”标签页只使用这份记录。核心中的 `RecordSync` 逐个类型决定要做什么：

1. **继续。** 向 `HealthKitReader` 询问自上次位置以来新增或删除的数据，每一批与新的位置一起保存。
2. **检查权限。** 如果某种类型完全无法读取，它的记录会保留，但标为不可使用。
3. **比对。** 每七天查找一次“健康”中已不存在的记录。
4. **清理报告。** 已删除的数据也会从保存的报告中移除，之后才会再次显示报告。

`DailyValues` 用记录计算每晚或每天的一个值，或说明没有数值的原因（[规则](../algorithms/baselines-and-trends.zh-CN.md)）。它只读取一次记录，并按顺序逐日计算。随后 `Baselines` 给出每种信号在某一天之前的通常水平，以及当天与之相比如何。`Assessments` 评定该值和比较的可靠程度，并给出原因。`GradualChanges` 提示最近一个月比之前两个月偏高或偏低的信号。`Trends` 选择屏幕上的用词，`TrendsKeeper` 在主线程之外计算，并丢弃因之后的变化而过时的结果（[显示规则](../algorithms/trends-screen.zh-CN.md)）。这些内容都不保存。

核心只通过两个协议接触“健康”和存储，因此测试可以在没有 Mac 的情况下，让同步在每一步中断。原因见 [ADR-0004](../decisions/ADR-0004-on-device-record.zh-CN.md)。

## 存储内容

`LocalStore` 只保存一份 `SavedAudit`：快照、读取时间，以及之后是否有读取失败。文件使用完全数据保护，iPhone 锁定时无法读取，并且不进入备份。

| 新的读取 | 结果 |
| --- | --- |
| 成功 | 整体替换快照，新旧读数绝不混合 |
| 没有返回任何数据，或读取失败 | 保留上一份报告，在每个界面标为旧报告，重启后仍然如此 |
| 缺少以前有过的类型 | 替换报告，说明缺少哪些类型，并下调需要它们的结论 |

`RecordStore` 把记录保存在单独的文件夹中，保护方式相同，内容包括读数、删除标记、每种类型的读取位置和设置日志。**删除已保存的数据** 会将两者一并清除。如果中断，会先完成删除，再打开其他内容。

虚构数据从不写入磁盘，也不能作为校准摘要分享。

## 语言

应用使用 iPhone“设置”中为它选择的语言。界面文字在 `Localizable.xcstrings` 中，报告和说明的双语文字在 `PulseMoodCore` 中。

## 已计划，尚未实现

以下内容影响了设计，但目前应用中没有运行相关代码：

- **iPhone 上的小组件**：[Apple Watch 应用](../algorithms/apple-watch.zh-CN.md)及其表盘已实现，只显示 iPhone 发来的内容。
