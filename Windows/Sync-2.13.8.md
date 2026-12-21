# Windows 同步指南 · 2.9.2 → 2.13.8

[逐版更新和复测](../CHANGELOG.md) · [完整产品需求](../docs/PRD.md) · [界面图册](../docs/Visual.md) · [文件协议](../docs/Contract.md) · [交给 Windows 助手的指令](../WINDOWS-SYNC.txt)

目标是 **2.13.8，构建 38**。从上次公开版 `v2.9.2-r1` 到这里共 13 条变更，涉及 12 个模块。前四条随 2.13.0 一起交付。从 2.13.0 起有 9 份独立源码快照。表中的版本链接打开当时的 PRD。图片未标「历史」时，均为目标版的界面依据。所有场景使用示例计划或模拟账号。

## 先确定本机缺少什么

在已有 Windows 工程里执行 [WINDOWS-SYNC.txt](../WINDOWS-SYNC.txt)。新版参考包解压到单独目录。在参考目录执行以下命令，第 2 条预览整段变更，第 3 条按本机证据筛选实际待办。路径请替换成已有工程中的记录。

```powershell
python Tools/sync.py --check
python Tools/sync.py --since v2.9.2-r1
python Tools/sync.py --status "D:\Dev\APlus-Windows\Windows\status.json"
```

如果 Windows 从未验收过，请按 [首次实施指引](../WINDOWS-PROMPT.txt) 覆盖全部功能。保留本机修改和各模块证据。仓库中的 [空白模板](status.json) 只用于起步。

## 逐版需求和验收

### 同一批交付的四个阶段

