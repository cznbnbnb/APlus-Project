# Windows 2.13.8.1 交互修改与验收记录

对应 [总单 #41](https://github.com/cznbnbnb/APlus-Project-Windows/issues/41) 下的 15 项缺陷和 25 项改进。以 [Windows 2.13.8](https://github.com/cznbnbnb/APlus-Project-Windows/tree/04dbd800cf890a04a3c388a08c691bc2009ac486) 为回归基准，参照 [Mac 2.13.9](https://github.com/cznbnbnb/APlus-Project/tree/7bd0ccd78c7c701bb9916c1a1d129cf555d3d46e) 的问题描述与交互要求。版本号用于 Windows 桌面与安装包，命令行兼容版本仍为 2.13.8。

## 逐项修改

以下列出代码变动。每项的完整验收条件见链接，实测范围见下方记录。保留问题开放状态，便于逐条复核。

| 问题 | Windows 侧改动 |
| --- | --- |
| [#1](https://github.com/cznbnbnb/APlus-Project-Windows/issues/1) | 选中连线后按 Delete 只删除该依赖，Esc 清除选线，支持撤销。 |
| [#2](https://github.com/cznbnbnb/APlus-Project-Windows/issues/2) | 建线要求命中目标条或端点，预览目标与连接方向，松在空白处取消。 |
| [#3](https://github.com/cznbnbnb/APlus-Project-Windows/issues/3) | 日期竖柄、依赖圆点、条身移动和下沿进度分别命中与预览。 |
| [#4](https://github.com/cznbnbnb/APlus-Project-Windows/issues/4) | 右键菜单按单元格、任务及选区分组，常用操作前置。 |
| [#5](https://github.com/cznbnbnb/APlus-Project-Windows/issues/5) | 分析菜单按排期、交付、执行和版本重排。 |
| [#6](https://github.com/cznbnbnb/APlus-Project-Windows/issues/6) | 窗口变窄时把次要命令收进「更多」。 |
| [#7](https://github.com/cznbnbnb/APlus-Project-Windows/issues/7) | Ctrl+K 增加别名、路径和不可用原因，宽窗显示「找功能」。 |
| [#8](https://github.com/cznbnbnb/APlus-Project-Windows/issues/8) | 底栏按操作提示快捷键，纯表格隐藏甘特图例。 |
| [#9](https://github.com/cznbnbnb/APlus-Project-Windows/issues/9) | 在过滤前计算阶段进度、起止日和稳定的折叠标识。 |
| [#10](https://github.com/cznbnbnb/APlus-Project-Windows/issues/10) | Ctrl+F 只展开目标祖先，保留其他分支折叠状态。 |
| [#11](https://github.com/cznbnbnb/APlus-Project-Windows/issues/11) | 提供全部折叠、收起子项及按层级展开。 |
| [#12](https://github.com/cznbnbnb/APlus-Project-Windows/issues/12) | 复用结构数据，折叠时尽量维持鼠标所在行位置。 |
| [#13](https://github.com/cznbnbnb/APlus-Project-Windows/issues/13) | 阶段重命名更新对应分支，作为一次操作撤销。 |
| [#14](https://github.com/cznbnbnb/APlus-Project-Windows/issues/14) | 标签按移除后的索引插入，显示落点，放回原位保序。 |
| [#15](https://github.com/cznbnbnb/APlus-Project-Windows/issues/15) | 压缩短标签，给关闭键留位，加号靠近末页，保留溢出列表。 |
| [#16](https://github.com/cznbnbnb/APlus-Project-Windows/issues/16) | 最近项目支持多选、批量操作与保留搜索和滚动位置。 |
| [#17](https://github.com/cznbnbnb/APlus-Project-Windows/issues/17) | 侧栏可滚动，底部操作允许换行。 |
| [#18](https://github.com/cznbnbnb/APlus-Project-Windows/issues/18) | 按钮支持焦点、键盘激活和 UI Automation 调用。 |
| [#19](https://github.com/cznbnbnb/APlus-Project-Windows/issues/19) | 月历支持点选与拖选，应用前预览补休和工作日影响。 |
| [#20](https://github.com/cznbnbnb/APlus-Project-Windows/issues/20) | 单元格旁选择日期，提供开始约束、依赖间隔和结束日调整。 |
| [#21](https://github.com/cznbnbnb/APlus-Project-Windows/issues/21) | 单任务表单与批量编辑分开，非连续选区可保留或清空字段。 |
| [#22](https://github.com/cznbnbnb/APlus-Project-Windows/issues/22) | 项目开始日与平移天数冲突时显式检查。 |
| [#23](https://github.com/cznbnbnb/APlus-Project-Windows/issues/23) | 交付版号开关、窗口标题与默认文件名共用命名预览。 |
| [#24](https://github.com/cznbnbnb/APlus-Project-Windows/issues/24) | 按当前列组织菜单，增加单列恢复、布局预设、列查找与状态别名。 |
| [#25](https://github.com/cznbnbnb/APlus-Project-Windows/issues/25) | 隐藏完成项时保留含未完成后代的祖先。 |
| [#26](https://github.com/cznbnbnb/APlus-Project-Windows/issues/26) | 裁剪冻结列边界，为底部滚动条预留末行空间。 |
| [#27](https://github.com/cznbnbnb/APlus-Project-Windows/issues/27) | 按字形测宽，在进度分界处按背景分段绘制字色。 |
| [#28](https://github.com/cznbnbnb/APlus-Project-Windows/issues/28) | 表头展示当前位置的阶段与父级路径，支持点击返回。 |
| [#29](https://github.com/cznbnbnb/APlus-Project-Windows/issues/29) | 恢复今天前后三天提示并区分临近与关键任务。 |
| [#30](https://github.com/cznbnbnb/APlus-Project-Windows/issues/30) | 当前行附近显示前后置任务，支持翻页和按连接编辑类型及间隔。 |
| [#31](https://github.com/cznbnbnb/APlus-Project-Windows/issues/31) | 跟随期间接管时拦截首次点击，目标失效时提示并保留返回入口。 |
| [#32](https://github.com/cznbnbnb/APlus-Project-Windows/issues/32) | 按固定 ID 比较改期，增删任务不再清空同批日期变化。 |
| [#33](https://github.com/cznbnbnb/APlus-Project-Windows/issues/33) | 未展示的修改保留未读，按展示的版本确认阅读。 |
| [#34](https://github.com/cznbnbnb/APlus-Project-Windows/issues/34) | 飞书同步增加后台进度和结果入口，继续编辑时保留发送快照。 |
| [#35](https://github.com/cznbnbnb/APlus-Project-Windows/issues/35) | 导入提供工作表、表头、列映射、层级与日期预览。 |
| [#36](https://github.com/cznbnbnb/APlus-Project-Windows/issues/36) | 分析结果可筛选、排序并定位任务，保留原视图。 |
| [#37](https://github.com/cznbnbnb/APlus-Project-Windows/issues/37) | 历史新增交付日变化与关联任务对照。 |
| [#38](https://github.com/cznbnbnb/APlus-Project-Windows/issues/38) | 按历史版本名和完整任务编号检索，区分当前文件名。 |
| [#39](https://github.com/cznbnbnb/APlus-Project-Windows/issues/39) | 悬停时根据命中的标记、日期柄或连线显示对应说明。 |
| [#40](https://github.com/cznbnbnb/APlus-Project-Windows/issues/40) | 大计划常用字段后台顺序提交，文本修改减少整表传输，补充压力测试。 |

## 对照图

同一示例、相同窗口尺寸下，纯表格模式增加「插入」「更多」，底栏改为本次操作提示。截图取自 WPF 窗口内容，系统标题栏、鼠标和独立弹出层可能不在画面中。

| 2.13.8 | 2.13.8.1 |
| --- | --- |
| ![旧版表格](before.png) | ![新版表格](after.png) |

[900 × 535](toolbar-900.png) · [冻结列边界](frozen-edge.png) · [前后置对照](relation-bands.png) · [工作日历](calendar.png)

## 验证

- [WPF 桌面检查](desktop.txt) 共 236 条通过。独立项目库中创建真实 WPF 窗口，离屏渲染，调用控件、路由按键、UI Automation 和编辑命令。含首次启动、输入后重新打开、多选分级、四种依赖方向、日期与进度柄、折叠筛选、历史查找、未读状态、弹窗提交与撤销、三种导入格式和双行表头。部分检查直接调用逻辑，仍需用实体设备复核完整手势。
- [命令行和兼容性](cli.txt) 包含 78 项功能测试与 9 项互操作测试。在 Windows 回读 7 份交换文件，另测 2.9.2 本机库升级、草稿、星标、历史和未读状态。没有在 Mac 上跑本次构建。
- [Swift 引擎](features.txt) 在离线环境检查飞书冲突、后台编辑、重新绑定、419 条记录，以及 250 组人员日历、200 组排期和 1,026 次工期缩短。模拟服务器未写入真实飞书表。
- 桌面缩放及应用内部的 125% / 150% 检查无法替代跨显示器 DPI 测试。仍需人工核验讲述人、真实触控板、多屏焦点、跟随动画中首次点击与飞书线上权限。保留 status.json 中 WINDOW、CLOUD 和整体版本的待验收状态。
- 打包校验比较发布目录、解包后的 MSI、便携 ZIP 与 SHA-256 清单。没有执行系统安装、卸载或代码签名。

## 大计划

同机各取一次，单位为毫秒。工期、改名和责任人从同步提交至刷新完成，折叠为连续 12 次总耗时。包含本地存储与窗口布局开销，机器负载会影响数据。

| 任务数 | 旧版折叠 | 新版折叠 | 旧版工期 | 新版工期 | 新版改名 | 新版责任人 | 两次回车 | 首次按键返回 | 最长 UI 计时间隔 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 74 | 357 | 362 | 146 | 152 | 154 | 101 | 281 | 28 | 281 |
| 5000 | 592 | 450 | 348 | 408 | 213 | 143 | 260 | 8 | 219 |
| 20000 | 745 | 431 | 932 | 848 | 300 | 250 | 483 | 3 | 139 |
| 5000 含依赖 | — | 315 | — | 312 | 171 | 120 | 295 | 3 | 242 |

旧版测试只记录打开、折叠与工期。新版前三组按旧版结构生成，最后一组为三级任务，含双前置依赖并在保存时切换标签。各组检查提交顺序、磁盘内容和按次撤销。1,000 条以上的常用单格提交通过回车或 Tab 进入串行后台保存。大计划改工期仍需完整排期，其他同步入口仍可能出现可感知停顿。

日志中的 first feedback 表示按键处理返回，无法精确代表首帧显示。最长间隔按 15 毫秒计时器采样，含首次处理和布局等待。engine 包含进程通信，JSON 只计初始解析，UI and save bookkeeping 包含其余时间与延迟解析。

## 复现

按[构建说明](../../README.md)备齐依赖，在仓库根目录运行以下命令。测试使用单独的临时项目库。

```powershell
pwsh -NoProfile -File .\build.ps1 -Test -Package -OutputRoot 'Dist\2.13.8.1'
python -S -X utf8 Tests/parity.py --cli 'Dist/2.13.8.1/APlus Project/aplus-project.exe' --read-copies Verification/2.13.8/evidence/exchange
```
