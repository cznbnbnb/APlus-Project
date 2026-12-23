# 同一产品，两套系统

[返回产品需求](PRD.md) · [颜色、列宽与几何参数](../Shared/Design.json) · [图标 SVG](../Packaging/Icon/APlusLogo.svg) · [Windows ICO](../Shared/APlusProject.ico)

解压源码，用浏览器双击打开 [Compare.html](Compare.html)。左侧选择 36 个场景之一，拖入对应的 Windows 截图。滑动分隔线看错位，透明叠加看边距，像素差异看遗漏。可以先点「对照深浅色」试用。整个过程在本地进行，页面不保存图片。GitHub 的文件预览只显示 HTML 源码。

[逐版需求与历史截图](../Windows/Sync-2.13.8.md) · 打开本地[整行新增](Compare.html#replay-add)，右上角选择 2.13.3 至 2.13.7 中的一版。左边固定为 2.13.8，右边显示对应版本原始画面。截图时间与动作取帧点可能不同，旧图只用于理解设计演进。

Windows 构建把 [Design.json](../Shared/Design.json) 嵌入 WPF 程序。配色、任务列名和默认列宽、行高及回放节奏由 [Design.cs](../Windows/Design.cs) 读取。Mac 的相应数值与此文件一起通过 `python Tools/sync.py --check` 校对。用户当前计划保存的个性化列名、顺序及宽度优先。Windows 历史截图见 [2.13.8.1 对照](../Windows/Verification/2.13.8.1/README.md#对照图)。

## 首屏基准

![默认工作区，浅色](visual/workspace-light.png)

![默认工作区，深色](visual/workspace-dark.png)

- 打开 [Showcase.aproj](../Shared/Fixtures/Showcase.aproj) 的副本，文件名用「试产与交付」。选择第 8 行名称，其他页分别为首页和 [装配分工草稿](../Examples/Outline.aproj)。示例使用 18 项任务、4 个阶段。测试渲染将今天固定为 2026-12-15，日常应用按本机日期。
- 主图逻辑尺寸为 1440 × 820，含 40 高的标签栏与 1440 × 780 的实际工作区。PNG 按 2 倍输出为 2880 × 1640。窄图 960 × 640。原生窗口控制按钮和系统边框在对照区域外。截图时间戳、光标、字体抗锯齿与系统图标可以不同。
- Windows 的内容尺寸用 DIP。100% 缩放截图应与逻辑尺寸相同，125%、150%、200% 按 DPI 等比换算，应用内部缩放另算。两张截图比例不同时，对照页靠左上等比展示并提示重新截图。
- 左右表格第一行顶部在内容区 y=144，含标签栏为 y=184。紧凑模式第 8 项上方有 2 个阶段和 7 行任务，顶部 y=391，行高 23。优先核对分隔线、当前行、日期格、箭头与状态栏是否对齐。

## 具体尺寸

| 部件 | 默认逻辑尺寸 | 交互边界 |
| --- | --- | --- |
| 标签栏 | 高 40，常态宽 116 至 216 | 标题用 13 号中等字重。根据内容收缩、放不下再显示更多 |
| 工作区 | 最小内容区 620 × 500 | 顶部工具区 102、列头与日期 42、底部 30、滚动区 12 |
| 首页 | 侧栏宽 202 | 新建、打开、导入排在上方，账号、帮助、启动与外观靠下 |
| 数据行 | 紧凑 23、标准 28、宽松 36、建议评审 42 | 左表与右图共用垂直坐标，放大后仍应对齐 |
| 分隔条 | 1440 宽默认约 799 | 常态宽度按 55.5% 计算，参考 [Board](../Sources/Board.swift) 的限幅。双击重置 |
| 字段 | 序号 57、名称 184 起、责任人 72、工期 53、日期 68 或 90、前置 87、进度 65 | 名称可吸收余宽。跨年和纯表格显示完整日期。自定义宽度上限 650 |
| 依赖 | 普通 1.25、关键 1.5、关联 1.7、悬停 2.2 | 下限受物理像素保护。先普通后关键，再依关联与悬停区分 |
| 文字 | 单元格以 12 左右为主，标题与重点适度加重 | Windows 优先系统中文 UI 字体，数字稳定对齐。不要为容纳大字号增加默认行高 |

## 色彩与图形

[Design.json](../Shared/Design.json) 含 38 个语义颜色、13 个字段及两套默认列序。以 [Drawing.swift](../Sources/Drawing.swift) 的 sRGB 值为准，以下为最容易混淆的部分。

| 用途 | 浅色 | 深色 |
| --- | --- | --- |
| 工作区 | `#FFFFFF` | `#1C1F24` |
| 主要文字 | `#1B293D` | `#ECF0F7` |
| 标签背景 | `#E9EFF8` | `#14171D` |
| 操作与焦点线 | `#315FE4` | `#8BB0FF` |
| 当前行 | `#EBF2FF` | `#283D5E` |
| 计划条 | `#B8D0FF` | `#385788` |
| 普通关系 | `#427AC1` | `#78B5F5` |
| 关键关系 | `#D5575E` | `#F48387` |
| 已完成 | `#0F937D` | `#52C9AD` |
| 今天强调 | `#E49A17` | `#F9B84D` |

AP 标志保留蓝色 `#AEDBFF` 与黄色 `#FFEA93`。Windows 的 [ICO](../Shared/APlusProject.ico) 封装了原 ICNS 内 16、32、64、128、256 像素的图层。界面与打印用 SVG。系统图标使用平台允许的线性图标。图标替换要保留语义与点击区域。

## Windows 甘特图拖动

拖动任务条时，原位置留有虚线轮廓。浮动提示给出预览日期和工期，阶段括号及关联任务按计算后的日期更新。拖动外侧圆点或改接已有依赖时，箭头保持指向后置任务，端点吸附到目标条上。无效连接同时显示红色和原因。

[平移与联动](../Windows/Verification/2.13.10/gantt-move.png) · [进度](../Windows/Verification/2.13.10/gantt-progress.png) · [浅色拉线](../Windows/Verification/2.13.10/gantt-link.png) · [深色拉线](../Windows/Verification/2.13.10/gantt-link-dark.png) · [跨年与长标题](../Windows/Verification/2.13.10/gantt-zoom-150.png)

## 全部场景

| 首页和表格 | 另一个状态 |
| --- | --- |
| [![首页浅色](visual/home-light.png)](visual/home-light.png) | [![首页深色](visual/home-dark.png)](visual/home-dark.png) |
| [![纯表格](visual/table.png)](visual/table.png) | [![窄窗口](visual/compact.png)](visual/compact.png) |
| [![前置与后置对照](visual/predecessors.png)](visual/predecessors.png) | [![拖入父项](visual/drag-hover.png)](visual/drag-hover.png) |
| [![行间让位](visual/drag-gap.png)](visual/drag-gap.png) | [![建议组](visual/review-groups.png)](visual/review-groups.png) |

| 其他场景 | 检查 |
| --- | --- |
| [日期弹窗](visual/monthly-date.png) · [项目日历](visual/monthly-project.png) | 工作日与休息日、底部四个按钮和例外列表 |
| [标注选择](visual/gantt-picker281.png) · [命令查找](visual/find-action28.png) | 默认勾选、立即预览、禁用原因和快捷键 |
| [导入](visual/import.png) · [版本历史](visual/history.png) | 左右对照、滚动与底部主次操作 |
| [试排](visual/review-trial.png) | 底栏显示交付影响、采用或放弃 |
| [屏外连线](visual/scroll-edges.png) · [远距离依赖](visual/relations-long.png) | 130 项计划停在第 70 项，核对被视窗裁切的连线和上下两侧的依赖。 |
| [任务查找](visual/task-finder.png) | 用 Showcase 搜索「试产」。第 2 条是第 15 行，核对名称与阶段两种命中。 |
| [状态改名](visual/field-status.png) · [多选管理](visual/field-options.png) | 打开 Fields 样例，检查内置状态和业务状态分区、多选引用计数及停用开关。 |
| [交付变动](visual/delivery-history.png) | 上表显示版本与交付变化，下表列出任务与字段。 |
| [恢复绑定](visual/feishu-reconnect.png) · [单独改选](visual/feishu-people-exception.png) | 用模拟账号核对只读关联说明和单项人员选择。 |
| [飞书绑定](visual/feishu-base.png) · [回填](visual/feishu-preview.png) | 使用模拟账号，按钮内容、表格对照 |
| [同名责任人](visual/feishu-people.png) | 模拟 11 项任务和两位同名联系人。首次不预选，选中后高亮整行并打勾，右上角可单独指定任务。 |

[选中连线](visual/dependency-selected.png)时，底栏显示关系类型、两端任务名和快捷键。对照上方工作区第 8 项，普通条两端各有一个竖条，圆点在竖条外侧 14 点，进度是下方的小横柄。竖条中心距至少 20 点，两侧各留 5 点命中范围，圆点半径 6 点可点。过短的任务只展开控件，日期对应的条宽不变。里程碑没有工期竖条。

[日期范围](visual/date-range.png)展示任务起止的纵向虚线和表头精确日期。双向依赖及日期范围是两种按需显示的状态。

## AI 回放

报告的首屏依次回答交付日是否变化、有多少任务改期、哪个里程碑受影响。左侧保持紧凑，右侧并列显示旧值和新值。长描述按列宽换行并突出变化部分，日期采用等宽数字。范围窗口为 595 × 294，时间与版本互相定位。

播放器表格从左至右优先显示序号、任务、开始、结束和工期。回放宽度 760 点时，默认给表格 398 点，保证起止日期可见。两种分隔条各有 14 点鼠标命中宽度，双击还原。日期对照图取「追溯改期」播放进度 90%。

[报告](visual/replay-report.png) · [区间](visual/replay-range.png) · [日期对照](visual/replay-dates.png) · [整行新增](visual/replay-add.png) · [聚散慢放（0.25 倍速）](visual/replay-ink.gif) · [连线生成](visual/replay-links.png) · [连线慢放（0.25 倍速）](visual/replay-links.gif) · [跨屏删除](visual/replay-split.png)

[Shared/Design.json](../Shared/Design.json) 的 `motion` 提供动作时长、收拢时间点、光带尺寸、箭头出现时机和倍速。带 Seconds 的数值使用秒，其余进度使用 0 到 1 的比例。

使用「帮助 → 体验 AI 回放」的 240 行示例，内容区 1280 × 720，按 2 倍分辨率采集。示例从本周一开始，日期随运行日变化。定位结束后开始计时。新增参考图取动作时长的 28.5%，删除图取 11%。

- 第 1 步在约 0.25 秒内让出一行，达到正常高度即停。蓝色微粒从左向右聚成笔画，落笔时减速。过渡宽度取行宽的 8.5%，上限 124 点。行首标记在动作进度 16% 至 25% 淡入。浅色下用深蓝微粒，深色下用亮冰蓝，接近字形时收细。蓝光宽度为过渡宽度的 1.14 倍，中心不透明度 16%，上下边缘各 1.25 点。光带经过空白格时没有额外粒子，批量场景只照亮焦点行。表格、甘特条和标签共用同一进度。日期线和周末底色连续。动作时长为 1.56 秒除以 1.15，约 1.36 秒。第 6 步的两处新增共用同一进度。
- 第 1 步甘特条落定后拍摄连线进度 60% 的画面。普通依赖宽 1.25 点，浅色 #427AC1，深色 #78B5F5。关键路径宽 1.5 点，用红色最后绘制。亮点随线头移动，尾光最长 23 点。沿可见路径走完一条线需要 0.60 秒，前 81% 画线，81% 至 96% 展开箭头，最后收光。并联依赖同时开始，串联依赖每层延后 0.27 秒，最多延后两层。
- 第 5 步日期变化沿已有连线传递到里程碑。第 2、7 步先在 0.29 秒内将相关依赖从后置端收回，再消散任务文字。无关连线在行间伸缩，保持连续。
- 编辑区打开项目、切回甘特图或重新显示依赖时，先展示任务条，0.10 秒后从前置端开始画线。手动添加依赖时，先等甘特条移动 0.32 秒，再画出新增的关系。滚动、缩放和切换标签页不重播。
- 第 7 步用 0.94 秒将两处变动带入同一屏。第 2 行和第 222 行从左向右消散，原文字与任务条形成琥珀色粒子，前 74% 内散尽，保持空行至 77%，最后 23% 合拢。动作时长为 1.68 秒除以 1.15，约 1.46 秒，停留 0.44 秒，再用 0.79 秒展开中间区域。
- 单元格和甘特标签改值时，旧字化为暖色微粒，新字由冷色微粒聚成。批量操作只强调重点行，其余行减少粒子。近处同时增删，先合拢旧行再展开新行。
- 倒拖进度时，同一时刻粒子和行边界应能复现。开启系统「减少动态效果」时只核对静态结果。

## 如何更新图册

1. 在 Mac 根目录运行 `./Tests/reference.sh`，在 `.work/reference-images/` 核对八张工作区和首页截图、六张回放截图、查找和字段等四张弹窗截图及 Showcase.aproj。脚本使用隔离资料库、示例任务和真实视图。把所需图片复制到 `docs/visual/`，必要时一起更新样例。
2. 运行 `./Tests/native.sh`。导入、日历、试排、拖放与交付记录等取自 `.work/native-tests/`。屏外连线和远距离关系分别取自 scroll-edges213.png、relations213.png。历史回放图从各自版本的 `docs/visual/replay-add.png` 原样归档至 `docs/visual/versions/`，保留旧版原图。部分原生弹窗截图使用透明背景。对照页使用白色衬底。「同名责任人」为含系统控件的窗口截图，使用原生测试中的两位虚构人员，选择第二行后仅截取该窗口。旧版局部截图在 [screenshots](screenshots/) 中，作历史说明。
3. 更改标志时先检查 ICNS 小尺寸，再运行 `python3 Tools/windows_icon.py` 重新封装。颜色、尺寸或默认列变化时同步更新 Design.json。运行 `python3 Tools/sync.py --check` 确认资源和引用。
4. Windows 端用相同任务、逻辑尺寸、日期、布局和选区截图。核对 100%、125%、150%、200% 系统缩放及窄窗。接受差异要写明原因。不要修改 Mac 参考图来掩盖偏差。
