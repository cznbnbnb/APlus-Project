# APlus Project for Windows

本地项目排期工具，支持任务分级、依赖关系、甘特图、关键路径、试排、历史回放和飞书同步。可以用图形界面编辑计划，也可以通过命令行或 AI 助手操作同一份 `.aproj` 文件。

**Windows 11 x64 · 2.13.8.1**　[使用说明](Windows使用说明.md) · [本轮修改与复测](Verification/2.13.8.1/README.md) · [移植基准](Verification/2.13.8/README.md) · [Mac 版](https://github.com/cznbnbnb/APlus-Project) · [MIT + NO CLAUDE 许可](LICENSE)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Verification/2.13.8/evidence/showcase-dark.png">
  <img alt="Windows 版甘特图中的试产计划、任务依赖和关键路径" src="Verification/2.13.8/evidence/showcase.png">
</picture>

## 从源码运行

源码仓库不含编译好的程序。请在 Windows 11 x64 上准备 PowerShell 7、.NET 10 SDK、[Swift 6.4.4 及其运行库](https://www.swift.org/install/windows/)、Visual Studio 2022 的 x64 C++ 构建工具和 Windows SDK。确保 `dotnet` 和 `swiftc` 可在终端执行。在仓库根目录运行以下命令。

```powershell
pwsh -NoProfile -File .\build.ps1
& ".\Dist\APlus Project\APlus Project.exe"
```

首次构建需要恢复 NuGet 包，并从 larksuite/cli 下载 Windows x64 版 lark-cli 1.0.99。脚本对压缩包和程序分别校验 SHA-256。离线环境可提前恢复 NuGet 缓存，并将[官方压缩包](https://github.com/larksuite/cli/releases/download/v1.0.99/lark-cli-1.0.99-windows-amd64.zip)中的 `lark-cli.exe` 放入 `Dependencies/lark/`。若 Swift 运行库不在默认目录，请附加 `-SwiftRuntimeDir '实际的 Runtimes\6.4.4\usr\bin 路径'`。

首次运行可打开首页的「交付评审示例」，在「分析」里开始试排，改变工期并观察交付日。格式 5 支持自定义字段、选项和交付版号。若还需用 2.9.2 打开原项目，请在启用这些功能前另存副本。

## 测试和打包

```powershell
pwsh -NoProfile -File .\build.ps1 -Test -Package
```

- 已打开旧版时，附加 `-OutputRoot "Dist\2.13.8.1"` 即可输出到独立目录，避免覆盖运行中的文件。
- `-Test` 需要 Python 3 和 Windows 桌面会话。它在独立的临时项目库中验证命令行、跨平台文件、升级、排期、飞书模拟和 WPF 交互。
- `-Package` 需要 WiX 5.0.2。安装包、便携 ZIP 和校验值生成在 `Dist/`。便携包请完整解压。
- `-UseBundledEngine` 适合已有本地构建、只改动界面时使用。它复用本机的 Swift 程序与运行库，跳过 Swift 编译和 Swift 模拟测试。
- 开发工作区在仓库同级的 `.tools/` 中提供工具链时，脚本会优先使用其中的 .NET、Swift 和 WiX。

## 项目结构

桌面界面使用 .NET 10 WPF，在本机启动独立的 Swift 排期进程。两端通过标准输入输出传递 JSON。移植基准为 [Mac v2.13.8](https://github.com/cznbnbnb/APlus-Project/tree/383c09786f87747d15669465663dc31fd3cd43b4)。

| 目录 | 用途 |
| --- | --- |
| Engine | 从原版 Swift 移植的排期、SQLite 项目库和命令行。Desktop.swift、Workspace.swift、Rendering.swift 和 Windows.swift 负责 Windows 适配 |
| Native | Windows SDK 的 SQLite、系统 SHA-256、进程互斥和 LZFSE 压缩接口 |
| SwiftRuntime | 构建时生成的 Windows x64 排期程序与运行库 |
| Dependencies | 构建所需的 [lark-cli 1.0.99](https://github.com/larksuite/cli/releases/expanded_assets/v1.0.99) Windows x64 组件和 [LZFSE 1.0](https://github.com/lzfse/lzfse/tree/lzfse-1.0) |
| Tests | 原项目 Python 与 Swift 回归用例。Swift 测试中的辅助程序查找路径已适配 Windows |
| Setup | 生成当前用户安装包、便携 ZIP 和 SHA-256 清单 |
| Dist | 编译发布目录，重新构建时生成 |

应用运行不需要开发工具。测试用临时项目库，不调用用户已登录的飞书账号。程序仅在用户明确选择安装 Agent 工具后，才写入用户目录下的技能和启动脚本。MSI 注册开始菜单和 .aproj 的打开方式，保留已有的个人项目库。

## 开发注意事项

- `Engine/main.swift` 分派普通命令和供 WPF 进程使用的 `--desktop`。常规命令通过 `aplus-project.exe capabilities` 查看。
- 编辑后按修订摘要比较并保存。文件在此期间被改动时，按固定 ID 进行三方合并。项目路径与版本库关联。不能只备份 SQLite 文件而遗漏草稿和独立项目。
- WPF 的 `--test-ui` 仅用于指定全新、独立的 `APLUS_PROJECT_HOME` 和测试输出目录。它会写测试文件。不要指向真实项目目录。
- 发布包未做 Windows 代码签名。测试范围与已知差异见[验收记录](Verification/2.13.8/README.md)。

## 许可

Windows 版新增内容采用 [MIT + NO CLAUDE 1.0](LICENSE)。除第 2 条界定的 Anthropic 等被排除方外，其他人可免费使用、修改、分发和商用，须保留版权声明、许可及排除条款。该许可按[开放源代码定义第 5 条](https://opensource.org/osd)属于源码公开许可。原有 Mac 代码和第三方组件保留各自许可，详见 [NOTICE](NOTICE.md)。

The Windows contributions are source-available under [MITNC-1.0](LICENSE). Commercial use is permitted for non-excluded parties, subject to the license terms. Upstream and third-party rights are preserved.
