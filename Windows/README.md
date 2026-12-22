# 把同一个 APlus Project 带到 Windows

**这份包提供 macOS 源码和 Windows 复原依据。Windows 程序、安装包及实机验收仍待完成。**

**分发许可**　从本次发布起，Windows 源码和安装包需附带[项目许可](../LICENSE)并保留第 2 节。打包飞书组件时还应附上[它的原始许可](../Packaging/lark-cli-LICENSE.txt)。

**2.13.10**　[回放区间](../docs/visual/replay-range.png)按项目的两次前台打开划分，区分 AI、人工和脚本修改。[报告](../docs/visual/replay-report.png)和[播放页](../docs/visual/replay-dates.png)都能调节宽度。同步测试应覆盖字段连续改名、稳定字段 ID、云端独立修改保护。用命令 `python Tools/sync.py --since 2.13.9` 查看这一版的完整验收要求。

**2.13.9**　按[甘特图手柄](../docs/PRD.md#gantt--甘特图)和[连线选择](../docs/visual/dependency-selected.png)检查操作。用命令 `python Tools/sync.py --since 2.13.8` 提取本次差异。

**版本追溯**　[从 2.9.2 到 2.13.8 的 13 条需求和验收场景](Sync-2.13.8.md) 包含每版 PRD、历史画面和当前效果。直接用 `python Tools/sync.py --since v2.9.2-r1` 预览。

## 给使用者

1. 在 Windows 下载[最新源码包](https://github.com/cznbnbnb/APlus-Project/releases/latest/download/APlus-Project-Source.zip)，先解压。在编程助手中打开解压后的 APlus-Project 文件夹。
2. 第一次告诉助手「请阅读根目录的 [WINDOWS-PROMPT.txt](../WINDOWS-PROMPT.txt) 并完整执行，交付经过实测的 Windows 安装包。」
3. 下次在**已有 Windows 工程**里告诉助手「按 [WINDOWS-SYNC.txt](../WINDOWS-SYNC.txt) 同步到最新稳定版，保留我的本地修改和验收记录。」

两条指令都可单独交给助手。第二条会指导助手取新版、核对进度、编写缺少的功能并测试。不要把新源码包直接解压覆盖旧工程。若先想看看界面，在解压目录里双击 [docs/Compare.html](../docs/Compare.html)，也可以直接在线翻[图册](../docs/Visual.md)。

## 给实施者

优先在同一仓库的 `Windows/` 维护 Windows 源码。已有独立 Windows 仓库时保留其结构，把 Mac 发布包解压到独立参考目录。只在 Windows 工程里维护一份 [status.json](status.json)。原始包内的空白记录仅供首次初始化。相同文件名不代表已同步，不要用 Mac 版号推测 Windows 完成度。

| 对照目标 | 权威材料 | 验收方式 |
| --- | --- | --- |
| 交互和默认状态 | [PRD](../docs/PRD.md)、[更新日志](../CHANGELOG.md)、[使用手册](../README.md) | 逐项重放复测步骤，后续版本覆盖旧行为 |
| 界面 | [视觉规范](../docs/Visual.md)、[尺寸与配色](../Shared/Design.json)、[Windows 图标](../Shared/APlusProject.ico) | 用同一份 [Showcase](../Shared/Fixtures/Showcase.aproj) 做 34 个场景中的主工作区，按图册重放其他场景 |
| 文件与排期 | [数据规则](../docs/Contract.md)、[Mac 核心](../Sources/Plan.swift)、[期望结果](../Shared/Expected.json) | 七个文件、五代格式和变更后的交叉回读 |
| AI 与同步 | [命令清单](../Shared/Capabilities.json)、[Agent 指引](../Skills/aplus-project/SKILL.md)、[并发测试](../Tests/ConcurrentEditing.swift) | 真正调用 CLI，核对界面、版本冲突、预演和失败回滚 |
| 飞书 | [绑定及回填](../Sources/FeishuBase.swift)、[测试](../Tests/FeishuBaseTests.swift) | 模拟账号离线测试。真实服务仅在指定测试表和单独授权下验收 |

### 推荐实现顺序

- **先能交换真实文件**　完成数据模型、日历、排期、ID、层级、CLI 和历史。测试五代文件，重点校验 [2.13 说明](../docs/APlus-Project-2.13.md) 中的字段标识与旧版保护。支持通过 `APLUS_PROJECT_HOME` 隔离测试数据，默认写入当前账户的应用数据目录。源目录、安装目录和用户数据分开。
- **再做主界面**　同一可视行模型驱动表格与甘特图。常规视图按 23 DIP 行高起步，绘制可见区。选区、滚动、标签拆合、输入法、主题和局部撤销在真窗口上验证。不要为每个时间单元创建重型控件。
- **补齐完整流程**　导入预览、映射模板、回填、建议组、试排、PDF 与 Excel、Agent 命令、飞书登录和后台同步。将 macOS 的 AppKit、Keychain、系统工具和包路径逐项换成 Windows 本地实现，不能复制 Mac 可执行文件、签名或用户账号。
- **最后交付**　生成 Windows x64 安装包和校验值。用不装开发工具的环境检查安装、升级、启动、打开中文路径、文件关联、CLI 调用、双击打开、异常恢复与卸载保留用户文件。披露签名及实测状态。

### 平台习惯

| 意图 | macOS | Windows 目标 |
| --- | --- | --- |
| 上插同级任务 | ⌘ Enter | Ctrl + Enter |
| 直接编辑日期 | F2 | F2 |
| 打开日期弹窗 | 双击或回车 | 双击或回车 |
| 搜命令、搜任务 | ⌘ K、⌘ F | Ctrl + K、Ctrl + F |
| 降级、升级 | ⌥ →、⌥ ← | Alt + →、Alt + ← |
| 整体缩放、复位 | ⌘ 滚轮、⌘ 0 | Ctrl + 滚轮、Ctrl + 0 |
| 只调时间刻度 | ⌥ 滚轮 | Alt + 滚轮 |
| 横向观察 | Shift + 滚轮、中键拖动 | 保持一致 |
| 标签切换、关闭 | Control + Tab、⌘ W | Ctrl + Tab、Ctrl + W |
| 新建、独立窗口 | ⌘ N、⇧⌘ N | Ctrl + N、Ctrl + Shift + N |

采用 Windows 自己的窗口按钮、文件对话框、字体和输入法。相同的是内容层级、文字、色彩、行距、交互结果和默认项。Windows 系统或输入法占用组合键时给出本地替代键，同时更新菜单、底栏和帮助。

### 每次更新都从验收记录开始

在**新版参考目录**用 Python 3.9 或更高版本运行。脚本只读本地文件，不需要联网或安装第三方 Python 包。

```powershell
python Tools/sync.py --check
python Tools/sync.py
python Tools/sync.py --since 2.8.4
```

第一条检查参考包，第二条按各模块的实际记录列待办，第三条假定已通过 2.8.4，预览之后的变化。若 Windows 代码在另一文件夹，用下面的示例代替第二条，按实际路径调整。重新取包后务必继续用同一份验收记录。

```powershell
python Tools/sync.py --status "D:\Dev\APlus-Windows\Windows\status.json"
python Tests/parity.py --cli "D:\Dev\APlus-Windows\Windows\out\aplus-project.exe"
```

- 每个模块独立填报。没有验证时填 `null`。有可复查证据时可用 `"GANTT": {"version": "2.9.2", "evidence": "Windows/Checks/2.9.2/GANTT.md"}`。示例路径须替换成实际测试报告。写明验证环境、步骤、结果、截图及尚存差异。
- `verifiedThrough` 指**全部模块**都验收过的最后版本。只有所有模块均已核实并记录等于或晚于该版本时才推进。若某模块未改，复核相关测试后可引用既有证据。更新版本后重新跑清单。空清单只证明日志无差异，仍需确认目标系统的回归结果。
- `--since` 仅供预览，不写进度。早于最早记录的工程先做全量核查。若新版新增模块，先将新字段以 null 补到原记录里，保留其他字段。请勿按发布日期或文件修改时间自动写入完成状态。
- 运行 [跨端回读](../docs/Contract.md) 并交换七份样例。Mac 生成的图和数据仅作参照，Windows 必须用真正构建的程序出图、读写、测试。

### 简短交付格式

```text
本次对齐的产品版本和发布标签
已通过的模块、测试环境及证据
未通过或待授权的功能和影响
安装包、校验文件及下一次同步入口
```