下面四个阶段共用 [2.13.0 PRD](https://github.com/cznbnbnb/APlus-Project/blob/v2.13.0/docs/PRD.md) 和 [操作说明](../docs/APlus-Project-2.13.md)。

| 阶段 | 要实现的行为 | 在 Windows 验收 | 参考图 |
| --- | --- | --- | --- |
| 2.9.3 | 屏外依赖保留可见线段。单击选线，双击编辑。端点拖动优先，序号拖选整行，六点手柄移动。 | 130 行计划停在第 70 项，看第 1 → 130 项的连线。插行后用 `locate` 确认固定 ID。让外部程序删除任务，编辑器应保留其他输入。 | [跨屏连线](../docs/visual/scroll-edges.png) |
| 2.10.0 | 单击前置格才展开上下两组关系。可按名称补全、连续编辑后一起应用。查找窗支持上下巡览。中键双向平移，表头精确到日。 | 在第 70 项改前置及后置，一次撤销。查找「试产」到第二条，按 Esc 回原位。选中里程碑只出现一条日期线。 | [关系](../docs/visual/relations-long.png) · [查找](../docs/visual/task-finder.png) · [日期](../docs/visual/date-range.png) |
| 2.11.0 | 项目内可改列名、内置状态显示名与自定义单选、多选。延期默认隐藏。格式 v5 保存字段和选项 ID。 | [Fields](../Shared/Fixtures/Fields.aproj) 中 closed 仍表示进行中，挂起不改排期。启用延期后承诺日当天不标记，次日未完成才标。改名再导出、回读，引用不变。 | [状态](../docs/visual/field-status.png) · [选项](../docs/visual/field-options.png) |
| 2.12.0 | 外部改期可见旧值和新值，点变化区可暂留。历史可放大、按文件名和内容检索、任取两版对照。交付版独立编号。 | 让 CLI 改工期，核对下游日期。改文件名后查旧名称，在同一时间轴核对变化，恢复为新版本，原快照仍在。 | [版本](../docs/visual/history.png) · [交付变化](../docs/visual/delivery-history.png) |

### 9 份可回看的版本

| 版本与当时的 PRD | 要实现的行为 | 在 Windows 验收 | 参考图 |
| --- | --- | --- | --- |
| [2.13.0](https://github.com/cznbnbnb/APlus-Project/blob/v2.13.0/docs/PRD.md) | 后台只同步点击时的快照，状态单选、阶段汇总、多人责任人。关闭前提示未同步变更。 | 模拟同步中再次编辑，本次只写原快照。关闭时能同步、仅本地关闭或取消。核对标题和人员，保留不确定的列序。 | [绑定](../docs/visual/feishu-base.png) · [回填](../docs/visual/feishu-preview.png) |
| [2.13.1](https://github.com/cznbnbnb/APlus-Project/blob/v2.13.1/docs/PRD.md) | 兼容单选的单元素列表和旧文本。重新关联先只读核对已有表。 | 多个选项意外同时返回时暂停。正确表关联成功且零写入，选错表时保留原绑定。 | [重新关联](../docs/visual/feishu-reconnect.png) |
| [2.13.2](https://github.com/cznbnbnb/APlus-Project/blob/v2.13.2/docs/PRD.md) | 重名按部门选择，可给具体任务单独指定。确认后按项目和账号在本机记忆。 | 先选默认人员，再改一项。排序、重开、CLI 再同步均保留选择。换账号重新确认或忘记选择。 | [默认人选](../docs/visual/feishu-people.png) · [单项改选](../docs/visual/feishu-people-exception.png) |
| [2.13.3](https://github.com/cznbnbnb/APlus-Project/blob/v2.13.3/docs/PRD.md) | 空闲前台先定位再跟随，后台保留提醒。报告区分最终变化和逐步过程，标出里程碑与交付变化。 | 在 240 行演示中查看第 2、222 行同屏变化。用户接管能停止跟随，主动修改后收起入口，历史仍可回看。 | [报告](../docs/visual/replay-report.png) · [历史](../docs/visual/versions/2.13.3-add.png) |
| [2.13.4](https://github.com/cznbnbnb/APlus-Project/blob/v2.13.4/docs/PRD.md) | 行间先让位，文字与甘特条从左至右显现。保留提速 15% 的节奏。 | 第 1、6 步原速新增约 1.36 秒。行内日期线与周末底色连续。后续版已移除波浪。 | [历史](../docs/visual/versions/2.13.4-add.png) |
| [2.13.5](https://github.com/cznbnbnb/APlus-Project/blob/v2.13.5/docs/PRD.md) | 文字按真实笔画聚散。删除先散尽再合拢。局部改值只替换对应单元格和标签。 | 第 2、7 步观察约 1.46 秒的消散与合拢。前 74% 散尽，从 77% 开始合拢。回拖应复现同一帧。 | [跨屏删除](../docs/visual/replay-split.png) · [历史](../docs/visual/versions/2.13.5-add.png) |
| [2.13.6](https://github.com/cznbnbnb/APlus-Project/blob/v2.13.6/docs/PRD.md) | 甘特条落定后再沿路径生长依赖线。普通线蓝，关键线红且置顶。删除先收线。 | 第 1 步核对红色 FS 与蓝色 FF 端点。滚动缩放不重播。纯表格、隐藏连线、减少动画时跳过。 | [连线慢放](../docs/visual/replay-links.gif) · [历史](../docs/visual/versions/2.13.6-add.png) |
| [2.13.7](https://github.com/cznbnbnb/APlus-Project/blob/v2.13.7/docs/PRD.md) | 新增改用冷色细粒聚字，去掉蓝金波浪。粒子聚在笔画和甘特条附近。 | 第 1 步在空白列检查窄光带，空格内无额外粒子。与删除的暖色消散方向、颜色区分。 | [历史](../docs/visual/versions/2.13.7-add.png) |
| [2.13.8](../docs/PRD.md) | 行首标记提前显现。浅色深蓝、深色冰蓝。上下边缘增亮，临近字形时粒子变细。 | 原速和半速都看第 1、6 步。批量新增只突出焦点行，表格和甘特共用进度。实时跟随和历史回放一致。 | [最终新增](../docs/visual/replay-add.png) · [聚散慢放](../docs/visual/replay-ink.gif) |

## Windows 只需实现最终效果

1. **比较画面**　在解压目录打开 [离线图册](../docs/Compare.html#replay-add) 的「整行新增」。选择旧版，左侧固定为 2.13.8，右侧为历史画面。也可直接拖入 Windows 截图。历史帧的取样时间和演示日期有差异，视觉验收使用 [当前设计参数](../docs/Visual.md) 和当前版参考图。
2. **核对行为**　先用 [回读测试](../Tests/parity.py) 验证 7 份样例和五代文件，再验证 [并发编辑](../Tests/ConcurrentEditing.swift)、[回放](../Tests/ReplayTests.swift) 和 [云表模拟](../Tests/FeishuBaseTests.swift) 的等价场景。Swift 测试用于理解输入与预期，在 Windows 运行本机实现。不要向生产表写测试数据。
3. **回填证据**　按 [Windows 验收规则](README.md) 记录实际构建号、DPI、主题、结果与截图。只更新实测通过的模块。本次公开包未附 Windows 安装程序，真实租户和 Windows 实机结果待验。

[查看两次公开版的全部源码变化](https://github.com/cznbnbnb/APlus-Project/compare/v2.9.2-r1...v2.13.8)
