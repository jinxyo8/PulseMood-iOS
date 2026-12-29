# 参与贡献

[English](CONTRIBUTING.md)

感谢关注。欢迎通过议题（issue）报告问题、提问或指出方法上的错误。

本项目采用 [Apache License 2.0](LICENSE)。除非你另有说明，你提交并希望收录的内容也采用同一许可证。较大的改动请先提交议题。

## 切勿发布健康数据

Git 和 GitHub 会保留旧版本，之后再删除也无法真正清除。

- 不要发布真实读数、报告、校准摘要、健康数据导出文件或你自己结果的截图。这包括代码、议题、拉取请求和日志。
- 请使用虚构数据。在应用中点 **使用虚构数据**；在代码中使用 `SyntheticData`。
- 每张截图都必须显示“这是虚构数据，不是你的数据。”，或来自自动测试。
- 不要提交签名团队、证书、描述文件、密钥或 `.env` 文件。

`.gitignore` 和 Core 工作流中的一项小检查可以拦住最常见的失误，但不能代替你自己检查改动。

## 分支

| 分支 | 用途 |
| --- | --- |
| `main` | 始终可以构建并通过测试，只通过拉取请求修改 |
| `feature/*` | 新功能 |
| `fix/*` | 修复问题 |
| `spec/*` | 算法和设计文档 |
| `qa/*` | 测试计划和测试，只使用虚构数据 |

每个拉取请求只做一件可以单独审查的事。是否合并由所有者决定。

## 测试

    swift test --package-path Packages/PulseMoodCore
    swift test --package-path Packages/PulseMoodStore   # 仅限 Mac

| 检查 | 运行环境 | 何时运行 |
| --- | --- | --- |
| Core result | `ubuntu-24.04` | `Packages/PulseMoodCore` 或其工作流有改动 |
| App result | `macos-26` 和 `macos-15` | 按钮测试和存储测试。应用代码、软件包源码、项目文件或其工作流有改动 |
| Build with Xcode 27 | `xcode-27` | 同上。不设为必需，因为这类机器经常没有空闲 |

前两项检查在每个拉取请求上都会启动，如果对应部分没有改动会很快通过。由于 [GitHub 的 Xcode 27 机器存在问题](https://github.com/actions/runner-images/issues/15553)，按钮测试目前使用 Xcode 26 和 iOS 26。如果 GitHub 没有空闲的 Mac，请稍后重新运行。新规则需要测试，阈值两侧都要覆盖。若想了解某项改动对读取设备上的记录的速度和内存有何影响，可在你的分支上手动启动“Measure reading”工作流。需要真实 iPhone 的部分见 [iPhone 检查清单](docs/testing/iphone-checklist.zh-CN.md)。

## 修改方法

阈值和公式记录在 `docs/algorithms` 中。请在同一个拉取请求中同时修改文档和代码。较大的改动需要在 `docs/decisions` 中添加决策记录。

应用中的措辞保持中立：只描述数据，从不诊断。所有文字都有英文和简体中文版本。
