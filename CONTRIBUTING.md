# 维护同一款产品

每次变更都让另一端能看出用户会体验到什么变化。使用 [PRD](docs/PRD.md) 里的模块名。Mac 与 Windows 可以分次交付，完成度分别记录。Windows 构建与实测见[专门说明](Windows/README.md)。

## 谁负责什么

- 主维护端在同一分支更新 Swift 核心、AppKit、WPF、产品规则、设计与测试。修改跨端规则时，先在 [Sources](Sources/) 找共享实现。Windows 的[编译清单](Shared/SwiftSources.txt) 只列文件名，构建脚本直接读取它们。
- Windows 端从同一个 main 获取代码，编译完整程序，在 Windows 实机验证，修复平台特有问题，提交本机证据。若发现通用逻辑不对，用最小项目和预期结果向主维护端反馈。禁止只在 Windows 视图里重算一套排期。
- 每次使用短分支，如 `codex/windows-replay-dpi`，以 PR 合回本仓库。避免长期分叉。旧仓库只保留[历史问题](Windows/Verification/2.13.8.1/README.md)的讨论与复现材料。验收记录独立于代码版本。测试通过再逐项更新，不能因为合仓提高验收版本。

## 功能或修复

1. 用合成项目重现。写清入口、触发操作、原结果、期望结果和不能改变的行为。数据变动要说明旧文件怎样读取、预览、撤销和恢复。
2. 修改实现与测试。选区、日期、关键路径和云同步应从同一模型获取结果。修复后同时跑失败路径。涉及密钥或云端时只用模拟服务和隔离资料库。
3. 同步更新 [PRD](docs/PRD.md) 和 [文件规则](docs/Contract.md)。界面变化时按[图册流程](docs/Visual.md)重绘，更新 [设计参数](Shared/Design.json) 和 [对照页](docs/Compare.html)。请勿把真实项目、账号、内部表格、机器路径或用户截图放进仓库。
4. 兼容性测试使用 [共享样例](Shared/Fixtures/) 和 [期望结果](Shared/Expected.json)。修改命令时同步 [能力清单](Shared/Capabilities.json)、手册与 [Agent 指引](Skills/aplus-project/SKILL.md)。改规则时单独说明参考输出变化的原因，未经审查不能自动重录期望结果。

## 每个产品版本

在 [更新日志](CHANGELOG.md) 顶部加一节。标题为三段数字版号和一句结论，下一行列出受影响的模块，正文包含用户能感知的变化及可重复的复测过程。内测构建号不另造历史版本。将版本与 [Info.plist](Packaging/Info.plist)、[Windows 工程](Windows/APlus.csproj)、[Windows CLI](Windows/Engine/Windows.swift)、手册、PRD 及能力清单同时核对。安装程序从工程读取版本。

```md
## X.Y.Z · 改进内容

模块 EDIT GANTT
- 哪个入口在什么情况下有了怎样的变化。
- **复测**　准备条件、动作、预期结果和边界。
```

## 发布前核验

- 任意系统可用 `python3 Tools/sync.py --check` 核对版本、模块、样本、主题和文档链接。`python3 Tools/sync.py --since X.Y.Z` 可预览上一版之后的改动。
- Mac 在干净源码目录执行 `./release.sh`。它会构建、核验签名并验证原生交互、CLI、排期和发布包。第一次需获取构建脚本锁定的飞书组件。需要的开发工具见 [README](README.md#构建与测试)。
- 两端分别以自己的 CLI 运行 `python3 Tests/parity.py --cli <路径>`。核对中文路径、文件回读和真实截图。Windows 的 [验收记录](Windows/status.json) 仅由 Windows 实测更新。
- 只发布审阅过的文件。以产品版号打 `vX.Y.Z` 标签，提供单目录 `APlus-Project-Source.zip`、`APlus-Project-Source.zip.sha256` 和两个提示词文件，保持最新下载地址可用。发布说明指向该标签下的文档和测试结果。明确各平台提供的是源码、参考材料还是安装包，列出未验证功能。

## 许可与分发

请先阅读 [MIT + NO CLAUDE 1.0](LICENSE)。仅提交你有权按该许可提供的内容。发布源码、应用、命令行工具或 Windows 移植版时，请随包附上完整的 LICENSE，保留第 2 节限制。第三方组件保留各自的许可和署名。
