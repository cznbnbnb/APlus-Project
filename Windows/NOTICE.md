# APlus Project for Windows

Copyright (c) 2026 cznbnbnb

## 许可范围

本仓库中由作者新增的 Windows 代码、修改和文档适用 [MIT + NO CLAUDE 1.0](LICENSE)。许可允许符合条件的个人和组织使用、修改、分发及商用。第 2 条列明被排除的 Anthropic 主体、相关系统及转授权限制。分发时须保留许可和排除条款。完整条件以英文原文为准。

Windows 版沿用 [APlus Project for Mac v2.13.8](https://github.com/cznbnbnb/APlus-Project/tree/383c09786f87747d15669465663dc31fd3cd43b4) 的 Swift 核心、测试、示例、图标、界面参考、Agent 指引和共享数据。已在上游发布的原始内容继续适用其 [MIT 许可](Licenses/aplus-project-mac-mit.txt)。对于移植的文件，新增限制仅适用于 Windows 版新增的部分。

## License scope

The [MIT + NO CLAUDE License 1.0](LICENSE) covers the author's original Windows contributions, including additions to adapted files. Material previously released in [APlus Project v2.13.8](https://github.com/cznbnbnb/APlus-Project/tree/383c09786f87747d15669465663dc31fd3cd43b4) remains available under its [original MIT license](Licenses/aplus-project-mac-mit.txt). The Windows license does not change the terms of upstream or third-party material.

## Third-party components

| Component | License or notices |
| --- | --- |
| [WinSparkle 0.9.4](https://github.com/vslavik/winsparkle/releases/tag/v0.9.4) | [MIT and third-party notices](Licenses/winsparkle.txt) · [Expat](Licenses/winsparkle-expat.txt) |
| [LZFSE 1.0](https://github.com/lzfse/lzfse/tree/lzfse-1.0) | [BSD](Dependencies/lzfse-lzfse-1.0/LICENSE) · Licenses/lzfse.txt in builds |
| [lark-cli 1.0.99](https://github.com/larksuite/cli/releases/tag/v1.0.99) | [MIT](Dependencies/lark/LICENSE) · Licenses/lark.txt in builds |
| .NET | [License](Licenses/dotnet.txt) · [Third-party notices](Licenses/dotnet-third-party.txt) |
| Swift | [Swift](Licenses/swift.txt) · [Core libraries](Licenses/swift-corelibs.txt) |

The source repository contains no precompiled runtimes. The build uses the Swift toolchain, Microsoft runtime files and .NET distribution under their respective terms.
