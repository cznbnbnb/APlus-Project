# APlus Project 2.13.13

用紧凑表格和甘特图排项目计划。macOS 和 Windows 客户端在本仓库共同维护。界面和命令行使用同一套排期规则。文件、草稿、历史和计算均保留在本机，日常使用无需订阅、联网或安装 Office。

**[下载 Mac 应用 2.13.13](https://github.com/cznbnbnb/APlus-Project/releases/download/v2.13.13/APlus-Project-2.13.13-app-macOS-arm64.zip)**　适用于 Apple M 系列芯片、macOS 13 或更高版本。解压后拖入「应用程序」，以后点「APlus Project → 检查更新…」。本版尚未经 Apple 公证。Windows 暂提供源码。

[MIT + NO CLAUDE · 源码公开](#许可)　·　[下载双端源码](https://github.com/cznbnbnb/APlus-Project/releases/latest/download/APlus-Project-Source.zip)　·　[更新日志](CHANGELOG.md)　·　[产品需求](docs/PRD.md)　·　[界面图册](docs/Visual.md)　·　[构建与测试](#构建与测试)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/visual/workspace-dark.png">
  <img src="docs/visual/workspace-light.png" alt="APlus Project 的紧凑任务表、关键路径和甘特图，使用演示项目">
</picture>

## 在同一仓库维护两端

| 工作 | 入口 |
| --- | --- |
| macOS | [AppKit 源码](Sources/) · [构建与测试](#构建与测试) · `./release.sh` |
| Windows 11 x64 | [WPF 工程](Windows/APlus.csproj) · [构建说明](Windows/README.md) · `pwsh -NoProfile -File .\Windows\build.ps1 -Test -Package` |
| 交给 Windows Agent | [首次接手](WINDOWS-PROMPT.txt) · [日常跟进](WINDOWS-SYNC.txt) · [本机验收约定](Windows/AGENTS.md) |
| 共同维护 | [Swift 核心清单](Shared/SwiftSources.txt) · [设计参数](Shared/Design.json) · [文件约定](docs/Contract.md) · [共用测试](Tests/parity.py) |
| 核对差异 | [界面对照](docs/Compare.html) · [历史 41 条问题与处理记录](Windows/Verification/2.13.8.1/README.md) · [分模块验收](Windows/status.json) |

**2.13.13 双端源码。** 请克隆整个仓库。Windows 构建直接编译根目录的排期、文件、历史、CLI、回放和飞书代码。本版 Windows 安装与桌面运行仍待在 Windows 上核验。下面的操作示例以 macOS 为主，Windows 用户另见[使用说明](Windows/Windows使用说明.md)。

## 更新摘要

**2.13.13**　发给同事的第一个更新版。安装一次后，可从应用里查看并下载后续版本。使用过 2.13.12 内测包的用户也请手动换到这一版。

**2.13.12**　从应用内[检查更新](#检查更新)，选择是否下载并安装。使用带签名的独立应用包或 Windows 安装程序。

**2.13.11**　[飞书同步](#同步到飞书)在原表修复阶段、顺序和父子关系。上次连线没写完时，直接再点同步。原链接保留，同事的反馈按任务固定 ID 核对。

**2.13.10**　[AI 回放](docs/visual/replay-report.png)默认汇总同一个项目两次回到前台之间的 AI 修改。可[按版本或时间选区间](docs/visual/replay-range.png)，并排看修改前后，拖动分隔条查看[起止日期](docs/visual/replay-dates.png)。飞书同步能识别已绑定的改名列。

**2.13.9**　甘特条两端的竖条分别调整起止日，外侧圆点连接任务，中间平移。单击[依赖线](docs/visual/dependency-selected.png)后按 Delete 只解除这一条，⌘Z 恢复。

**2.13.8**　AI 新增任务时，左侧标记提前出现。浅色下用深蓝微粒，深色下用亮冰蓝。蓝光跟随笔画经过空白格，落笔后退去。[查看聚散慢放](docs/visual/replay-ink.gif)

**2.13.7**　新增任务时，相邻行轻轻让开，蓝色微粒从左向右聚成文字和甘特条。删除保留琥珀色消散。打开「帮助 → 体验 AI 回放」看前两步。

**2.13.6**　甘特条落定后，细线沿依赖方向流向后置任务。普通依赖用蓝色，关键路径用红色。打开「帮助 → 体验 AI 回放」看第 1 步的双线汇入。[查看连线慢放](docs/visual/replay-links.gif)

**2.13.5**　AI 新增任务时，蓝金粒子在波浪后聚成笔画。删除时，文字从左向右散成琥珀色微粒，散尽后上下行再合拢。删除动作提速 15%。[查看回放示例](docs/Visual.md#ai-回放)

**2.13.4**　AI 新增任务时，窄幅蓝金色波浪从左向右扫过，文字和甘特条随即显现。新增动效提速 15%。

**2.13.3**　在「帮助 → 体验 AI 回放」观看 240 行示例。前台自动跟随变化，后台保留未读提示。回放报告可核对交付日期、里程碑，逐步慢放或单独看一项。Agent 写入时使用 `aplus-project --agent batch FILE - --if-match REVISION`。[操作说明](docs/APlus-Project-2.13.md)

**2.13.2**　飞书同名责任人可按部门选择。本机记住选择，支持单项任务改选和命令行复用。

**2.13.1**　修复飞书「状态」与自定义单选列回读误报。支持重新关联已成功写入的多维表格。

[完整更新日志](CHANGELOG.md)按版本列出受影响的模块、变化和复测步骤。下面是近期操作入口。

**2.13.0**　单击前置格，可在当前行上、下方连改前置与后置。点甘特图看当天与任务范围。⌘F 巡览命中结果。支持列名、业务状态、单选多选和独立延期标记。可查外部修改、放大对比任意两版。飞书同步增加人员核对与关闭提醒。[操作指南](docs/APlus-Project-2.13.md) · [双向关系](docs/visual/predecessors.png) · [日期范围](docs/visual/date-range.png)

**2.9.2**　甘特图普通依赖线和箭头更清晰。选中任务或悬停时，其他连线保持可见。缩小视图时保留最小线宽，交叉处优先显示红色关键路径。[深色示例](docs/screenshots/gantt-links292-dark.png) · [浅色示例](docs/screenshots/gantt-links292.png)

打开计划后，APlus 只监听该项目文件的变化。AI 或命令行连续保存后，已打开的计划仍会自动刷新。

**2.9.1**　窗口按钮和标签合为一行。标签按名称收放，用图标区分首页、草稿和已保存的计划。[浅色标签](docs/screenshots/tabs291.png) · [深色标签](docs/screenshots/tabs291-dark.png)。[甘特图连线](docs/screenshots/gantt-shared291.png)避开中间的任务条，相邻的依赖共用竖线，点按可选具体关系。

**2.9.0**　多份计划默认在同一个窗口的标签栏里打开。左右拖动可排序，拖出可独立查看，拖回另一窗口的标签栏即可合并。每一页独立保留选区、缩放、编辑和撤销记录。

**2.8.4**　应用图标、首页和导出 PDF 统一使用[新版 AP 标志](Packaging/Icon/APlusLogo.svg)。小尺寸图标单独对齐像素。

**2.8.3**　修复拖动中切换窗口后 ⌘ 加滚轮失效、连续新增任务时缩放比例回退。小幅滚动更灵敏，缩放到极限时底栏会提示。只读演示也能缩放，退出后恢复原视图。

**2.8.2**　默认突出今天和近期任务。排期包含今天的任务用琥珀色序号，前后 3 天依次变淡。甘特图用同色标出今天，红色关键路径仍优先显示。[浅色示例](docs/screenshots/today282.png) · [深色示例](docs/screenshots/today282-dark.png)

**2.8.1**　[甘特图默认显示名称和工期](docs/screenshots/gantt-captions281.png)。顶部「标注」可自由组合六项内容、实时预览和恢复默认。依赖线改用圆角，重合处优先显示并选中红色关键路径，见[浅色示例](docs/screenshots/critical-links281.png)和[深色示例](docs/screenshots/critical-links281-dark.png)。

**2.8.0**　⌘K 按功能名、用途或菜单路径查找命令。分析、任务和右键菜单按用途分组。[甘特图支持名称和起止日期](docs/screenshots/gantt-captions28.png)。单独分享 App 也带有 [CLI 和 Agent 技能](#让-agent-新建项目)，支持[从命令行同步飞书](#从命令行同步飞书)。

**2.7.0**　[与 AI 同时编辑](#与-ai-同时编辑)时，窗口会跟随文件刷新。飞书改为后台同步点击时的版本，按需建列，多维表格支持多人责任人。

**2.6.0**　[飞书多维表格同步](#同步到飞书)支持折叠阶段和子任务。已有层级计划可直接替换原表，核对成功后自动更新绑定。

**2.5.1**　拖动列标题调整顺序。日期格单击选中，⌘C / ⌘V 复制粘贴，双击或回车打开日历。复制短日期时会自动带上年份。

**2.5.0**　在应用里登录和退出飞书。旧表被删除后可直接新建云表，误删工作表可在原文件重建。无需单独安装飞书客户端、Node.js 或命令行工具。

**2.4.0**　[隐藏已完成任务](#隐藏已完成任务)后也能直接整理层级。可选[绑定飞书电子表格](#同步到飞书)，一键更新完整计划，回填同事的进度反馈。

**2.3.3**　[日期弹窗的按钮已分开](docs/screenshots/date-actions-233.png)。放大窗口内容时，候选列表随可用空间收放，可用方向键或滚轮切换。临时提示显示在底栏，不遮住当前任务。

[2.3 的 52 项改进](docs/APlus-Project-2.3.md)　·　[上一版的 48 项改进](docs/APlus-Project-2.2.md)　·　[单页简报](Examples/Review-brief.pdf)　·　[AI 建议示例](Examples/Review-suggestions.json)

## 第一次打开

将 `APlus Project.app` 放进「应用程序」并启动。安装包面向 Apple 芯片，最低部署目标为 macOS 13。应用使用本地临时签名，未经过 Apple 公证。也可用文末的源码构建步骤在本机生成应用。

- **找功能**　按 ⌘K 搜“倒推”“撞期”或“分析 版本”。结果列出入口、快捷键及暂时不可用的原因。用 ↑ ↓ 选中，回车执行。⌘F 仍然搜索任务。
- **读甘特图**　任务条默认显示名称和表格中的工期。里程碑显示「里程碑」。悬停可查看完整名称、起止日期、进度及已填写的责任人。顶部「标注」可勾选任务名称、工期、起止日期、责任人、进度和状态，图中同步预览。点「应用」随项目保存，按 Esc 或点击其他位置取消。「恢复默认」只重置标注。新建和导入的计划使用默认标注，已保存的项目保留原有选择。
- **看依赖线**　选中任务可突出直接相连的前后任务关系，按住空格可追踪整条依赖链。悬停查看任务名称和关系。点按共用线段可选择要编辑的依赖，点箭头直接编辑最上层的关系，关键路径优先。拖动任务条端点可新建连接。
- **直接开始**　按 ⌘N，输入首条任务名，回车后继续下一条，Esc 结束连续录入。点击「打开示例计划」可试用 18 项任务的示例。
- **试试整理任务**　打开 [层级示例](Examples/Outline.aproj)。第 6 行「首版样机装配」下有两项子任务。点小箭头折叠或展开，选中第 7、8 行按 ⌥← 一起升到顶层，⌘Z 还原。也可以对照 [Excel](Examples/Outline.xlsx) 和 [PDF](Examples/Outline.pdf)。
- **先看一次延期会发生什么**　打开 [交付评审示例](Examples/Review.aproj)，选中第 6 项「外壳与绑带打样」，点「分析 → 排期与试排 → 预演修改对工期的影响」。把工期从 10 改到 6 天，能看到 10 项任务联动，交付日从 2027-01-06 提前至 2026-12-30。点取消可保留原计划。还可查看同一示例的 [PDF](Examples/Review.pdf) 和 [Excel](Examples/Review.xlsx)。
- **试排和比较**　⌥⌘R 开始试排，连续改工期、依赖和日历。底栏会对比交付日。点「采用试排」只写一个版本，点「放弃试排」回到之前。试排中的改动只留在内存，退出前处理。用 ⇧⌘N 或右键 Dock 图标新建窗口，可将两份计划并排查看。
- **带入已有计划**　按 ⌥⌘I 选文件，或直接拖一份 Excel、CSV、TSV 或 Project XML 到窗口。复制了表格时可按 ⌥⌘V 从剪贴板导入。

**从旧版升级**　首次使用会把本机草稿、星标、版本和编辑位置复制到新项目库。原库保留，独立保存的文件仍在原处。新文件使用 `.aproj`，可在旧项目中按 ⇧⌘S 保存新副本。命令行入口已统一为 `aplus-project`，已有脚本需相应更新命令名。

## 检查更新

请先安装 2.13.13 或之后的版本。2.13.12 内测包使用另一套验证信息，也需手动更换一次。Mac 在「APlus Project → 检查更新…」，Windows 在首页右上角。也能按 ⌘K 或 Ctrl+K 搜索「检查更新」。选择新版后按提示下载，处理未完成的编辑和试排，再安装。Mac 会重新打开应用，Windows 按安装程序提示完成，之后从开始菜单打开。

只有点击检查时才访问 GitHub。没有对应平台的完整发布或网络不可用时可以继续工作。普通使用者无需开发工具、签名密钥或 GitHub 账号。提交源码不会自动推送升级，维护者需[发布安装包与更新清单](CONTRIBUTING.md#应用内更新)。

## 隐藏已完成任务

点「任务名称」右边的眼睛，或按 ⌘4。再点一次显示已完成任务。每份计划单独记住这个开关。原有折叠、行号、前置关系和阶段进度保留。父任务已完成但仍有未完成的子任务时，保留父任务供定位。

- 选中第 3、6 行，中间第 4、5 行均已完成并隐藏。如果这些任务同属一个阶段、同一父项，升降级、上下移和拖动都会带上中间两行及其子树。单独移动第 3 行时，选区外的隐藏同级任务留在原处。
- ⌥→ 降级会寻找上一个可见的同级任务。⌥← 升级。⌘Z 整体撤销。跨阶段或隔着未选中的可见任务时，选区不会扩大。
- 批改、粘贴、删除只作用于明确选中的任务。完成当前任务后，焦点移到下一个可见任务。没有下一项时回到上一项。隐藏全部后，点空白区的蓝色提示即可恢复显示。
- 对于关键词搜索和状态筛选，先清除筛选再移动任务。隐藏已完成可以一直开启。

## 同步到飞书

**云端已有记录，应用却提示核对失败**　右键云朵 → 绑定其他表格 → 重新关联，粘贴现有数据表的链接，点「核对并关联」。未绑定时点云朵即可选「重新关联」。只核对已同步字段和层级，匹配成功才保存本机绑定。此操作不会创建文件或改写云表。

首页左下角或「APlus Project → 飞书账号」可登录、查看当前账号和退出。也可以直接点项目工具栏的云朵或按 ⌥⌘S。首次登录用飞书扫码或在浏览器打开，按提示先确认飞书应用接入，再授权读写表格。授权页可能显示飞书 CLI，组织限制创建应用时需管理员批准。二维码过期可重新获取。登录不会上传项目。

1. 有阶段、子任务或责任人时，默认新建**多维表格**。也可以粘贴已有多维表格的链接，应用会在其中新增专用数据表。其余新计划使用电子表格。两种表格均支持知识库链接。使用已有文件前，请确认协作者可以查看计划。
2. 首次点「绑定并同步」，以后点云朵或按 ⌥⌘S。应用只上传点击当时已提交的任务，包括隐藏任务。同步时可以编辑、切换计划、把草稿保存为正式文件。后续修改由你再次点同步才上传，重复点击不会并行上传。完成后可右键云朵打开云表。退出整个应用前请等待同步结束。
3. 同事可在云端编辑**责任人、进度、状态、任务描述**。进度填整数百分比，状态可填未开始、进行中或已完成。下次同步时先在本机预览变化，确认后按固定 ID 合并、保存本地版本并同步。取消预览不会回填。⌘Z 只撤销本机修改。
4. 已绑定的多维表格按本地计划更新阶段、顺序和父子关系。上次同步中断时，可直接再点云朵。若云表任务与本地保存过的版本相符，应用会在原表补齐差异。遇到同格冲突、固定 ID 缺失或重复、待删除的记录含有额外数据时，先核对原表。日期和前置关系请在本机调整。

**按需建列**　整列为空的业务字段不创建。有了内容再点同步，会补上缺少的列。已建列保留，原值被本地清空后会同步清空。固定 ID、显示顺序等字段用于匹配和排序。新增列与云端自建字段重名或占用已有内容时会暂停，避免覆盖。

**多人责任人**　同一格可填「张三、李四」或用逗号、分号分隔。首次使用时可能需要授权搜索飞书通讯录。重名时根据部门选择，默认用于本项目该姓名的所有任务，右上角可为个别任务另选人员。暂不指定会保留原人员和待匹配姓名。旧版多维表格的文字责任人列会保留并在层级视图中隐藏，另建「责任人（多人）」人员列。

**管理同名责任人**　成功同步后，选择按项目和飞书账号保存在本机。右键云朵选择「管理同名责任人」即可改选或忘记，下次同步生效。部门等候选信息不会写入项目文件。

**替换已有电子表格**　打开有层级或责任人的计划，点云朵，确认「替换并同步」。应用会先核对原表，再创建多维表格，逐项回读任务、父记录和层级视图。绑定保存成功后，独立原表移入回收站，合用文件只移除原同步工作表。原表有额外内容时会暂停。移除权限不足时可重新授权，重试沿用同一张新表。新表链接会变，分享权限需重新设置。退出应用、打开项目或单独登录均不会替换文件。

**查看层级**　在飞书的「层级计划」视图点任务名前的箭头。阶段汇总行显示工期、起止日期和进度，不占用任务序号。按[飞书的层级上限](https://base.feishu.cn/helpcenter/ai8y3d44/okw8bqel?_lang=zh)，根记录下最多四级子记录。更深的任务在第五层并列显示，可通过「上级路径」查看归属。本地层级保持不变。移除所有阶段后，已经绑定的多维表格仍可继续使用。

**找不到原表时**，同步会先检查文件，再检查工作表。原文件在回收站可选择「新建云表并同步」或在飞书恢复后重试。只删了工作表或数据表可在原文件重建。多维表格的层级视图被移除时，再次同步会尝试恢复视图。新表写入并核验成功后才会更新绑定。若飞书提示权限不足，请先检查当前账号和表格的编辑权限。

**右键云朵 → 管理飞书绑定**，或在「文件」菜单中打开同一入口，随时可新建云表、绑定其他表格、打开原表或解除绑定。解除绑定保留本地计划和原表。绑定只保留在本机项目库。草稿保存为正式项目时沿用绑定，另存副本需重新绑定。不会自动定时上传。

**升级和分享**　首次同步多维表格时，如果飞书缺少相应授权，请按提示重新登录。旧版绑定或重新登录了不同账号时，先确认原表再读写任务。退出只影响此 Mac 上的 APlus Project，各项目保留绑定。把应用压缩包发给别人时，对方用自己的飞书账号登录。

## 让 Agent 新建项目

**给同事分享**　发送文件名带 `-app-` 的压缩包即可。解压后只有 `APlus Project.app`，内含命令行、[技能](Skills/aplus-project/SKILL.md)、安装工具及飞书组件。完整版另带源码、示例、测试和本文。两种包里的 App 完全相同。个人项目、绑定、账号和授权均留在原电脑。

**在每台 Mac 启用一次**　把 App 放进「应用程序」，打开「AI 协作 → 安装或检查本机 Agent 工具」，选择「安装到本机」。仅启动 App 不会安装到个人目录。命令保存在 `~/.local/bin/aplus-project`，技能保存在 `~/.agents/skills/aplus-project`。已有的 Claude Code 和 Antigravity 目录会链接这份技能。安装器只更新可识别的旧版默认文件，保留自定义内容。无需另装飞书命令行。

也可以从「AI 协作」复制内置 CLI 路径直接调用。使用终端时，可以运行以下命令。

```sh
"/Applications/APlus Project.app/Contents/MacOS/APlus Project" agent install
~/.local/bin/aplus-project agent status
~/.local/bin/aplus-project capabilities
```

新开一个支持本机命令的 Agent 对话，直接说

> 用 APlus Project 做一份下周一开始的样机试产计划。硬件打样 4 天，固件开发 3 天，两项并行。都完成后联调 2 天，联调结束当天验收。建好后打开。

没指定路径时，完整计划保存在「最近项目」和「草稿箱」，按 ⌘S 可转为正式文件。只想看交付日期时，说“先试排，不保存”。若 Agent 不支持技能，可以让它运行 `aplus-project create --help` 和 `aplus-project create --example`。详见[命令行用法](#让-ai-调用)。

## 用鼠标和键盘试试 2.3.1

- **整体缩放**　在表格或甘特图按 ⌘ 加滚轮，或按 ⌘＋、⌘－。右下角显示比例，点击百分比或按 ⌘0 回到 100%。缩放比例随本机项目视图保存，不修改计划和导出排版。
- **只调时间刻度**　在甘特图视图按 ⌥ 加滚轮，或按 ⌥⌘＋、⌥⌘－。指向某个日期即可围绕它缩放。⌥⌘0 看全程，⌥⌘9 看选区或恢复。日期表头的周标签与休息日底色分开显示。
- **左右查看日期**　在日期表头滚动，在任务区用 ⇧ 加滚轮，或按住中键上下左右平移。按 ⌥⌘G 后，← → 按天平移，⇧← → 按周平移，Esc 回原格。
- **整理首页**　在「最近项目」「星标」「导入合集」按 ⌘ 点选、⇧ 连选或 ⌘A 全选当前搜索结果。用右键、底部按钮或 ⌫ 移除。按 ⌘Z 撤销当前列表的上一次移除。项目文件、草稿与版本历史都保留。把草稿移到废纸篓仍需在「草稿箱」逐项确认。
- 单击选中格子，双击编辑。右侧箭头可直接选择状态或多位责任人，进行中可暂不填百分比。双击剩余工期格可同时更新统计日，双击描述格可输入多行。底栏快捷键可以点击，在项目菜单可关闭技巧。
- 在「任务 → 排期与依赖 → 设置任务排期与承诺日」设置承诺日、受阻原因、连续自然日或可消耗缓冲。用「任务 → 排期与依赖 → 查看排期来源与补班」集中核对例外。
- 通过命令行批量加入的计划出现在首页「导入合集」。可搜索、星标、双击打开，打开后才进入最近项目。右键移出合集会保留文件和历史。

## 同时打开多份计划

- 小房子代表首页，橙色铅笔代表草稿或尚未保存的新计划，蓝色横条代表项目文件。悬停查看完整名称或路径。标签放不下时，点「＋」右侧的下拉箭头查看全部。
- 按住标签栏空白处移动窗口。右键标签可以新建、拆分、合并或关闭，拖动标签时按 Esc 可取消。
- 按 ⌘O 多选文件，或在「最近项目」选中多项后按回车。访达打开、拖入文件和导入为新草稿也使用当前窗口的标签栏。已打开的文件会直接切回原标签。
- 点标签栏的「＋」或按 ⌘T、⌘N 新建计划。⌃Tab 向后切换，⌃⇧Tab 向前切换。⇧⌘0 回到「最近项目」，保留其他标签。甘特图的「定位今天」改为 ⌥⌘T。
- 需要并排对照时，把标签拖离标签栏，或用「窗口 → 将标签页移到独立窗口」。也可以按 ⇧⌘N 新建独立窗口，或右键首页项目选择「在独立窗口打开」。
- 把标签拖到另一窗口的标签栏即可合并。要一次收拢全部计划，使用「窗口 → 合并所有项目窗口」。

## 保存、关窗和重开

| 操作 | 结果 |
| --- | --- |
| 新建后直接关闭 | 不产生空白草稿。提交第一项任务，或主动修改项目名称、开始日、工作日历后，就有独立的本地草稿 |
| 继续录入 | 默认以第一项任务命名。单元格回车或离开编辑框时提交，自动写回当前草稿或项目文件。留意顶部的「草稿」「已保存」「未保存」状态 |
| ⌘S | 首次为草稿选位置，转成正式 `.aproj`，保留其版本和星标。正式文件以后直接保存 |
| ⇧⌘S | 另存并切换到新副本。原草稿或原项目仍在原处，已有历史归原项目 |
| ⌘W 或点标签的关闭按钮 | 提交这一页的有效输入，关闭该页。若应用只剩这一份计划，关闭后会回到首页。校验失败时先修改或按 Esc 取消 |
| ⌘Q | 逐页检查未提交输入和试排，保留各自的编辑位置。写入失败会提示另存、取消或放弃未保存内容 |
| 再次启动 | 默认进入首页。勾选「启动时继续上次工作」后，正常退出时打开的本地项目和草稿按上次的窗口分组、标签顺序和选中页恢复 |
| 异常退出 | 再启动时选择「恢复编辑」。可恢复表格里尚未按回车的文字。已经写入的修改仍在项目中。选择放弃恢复会丢弃未提交输入 |

首页按最近使用日期分组，可按名称或路径搜索，点星标收藏。右键可重命名、复制为新草稿、在 Finder 中定位，或从最近列表移除。移除正式文件的最近记录会保留源文件。删除本地草稿会将文件移到系统废纸篓。

打开同一计划时会保留选择、折叠、搜索、筛选和滚动位置。排版随项目文件走，选中行和查看位置只保存在本机。发现任务比预期少时，按 Esc 清除筛选，再展开阶段或父任务。

## 与 AI 同时编辑

- 从「文件 → 版本与变更 → AI 回放与区间选择」进入。点击「选区间」可以选择时间、版本或全部历史。V4 到 V7 表示以 V4 为起点，回看 V5、V6、V7。「仅 AI 修改」识别带 `--agent` 或 `APLUS_PROJECT_AGENT=1` 的写入。需要查未标记的脚本或手动操作时，选「全部来源」。
- 同一个项目切回前台时自动记录版本。查看报告和后台刷新不会改动这个起点。首次使用还没有两次打开记录，可以自行选取已有历史。报告中单击对照，双击单独播放，两处中间分隔条均可拖动、双击复位。
- 打开已保存的项目或草稿，让 Agent 编辑同一份文件。窗口监听磁盘变化，备用定时检查约每 1.2 秒运行一次。更新按固定任务 ID 定位，保留仍然可见的选区和折叠状态。
- 正在输入、使用日期弹窗、拖动、试排或预览时，窗口暂缓刷新。提交单元格时，应用对照原版本、当前输入和最新文件合并独立修改，再校验排期。两边同时新增普通行会分配不同的固定 ID。
- 同一格被改成不同值时可选择保留哪一边，或将自己的版本另存草稿。任务已被删除、层级无法合并或合并后的排期无效时，本地修改会保存到单独草稿，原件保留文件上的修改。
- 合并后按 ⌘Z 可撤销这次本地修改。外部任务或日历更新会清除之前的撤销记录，需要追溯更早的内容可使用版本历史。试排期间原件被改动时，采用试排前会提示核对。

## 版本历史与基线

- **查一格或交付日**　右键单元格或按 ⌥⌘Y 查看该格的历史、来源和恢复预览。结束日等计算结果要先选工期、最早日或前置。点项目标题下方日期查看引起交付变化的版本。「文件 → 版本与变更 → 汇总周会变化」仅汇总执行和排期变化，标记后可从本次会议继续对比。
- **查改动**　从首页每行的时钟图标或编辑器中的「历史」进入，也可按 ⇧⌘Y。左侧列出时间、来源和摘要，右侧可与上一版或当前计划比较，或查看完整任务。双击明细可读长字段。
- **留一个正式版本**　用「文件 → 版本与变更 → 命名当前版本」保存“评审确认稿”等标记。普通编辑会自动记录变化，连续未提交的按键不会逐个生成版本。
- **找回旧版**　可以另存为副本，也可以恢复为新版本，旧版本仍保留。文件被移走时从首页历史找回。文件损坏时可把完整的本机版本另存到新路径。
- **比较原计划**　在「分析」中把当前排期设为基线。⌘B 开关灰色基线，⇧⌘B 查看每项任务原定和当前日期，偏差按自然日计算。每个计划有一份当前基线，替换前的基线可从旧版本中查看。
- **了解交付风险**　关键路径默认开启，⌘3 切换，尊重已有项目的关闭设置。总时差为零的任务在当前约束下没有可后移的余量。拖动任务条或编辑工期、日期、前置时预演联动结果。需要逐项核对时用「分析 → 排期与试排 → 预演修改对工期的影响」，确认应用后才写回。

## 导入和迁移

预览里先选工作表和导入方式，再核对字段、外部编号、新编号、前置关系和日期提示。默认新建本地草稿，编辑计划时还可追加。追加沿用当前计划的日历，整批可以一次撤销。导入始终保留源表。

| 来源 | 读取方式 |
| --- | --- |
| Excel `.xlsx` | 多工作表、常见中英文表头、日期和百分比格式。公式要有已保存的计算结果。旧 `.xls` 先另存为 `.xlsx` |
| CSV / TSV / 剪贴板 | 支持常见引号和多行文本。文本文件可用 UTF-8、带字节序标记的 UTF-16 和 GB18030。单列任务名也能导入 |
| Microsoft Project | 在 Project 中将 `.mpp` 另存为 Project XML，再导入 `.xml`。可先试 [试制示例](Examples/Trial.xml) 或 [同一组任务的 CSV](Examples/Trial.csv) |

**列匹配**　预览优先显示推荐工作表。可拖动范围两端，按「未纳入」核对被排除的行。在「匹配列」里更换表头行、选无表头、改匹配或忽略列。保存模板后，同类表格可自动复用。无表头默认依次为任务名称、责任人、工期、开始日期、结束日期、前置任务、进度、阶段、任务描述。

**前置编号**　先按外部编号映射前置和层级，无编号则从 1 按导入顺序编号。支持 WBS、父记录、大纲级别、行分组与缩进。默认拦截缺少前置和循环依赖。新建计划时选「沿用原表日期」可保留部分无法解析的关系原文，明确提示未参与排期的连接。请在预览中核对原行和父子顺序。

**层级回读**　用本版 Excel 新建计划时，序号对应前置任务，隐藏的「固定ID」「父任务ID」对应原任务和父子关系。追加时会分配新 ID，同时重映射父任务和前置。外部表仅有「父任务ID」时，填同表的原编号。父任务应在子任务之前，子树连续且同属一个阶段。

**日期**　普通 Excel 默认先试排，再沿前置关系核对原表起止日。需要保留的日期显示蓝点。CSV、TSV 与 XML 默认优先使用最早开始日，无前置时可用原开始日。「原开始日作为最早日期」保留下限，「按依赖重新排期」清除下限，「沿用原表日期」使用明确的原起止日期。工时和小数工期保留原值，排期按整天试算。仅给目标日时，开工时间待排。

**Project XML 范围。** 按 [微软前置关系定义](https://learn.microsoft.com/en-us/office-project/xml-data-interchange/predecessorlink-element?view=project-client-2016) 使用 UID 转换四种关系。摘要层级转为阶段，资源分配转为责任人。按项目的每日工作分钟数换算整工作日，不足一日的工期和关系偏移向上取整并提示。跨项目连接、摘要任务依赖和[百分比偏移](https://learn.microsoft.com/en-us/previous-versions/office/developer/office-2003/aa219620%28v%3Doffice.11%29)需要先在 Project 中调整。资源日历、特殊约束和手动排期无法完整还原，请核对预览。

**增量回填**　打开原计划，在「文件 → 导入与回填 → 将 Excel 修改回填到当前计划」选择本版普通导出的工作簿。按隐藏的固定 ID 和导出版本核对原值、本机值和 Excel 值。双击一项切换采用，缺行不会删除任务。缺 ID、版本标记或原版记录时请另行导入。可用 [评审计划](Examples/Review.aproj) 和 [配套工作簿](Examples/Review.xlsx) 的副本试验。对外脱敏表不能回填。

## 手动排计划

| 想做的事 | 操作 |
| --- | --- |
| 新增或插入 | ⌘↩ 在选中行上方同级插入，未选行时追加到末尾。⌘I 也可上插，⇧⌘I 在下方插入。填写任务名后按回车连续插入，空行回车或 Esc 结束。新空行中粘贴一列任务名可一次插入多行 |
| 调整列序 | 左右拖动列标题，蓝线指示落点，靠近边缘自动横滚。按 Esc 取消，⌘Z 撤销。右键列标题可以左右移动或恢复当前视图列序。甘特图和纯表格分别保存。 |
| 窄屏操作 | 序号固定，任务名称紧跟序号时固定，移到其他位置随表格滚动。拖动表格底部滑块或用 ⇧ 加滚轮横向查看字段，甘特图单独滚动。双击分隔线恢复默认比例 |
| 改单元格 | 方向键选格，打字直接录入。文字开头或末尾再按左右键可换格。Tab、⇧Tab 连续编辑，回车向下，⇧↩ 向上。双击日期格或按回车打开日历，F2 可直接编辑日期文本。工期箭头可长按 |
| 多选 | 按住 ⇧ 连选，按住 ⌘ 逐个点选或取消。⇧↑、⇧↓ 扩展范围。⌘A 全选可见任务，隐藏及折叠的任务不会选中 |
| 批量编辑 | 多选后按空格或点「批改」统一修改。⌘D 向下填充，⌘C 复制。选中起始格后用 ⌘V 粘贴整块数据，预览中可修改，跳过隐藏行，⌘Z 整批撤销。整批粘贴开始日时沿用前置关系，以粘贴的日期为最早开始日 |
| 调整显示 | 拖动表头边界调列宽，双击边界恢复默认宽度。拖动分隔线调整表格和甘特图比例。「列」可切换紧凑、标准、宽松三档行距，分别为 23、28、36 点 |
| 移动一组任务 | 选中后拖六点、序号或任务名。圆点显示实际移动项数。两行让开时松手插入，停在另一行中央约 0.32 秒，看到整行高亮后松手收为子任务。Esc 取消 |
| 调整层级 | 原行向右拖成为上一同级任务的子任务，向左拖升一级。也可按 ⌥→、⌥←，或右键「新增与插入 → 添加子任务」。⌥↑、⌥↓ 同级移动 |
| 折叠与展开 | 点父任务的箭头。拖动时整棵子树一起走，父子同时选中只移动一次。下插落在整棵子树之后。删除父任务会保留未选中的子任务并提升一级 |
| 分阶段 | 阶段填 `硬件 / 结构 / 打样` 可分级，⌘] 编入子阶段，⌘[ 上移一级。相邻同路径自动分组，单击折叠，双击更名 |
| 查找、筛选 | ⌘F 可搜名称、责任人、阶段、描述、序号或 `#固定ID`。筛选菜单可按进度过滤。点底部「回到完整计划」后可继续拖动 |
| 查前置 | 单击前置格显示上下游。点关系行修改，可多次预演再应用。双击前置格可直接输入名称、行号或 #ID。点箭头或 ⌥ 单击前置跳转。 |
| 看近期任务 | 悬停序号查看原因。按本机今天到任务起止区间的最近自然日计算，包含首尾和里程碑，跳过已完成、待排和待确认项。跨天自动刷新。「显示 → 突出今天和近期任务」可切换，偏好只保存在本机，所有窗口共享。 |
| 看甘特图 | ⌘1 甘特图，⌘2 表格，⌥⌘0 适应窗口，⌥⌘9 放大选区或恢复。拖任务条平移，拖右端调工期，拖条内小圆点改进度，拖外侧端点连线 |
| 设里程碑 | 工期填 0，或使用新增按钮右侧菜单 |
| 看懂标识 | 鼠标停留约 0.35 秒查看蓝点、菱形、关键路径和底部图例说明。蓝点代表最早开始日或原表日期，在开始日期中选「恢复自动」可解除 |
| 删除与撤销 | ⌘⌫ 删除。若有后续任务，先确认解除依赖。⌘Z 撤销，⇧⌘Z 重做 |
| 导出 | 右上角导出菜单。Excel 含描述、筛选、冻结列和可计算的日期与进度。PDF 是分页的横向任务表和甘特图 |

父子层级只表示任务分解，父任务保留自己的工期、负责人和前置。移动时不添加依赖、不改变排期。阶段标题汇总组内日期和进度。跨阶段拖动时，子树一起改到目标阶段。详见 [2.1 排版操作与验收示例](docs/APlus-Project-2.1-UX.md)。

表格和甘特图分别记住显示列，列宽共用。视图、行距、分隔线、刻度、依赖线和列设置都会随项目保存。在 Mac 上新建项目沿用最近手动设置的排版。打开 1.0 的文件时使用默认紧凑布局。可以从「列」恢复默认排版。

编辑新任务时可用 ⌘V 粘贴多行任务名。需要完整的匹配和导入预览，请用 ⌥⌘V。

## 排期规则

界面按完整计划从上到下显示序号。阶段标题和输入中的临时行不占号，折叠、筛选不会更改序号。移动和插入后自动更新序号与前置的显示，实际依赖仍绑定同一项任务。鼠标停在序号上能查看固定 ID，右键可复制。

前置按序号填写，可以在详情中选择，也可直接输入 `2FS,4SS+1,6FF-2`。关系后的数字按工作日计，可提前或延后。多个约束同时生效，取满足全部条件的最早日期。

| 输入 | 约束 |
| --- | --- |
| `2` 或 `2FS` | 当前任务最早在 2 完成后的下一个工作日开始 |
| `2SS` | 当前任务的开始日不得早于 2 的开始日 |
| `2FF` | 当前任务的结束日不得早于 2 的结束日 |
| `2SF` | 当前任务的结束日不得早于 2 的开始日 |
| `2FS-1` | 在普通 FS 基础上提前一个工作日，可与 2 的结束日同日 |
| `2FF,3FF` | 工期为 0 时，里程碑会落在两者较晚的完成日 |

工期 1 天的任务当天开始、当天结束。起点随最早排定的任务更新。默认开始日给独立任务起排，已有的手填日期可以更早。单项改期遇到休息日，可以选择任务单日补班、整个项目补班或顺延。选「连续自然日」让设备测试跨周末连续运行。

只有一条 FS 且未指定最早日时，界面改开始日默认按工作日反算间隔。周一完成、周四开工，普通双休下为 `1FS+2`。在月历里可切换为「最早开始日」，也能指定要改的前置。编辑结束日时可改工期或整体移动。恢复自动排期会解除开始下限或原表日期限制，保留前置关系。

**执行跟踪**　在任务详情里记录剩余工期和统计日，统计日为工作日时计入剩余天数。实际完工可填休息日，提交后进度变为 100%，清除旧估算。原计划和预计结果分开显示。「分析 → 执行与人员负荷 → 对比计划、预计与实际完工」查看偏差和联动。只标成已完成但缺实际日期的任务，涉及该日期的开工判断列入待核实。

默认周六、周日休息。大陆日历内置 [2026 年安排](https://www.beijing.gov.cn/zhengce/zhengcefagui/202511/t20251104_4258873.html) 和 [2027 年安排](https://www.shache.gov.cn/scx/c118335/202611/6dbd74b2ceba40f886c7decc9a81e527.shtml)。额外工作日和额外休假日优先于内置安排。其他年份请自行补充节假日。取消预设即可完全自定义每周休息日及例外。

## 让 AI 调用

### 从命令行同步飞书

对方需在自己的 App 中登录飞书。以下命令使用本机登录，检查和预演不会发布项目。

```sh
aplus-project sync --status
aplus-project sync "计划.aproj" --status
aplus-project sync "计划.aproj" --dry-run
```

用户明确授权同步后，用预演回执中的 `revision` 替换 `REVISION`，运行 `aplus-project sync "计划.aproj" --if-match REVISION`。首次发布会新建云表并绑定，已有绑定会更新原表。阶段、子任务或责任人会启用多维表格，平铺计划也可加 `--base`。

- 预演只核对本地数据，正式写入前会核对账号和远端内容。文件版本变化或云端有冲突时停下核对，不可自动覆盖。
- `--new` 另建文件并改绑，`--to URL` 在指定文件中新建专用表并改绑，均保留旧表。预览和正式执行必须使用相同目标。
- `--replace-sheet` 会在升级成功后移除原普通表格，`--allow-empty` 允许用空计划清空云表的任务。仅在明确确认对应操作后使用。
- `synced` 表示同步已核验，`url` 是云表地址，`written` 表示是否实际写入。检查 `pendingOwnerIDs` 和 `pendingRemoval`。如 `localChanged` 为真，本地已有后续编辑，不会自动重发。

### 用一份 JSON 创建整张计划

```sh
# 只预演，不保存或打开窗口
./aplus-project create --example | ./aplus-project create - --dry-run --summary
# 编辑示例后一次生成草稿并打开
./aplus-project create --example > 试产输入.json
./aplus-project create 试产输入.json --summary --open
```

- 输入只需 `name` 和非空的 `tasks`，每项至少有 `title`。可用 `start` 设置项目开始日，`calendar` 设置日历，`layout` 设置排版。默认今天开始，未填工期时按一个工作日计算，工期 0 表示里程碑。
- 用 `phase` 分组，`children` 表示子任务。用 `"pred":["硬件","固件"]` 表示两项完成后开始，`"pred":{"联调":"FF"}` 表示与联调同时完成。也可用固定编号表达式。任务重名时为各自指定唯一的 `key`，按代号引用。代号只在输入和创建回执中使用，后续修改用固定 ID。
- 省略输入路径时从标准输入读取。指定 `--output "目标文件.aproj"` 可保存为正式文件，已有文件不会被覆盖。未指定路径时，每次正式创建都会新增一个独立的本机草稿。每次创建只记一个初始版本。
- 读取返回的 `saved`、`file`、`count`、`end`、`pendingCount` 和 `milestones`。不带 `--summary` 可看每项任务的日期和依赖。`--open` 的 `openRequested` 表示系统是否接受打开请求。若文件已保存但窗口没打开，用返回的路径打开，勿重复创建。
- 错误以 JSON 写到标准错误。指定日期遇到休息日时返回 `nonworking_date` 和备选方案，按需要加 `--nonwork next` 顺延、`--nonwork task` 只让该任务补班或 `--nonwork project` 全项目补班。

甘特图默认显示名称和工期。创建时可设置 `"layout":{"captions":["title","duration","owner"]}`，也可运行 `aplus-project layout "计划.aproj" --captions title,duration,owner`。可组合 `title,duration,dates,owner,progress,status`。用 `default` 恢复默认，`both` 表示名称和日期，`none` 隐藏文字。运行 `aplus-project layout "计划.aproj"`，返回的 `visibleCaptions` 是当前显示的字段。

### 查询与编辑现有计划

已安装全局命令的 Mac 可在任意目录运行 `aplus-project --help`，下文的 `./aplus-project` 可替换为 `aplus-project`。使用解压包时进入解压目录。帮助菜单也能复制应用内部的 CLI 路径。示例为新文件，避免覆盖已有项目。

```sh
./aplus-project --help
./aplus-project recent --query 试产
./aplus-project drafts
./aplus-project init 试产.aproj --name "试产计划" --start 2026-12-14
./aplus-project impact 试产.aproj Examples/batch.json --summary
./aplus-project batch 试产.aproj Examples/batch.json --label "首次排期"
./aplus-project baseline 试产.aproj --set "方案评审"
./aplus-project history 试产.aproj --name "会后确认"
./aplus-project impact 试产.aproj 3 --duration 5 --summary
./aplus-project list 试产.aproj --owner 周航
./aplus-project get 试产.aproj 3
./aplus-project update 试产.aproj 3 --duration 5 --progress 40
./aplus-project insert 试产.aproj --before 4 --title "评审准备" --duration 2 --pred '2FS,3FF'
./aplus-project update 试产.aproj 4 --pred '2FF,3FF,7FF'
./aplus-project move 试产.aproj 7 --after 3
./aplus-project layout 试产.aproj --view gantt --density compact --scale fit --split 56 --links on
./aplus-project layout 试产.aproj --columns id,title,owner,start,end,pred,progress --widths title=240,owner=84
./aplus-project layout 试产.aproj --critical on --baseline on
./aplus-project critical 试产.aproj --summary
./aplus-project baseline 试产.aproj
./aplus-project history 试产.aproj
./aplus-project diff 试产.aproj 4
./aplus-project restore 试产.aproj 4 --dry-run --summary
./aplus-project restore 试产.aproj 4 --output 评审副本.aproj
./aplus-project check 试产.aproj --summary
./aplus-project export 试产.aproj 试产.xlsx
./aplus-project export 试产.aproj 试产.pdf
```

**命令行始终使用固定 ID。** `list` 和 `get` 同时返回 `id`、`pred`、`parentId`、`depth` 以及与界面对应的 `row`、`rowPred`。顶层任务的 `parentId` 为 null。以下示例移动固定 ID 为 6、7 的任务，并创建一项同级子任务。

```sh
./aplus-project demo 层级练习.aproj
./aplus-project move 层级练习.aproj 6,7 --parent 8 --dry-run --summary
./aplus-project move 层级练习.aproj 6,7 --parent 8
./aplus-project add 层级练习.aproj --parent 8 --title "装配检查" --pred '6FS,7FF'
./aplus-project move 层级练习.aproj 6,7 --direction outdent --dry-run
```

`--before` 和 `--after` 放在目标的同一级，`--parent` 放到指定父任务的末尾，`--parent 0` 放到顶层末尾。`--direction` 支持 `indent`、`outdent`、`up`、`down`。批量编辑可用 `{"op":"move","ids":[6,7],"parent":8}`。输入顺序不影响任务在组内的原有相对顺序。

导入时先核对工作表。省略目标路径会创建本地草稿，返回的 `file` 可供后续命令使用。列顺序自定义时传入 `--header 1 --columns id,title,owner,phase,duration,start,pred,progress,note`，用 `-` 占位跳过一列。无表头用 `--header 0`。

```sh
./aplus-project import Examples/Review.xlsx --sheets
./aplus-project import Examples/Review.xlsx --sheet 项目计划 --dates auto --dry-run
./aplus-project import Examples/Trial.csv 试制.aproj
./aplus-project import Examples/Trial.xml 试制.aproj --append --dry-run
./aplus-project import Examples/Trial.xml --draft --name 验证草稿
```

可将以下要求交给 AI。

> 用 aplus-project recent 或 drafts 找到指定计划，先执行 check 和 list，核对文件、任务 ID 和 nextId。将修改合成一个 JSON 数组，先通过标准输入执行 aplus-project impact "项目路径" - --summary，报告预计交付日、直接修改和联动任务。检查通过后按我的要求用同一组操作执行 aplus-project batch "项目路径" - --label "本次修改摘要"。最后用 check 和 history 核对。保留其他任务、工作日历和已有基线。

- 成功输出 JSON 到标准输出。失败向标准错误输出 JSON，退出码为 1。帮助和版本信息为纯文本。
- `batch` 接受 add、insert、update、move、delete、project、calendar、layout、baseline 操作。整批排期成功才写入，作为一个版本记录。每次编辑先比较磁盘版本，原文件已被其他进程修改时拒绝覆盖。打开同一项目的窗口会自动刷新。
- `list`、`get`、`check` 和 `batch --dry-run` 返回 `revision`，即读取时的文件内容摘要。将最初读取的值同时用于预演和正式提交，例如 `aplus-project batch 试产.aproj 修改.json --if-match "$revision" --summary`。收到 `stale_project` 表示本次没有写入。先重读和核对字段，再决定是否提交。写入成功返回更新后的摘要。
- `impact` 只读。写入计划可用 `--dry-run` 预演，配合 `--summary` 省略完整任务列表。摘要中的 ID、变动和导入警告每类最多展示 20 条。`truncated` 为 true 时，去掉 `--summary` 重跑只读查询或预演就能看全。
- `impact.counts.shifted` 为排期变化的总数，`linked` 为其中被联动的任务数。`beforeEnd` 和 `afterEnd` 为交付日，`calendarDays` 是相差的自然日数。`shifted` 中每项的 `before` 和 `after` 按开始日、结束日排列。`direct` 表示任务 ID 是否被本批操作直接修改。`moved` 按从 1 开始的任务顺序计数，阶段标题不计入。
- 用 `history FILE --version N` 读取历史计划，`diff FILE A B` 对比两个版本，省略 B 表示和当前文件对比。`restore FILE N` 将所选版本写成新版本，`--output 文件` 另存副本，即使源文件已丢失或损坏也可使用本地版本。
- 用 `baseline FILE` 查看基线和逐项偏差，`--set 名称` 设置或替换，`--clear` 清除。`critical FILE` 和 `list FILE --critical` 可查关键任务。`slackWorkdays` 是总时差，`drivingPredecessors` 是决定该行日期的前置 ID。
- `layout` 不带选项时查询设置。视图可选 gantt、table，行距可选 compact、standard、relaxed，时间刻度可选 fit、day、week、month。序号 id 必须在首列，任务名称 title 必须保留，其他列可省略。除序号外各列可自由排序。表格占比为 25 到 80，传 auto 恢复自适应。用 `--widths title=auto` 恢复单列宽度，`--reset` 恢复全部默认排版。
- 新增 ID 从 check 返回的 nextId 开始。查询结果中的 start、end 是排定日期，earliest 是指定的开始下限。修改时使用 `--start auto` 或空字符串恢复自动排期。用 `--pred ''` 清除前置。
- 删除被引用任务默认失败。确认后可执行 `./aplus-project delete 试产.aproj 7 --detach` 同时解除引用。新建和导出默认拒绝覆盖已有文件，明确需要时可加 `--force`。
- `calendar` 的 weekend、holidays、workdays 都是用逗号分隔的字符串，修改哪个列表就整组替换哪个列表。0 代表周日。读取现有配置用 `./aplus-project calendar 试产.aproj`。
- 例如 `./aplus-project calendar 试产.aproj --preset CN --weekend 0,6 --holidays 2026-12-24 --workdays 2026-12-26`。

## 2.3 命令行示例

```sh
./aplus-project import 进度.xlsx --sheet 任务 --from-row 4 --to-row 100 --dates source --dry-run
./aplus-project import 进度.xlsx --columns id,title,duration,pred --save-template 生产排期 --dry-run
./aplus-project import 进度.xlsx --template 生产排期 --dry-run
./aplus-project update 试制.aproj 1 --start pending --status 进行中 --blocked 等料 --dry-run
./aplus-project update 试制.aproj 1 --start 2026-12-19 --nonwork task --dry-run
./aplus-project update 试制.aproj 1 --continuous true --due 2026-12-24 --dry-run
./aplus-project project 试制.aproj --shift 2 --dry-run
./aplus-project collect 交付评审 Examples/Review.aproj Examples/Outline.aproj --dry-run
./aplus-project collections --query 交付评审
```

- 单项或批量改期遇到休息日会返回候选影响。核对后指定 `--nonwork task`、`project` 或 `next`。没有明确选择时不提交。任务的 `--extra-days` 接受逗号分隔的日期。
- 修改结束日用 `--end-mode move` 保持工期。配合开始日可用 `--adjust-link 1FS` 反算指定间隔。用 `--buffer 1FS` 将已有正间隔标为缓冲。
- 待排与待确认的日期返回 null。进行中未估进度时，progress 为 null。状态冲突可用 `--resolve status`、`progress` 或 `actual` 确认优先字段，原值留在 source。
- `collect` 校验整组 .aproj 后登记到合集，去掉 `--dry-run` 才会写入本机索引与初始版本。每个文件归属一个合集，再次登记只更新归属和变动的内容。项目文件保持原位。

## 2.2 命令行示例

下面用安装包里的交付评审文件预演。`outline` 既支持文件也能从标准输入接收多行清单。`adjust` 保留各项工期的差值，`chain` 按原表顺序串联，`splice` 在一条零间隔 FS 边中间插入已有任务。

```sh
p=Examples/Review.aproj
printf '试制\n  来料检查\n  样机装配\n' | ./aplus-project outline "$p" - --after 18 --dry-run --summary
./aplus-project chain "$p" 5,6 --dry-run --summary
./aplus-project adjust "$p" 5,6 --by +1 --dry-run --summary
./aplus-project splice "$p" 10 --from 4 --to 6 --dry-run --summary
./aplus-project insights "$p" --deadline 2026-12-31
./aplus-project update "$p" 6 --remaining 3 --asof 2026-12-15 --dry-run --summary
./aplus-project update "$p" 6 --actual 2026-12-18 --dry-run --summary
./aplus-project context "$p" --ids 6,17 --columns duration
./aplus-project review "$p" Examples/Review-suggestions.json --ids 6,17 --groups 1
./aplus-project merge "$p" Examples/Review.xlsx --dry-run --summary
./aplus-project export "$p" 交付简报.pdf --brief
./aplus-project export "$p" 对外排期.xlsx --external
```

- `review` 默认只读。去掉 `--groups` 查看组合结果。核对后加 `--apply` 才写入。行列限制只作用于这次建议导入，常规编辑命令独立可用。`context` 不含任务备注，仍包含已选项、上游和父级的排期信息，分享前请检查。
- `merge` 需要未被去除固定 ID 和版本标记的普通工作簿，以及对应的原文件或本地历史。预演时检查 `changes` 中的 `conflict`。默认采用没有冲突的格子，`--use 6.owner,17.duration` 改为仅采用指定格子。缺行不会删除。确认后去掉 `--dry-run`。
- `--brief` 生成单页里程碑 PDF，节点多时可指定 `--ids 4,9,14,18`。`--external` 可用于常规 PDF 和 Excel。对外版没有用于回填的隐藏版本标记。

## 数据位置与边界

- `.aproj` 是 UTF-8 JSON。2.13 可读第 1 至 5 版，保存项目字段定义或交付版号会使用第 5 版，旧客户端需先升级。带有早于默认日的手填日期、待排、来源信息、承诺、独立日历和新连接选项等内容时，使用第 4 版文件格式，2.2 及更早版本无法读取。升级前若需兼容旧版，请先用 ⇧⌘S 另存副本。
- 草稿位于 `~/Library/Application Support/APlus Project/Drafts/`。最近项目、星标、编辑位置和压缩的版本保存在上一级目录的 `library.sqlite3`，异常退出时另有 `recovery.json` 和 `Windows/` 下的逐窗恢复记录。历史按文件路径关联，在首页重命名可保留历史。从 Finder 移动文件后，原路径的版本仍可通过旧记录找回。
- **备份时**先退出应用，再同时备份正式项目文件和整个 `~/Library/Application Support/APlus Project/`。只复制项目文件不会带走本机版本历史和星标。本地历史和项目库不会自动上传。飞书登录信息位于同级的 `Feishu/` 目录，分享应用或计划时请勿附带本机数据目录。草稿和历史会占用本机磁盘空间。
- 单个计划上限 20,000 项任务，按整工作日排期。阶段是可折叠的汇总行，没有独立工期和前置。当前不支持直接读写 `.mpp`、按小时调度、资源平衡或宏。
- 常规 Excel 和 PDF 导出全部任务。对外预览会移除责任人、描述和基线，保留项目名、任务名、阶段与日期，请在发送前核对正文。筛选、折叠或隐藏列不影响导出范围。常规 Excel 基本字段有 11 个，记录执行情况后增加实际完工、剩余工期和统计日，名称列按层级缩进，隐藏列保存日历、最早开始日、固定 ID、父任务 ID、排期选项和导入原值，便于导回。分享前请留意隐藏字段。Excel 不包含版本历史、基线和界面排版。PDF 使用横向紧凑布局，阶段跨页重复标题，过长文字会省略，导出保留已启用的关键路径和基线。

## 构建与测试

使用 Xcode Command Line Tools，运行 `./build.sh` 生成当前芯片架构的独立应用压缩包。构建目录自动清理，源码目录不会多出一份同名应用。首次构建会下载[飞书官方独立组件 1.0.99](https://github.com/larksuite/cli/releases/tag/v1.0.99)，核对 SHA-256 和发布者签名，后续可复用 `.work` 下的缓存。组件和 [MIT 许可](Packaging/lark-cli-LICENSE.txt) 随应用分发。Excel 读写使用系统 unzip、zip。

首次构建还会下载 [Sparkle 2.11.1](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.1)，核对 SHA-256，保留框架签名和许可。普通构建和测试无需访问发布私钥。

执行 `./release.sh` 一次完成构建、命令行与原生交互测试、随机排期校验、打包和解压签名校验。单独调试可用 `APLUS_PROJECT_BIN` 指定待测二进制，运行 `python3 Tests/cli.py`、`python3 -B Tests/create.py`、`python3 -B Tests/usability.py`、`./Tests/native.sh`、`./Tests/features.sh`。测试用 `APLUS_PROJECT_HOME` 指向隔离目录，避免改动日常项目库。构建输出独立 App 压缩包、完整版压缩包及 SHA-256 校验清单。发布检查会在隔离的用户目录安装内置工具并核对两个包中的 App，不会替换已安装的应用。

只想核对跨平台资料时，在根目录运行 `python3 Tools/sync.py --check`。试试 `python3 Tools/sync.py --since 2.8.4` 提取后续变动。工具使用 Python 3.9 或更高版本的标准库。各端通过实际 CLI 运行 `python3 Tests/parity.py --cli <路径>`。改动与发布流程见[维护说明](CONTRIBUTING.md)。

## 许可

自 GitHub 发布的 2.13.9 起，APlus Project 采用 [MIT + NO CLAUDE 1.0](LICENSE)（`LicenseRef-MITNC-1.0`）。[许可原文来源](https://github.com/the-shop/mitnc/blob/c60939f0d38bcd3368c16680de33d2cf96adb87a/LICENSE)。

- 独立用户和企业可以使用、修改、分发和商用。分发时需保留版权、许可声明和第 2 节的限制。建议随包附上完整 LICENSE。
- 第 2 节排除 Anthropic、其关联方及代表其利益行事的人员和系统。独立用户可以自行选择工具。此举不会授权 Anthropic 留存本项目或用它训练、评测模型。
- 这是一份源码公开许可。由于限制特定主体，它不符合 [OSI 开源定义第 5 条](https://opensource.org/osd#persons-or-groups)。
- 以往版本按各自发布时的许可使用。[2.13.8 的 MIT 许可](https://github.com/cznbnbnb/APlus-Project/blob/v2.13.8/LICENSE)和[飞书第三方组件的 MIT 许可](Packaging/lark-cli-LICENSE.txt)保持不变。
