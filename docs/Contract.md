# 两端共用的文件、排期和命令行规则

[PRD](PRD.md) · [CLI 功能清单](../Shared/Capabilities.json) · [参考输出](../Shared/Expected.json) · [实际验收程序](../Tests/parity.py)

双端验收目标是用任一平台直接打开另一端保存的 `.aproj` 文件。Windows 实际兼容性待实机验证。源文件的任务、排期设置与版式随文件移动。历史库、最近记录、临时编辑状态、登录信息和飞书绑定只在当前设备维护。产品版本、文件格式版本和历史记录序号是三个独立概念。

## 文件格式

帮助内容和示例动画留在本机。问题反馈仅在点击后打开固定的公开问卷，不附带项目、路径、账号、截图或日志。表单和历史记录的权限由飞书管理。应用不读取反馈结果。

应用内更新只更换程序。更新清单使用 Sparkle RSS 格式，独立于项目文件、历史版本号与交付版号。保持原项目库位置、五代读写规则以及文件关联，检查和下载时不打开项目库。见[发布约定](../CONTRIBUTING.md#应用内更新)。

UTF-8 JSON，日期按公历 YYYY-MM-DD 存储，按日期而非时间戳运算。对象字段次序可不同，数组顺序有意义。与参考数据对比时，文件内容比较 JSON 语义，revision 比较磁盘上的原始字节。不要自动改写仅打开或预览过的文件。

| 结构 | 需要保留 |
| --- | --- |
| 根对象 | `version`、`name`、`start`、`nextId`、`calendar`、`tasks`。可选 `projectType`、`layout`、`baseline`、`columnLayout`、`trackingLayout`、`fields`、`edition` |
| 日历 | `preset` 取 CN 或 none，`weekend` 以周日为 0，`holidays` 和 `workdays` 为日期数组 |
| 任务 | `id title phase owner duration links progress note`。可选 `start` 是手动下限，不能把求出的日期反填成限制 |
| 关系 | `id` 指向上游固定 ID，`type` 取 FS、SS、FF、SF，`lag` 为带符号整数。可选 `sameTime` 和 `bufferUntil` |
| 项目字段 | `fields.names` 按列键记录别名，`statesByName` 按原状态名记录显示名。`business` 与 `columns[].options` 用稳定 id，改名保留 id。任务 `businessState` 指向业务选项，`values` 按列 id 存字符串数组，文本列存原文，选择列存选项 id。`showLate` 默认 false。`edition` 包含 enabled 和 number。 |
| 结构与执行 | `parentId`、`actual`、`remaining`、`asOf`、`state`、`blocked`、`due` |
| 扩展排期 | `unscheduled`、`continuous`、`extraDays`、`legacyStart`、`fixed`、`source`。原表的时间、工期、编号、父级、连接、状态等原文与换算值分开存 |
| 布局 | `view density scale links critical showBaseline captions captionFields split widths ganttColumns tableColumns`。不同视图独立列序，标签按项目保存 |
| 基线 | 名称、创建时间、开始、结束以及按 ID 索引的 `dates` 与 `titles`。日期跨度是 `{start,end}` |

- v1 基础任务，v2 父子关系，v3 记录实际完工与剩余，v4 灵活开工、待排和其他日历扩展，v5 增加项目字段与交付命名。见 [Fields 样例](../Shared/Fixtures/Fields.aproj) 和 [选项规则](../Sources/Fields.swift)。旧文件仅在需要新功能时升级。高于支持范围的版本拒绝覆盖，提示升级。
- 旧版本的手动起点受项目默认日约束。启用 v4 时需要用 legacyStart 保留此前被截断的日期。读入时列序优先级为 columnLayout、trackingLayout、layout。写出时为旧读者保留可读的降级布局。具体见 [Commands.swift](../Sources/Commands.swift) 的 fileData 与 readScheduledPlan。
- 20,000 项以内。固定 ID 是小于 nextId 的唯一正整数。序号为完整任务数组位置加一，筛选与折叠不重编号。插入后序号可变，ID 不变。子树连续、父在前、父子同阶段。父任务可以有自身工期，阶段标题只是汇总。
- 工期 0 至 10,000，进度 0 至 100。里程碑是零工期。实际完工要求完成，剩余天数与统计日同时提供，已完成不应保留受阻。更完整的边界和循环检查见 [Plan.swift](../Sources/Plan.swift) 与 [Outline.swift](../Sources/Outline.swift)。

## 瀑布计划与敏捷看板

- 2.14 起，两类项目共用 `.aproj`。缺少 `projectType` 的旧项目按 `waterfall`（瀑布计划）打开，新建瀑布计划也省略此字段。敏捷看板使用 v5 和 `"projectType":"agile"`，示例见 [Agile.aproj](../Examples/Agile.aproj)。项目类型独立于表格和甘特图的布局。旧版应用重新保存可能丢失看板类型，跨端编辑看板时请两端都升级到 2.14 或以上。
- 敏捷项目中，新增任务未指定 `start`、`end` 或有效前置时，写入 `unscheduled:true`。仅设置目标日 `due`、进度、负责人或阶段不触发排期。要按项目默认日期和依赖排期，可指定任务的 `"start":"auto"`。仍有待排前置的下游显示「待确认」。
- 看板按已有任务字段归列。进度 100% 归已完成，其他有进度、执行状态或业务状态的任务归进行中，余下归待办。进行中但未估进度时，接口返回 `progress:null`。看板切换状态沿用任务的 `status` 修改规则，保留日期。卡片和列信息由共享引擎生成，文件中只存一份任务。
- 普通 Excel 导出在隐藏单元格 `L3` 写入敏捷标记 `AP214 agile`。作为新项目导入时恢复看板，追加到已有项目时沿用目标项目类型。瀑布计划和外发版不写该标记。

## 排期算法

1. 项目工作日优先级依次为手动补班、手动休假、CN 预设的补班及休假、每周休息。预设日期以本版本源码为准，不能用联网日历悄悄替换。单项可加工作日，连续自然日任务独立运行。日历至少保留一个工作日。
2. 先检查每条边，禁止悬空、自指、同一来源和类型重复以及环。多个关系指向同一来源时，入度按不同来源计数。按拓扑顺序计算，不能依赖表格的显示顺序。
3. 未排任务及受其影响的下游没有可展示的起止日，排除在交期、基线和预测之外。在 v4，显式日期可以早于项目默认日。无显式日期时，按上游最早起点和默认日起算。多前置取满足全部约束的最早开始日。
4. 统一工作日历下，用工作日索引 S、F 表示上游起止，L 为正负间隔，D 为当前任务的 max(工期−1, 0)。下表给出对当前开始日的下界。完成日为开始日后 D 个工作日。
5. 反向迭代得到最晚起止与总时差。零时差标为关键任务，关键连线要结合驱动关系。已完成任务的实际日期作为事实保留。预测值独立计算，不能覆盖计划和基线。

| 关系 | 开始下界 |
| --- | --- |
| FS | F + 1 + L |
| SS | S + L |
| FF | F − D + L |
| SF | S − D + L |
| FS= | F + L，仅用于同刻衔接的里程碑 |

混合日历按接收任务的日历计算。FS 先从上游结束后的下一自然日找可工作的锚点，FS= 使用同日。FF 和 SF 需扣除接收任务的 D。启用缓冲时，下界不早于必要等待，且使用正常间隔与缓冲截止两者的较早值。反推时再对齐上游日历。以 [Link.earliest、Schedule.backward](../Sources/Plan.swift) 与 [相关测试](../Tests/usability.py) 为准。

在周五结束且周末休息时，零间隔 FS 最早周一开工，FS+1 最早周二，FS+2 最早周三。手改联动日期应从零间隔的日期计算偏移，而非把两个自然日直接相减。遇冲突展示可用方案，用户可以撤销。

## CLI 与外部保存

- Windows 目标入口是 `aplus-project.exe`。CLI 与 GUI 共享数据模型及排期引擎。保留 [40 个命令及参数分组](../Shared/Capabilities.json) 和 [完整帮助](../Sources/Commands.swift)，包括 create、impact、batch、review、history、restore、sync。成功 JSON 发 stdout，失败 JSON 发 stderr，退出码分别为 0 和 1。版本与帮助沿用纯文本。
- `capabilities.projectTypes` 列出支持的类型。`create` 在 JSON 顶层接收 `projectType`，`init FILE --project-type agile` 新建空白看板。两者默认 `waterfall`，未知类型拒绝写入。`create`、`init`、`check`、`list` 和 `get` 的回执均含 `projectType`。敏捷任务另有 `lane`，取值为未开始、进行中或已完成。界面把未开始列显示为「待办」，可用 `list FILE --status 待办` 查询。
- `locate FILE --row 2 --name 联调` 返回第 2 行、固定 ID #12。`fields FILE` 返回项目字段定义，`fields FILE --set -` 接收完整定义。修改需沿用稳定标识和预演版本号。`displayStatus`、`displayValues` 只用于显示，业务状态不得反推完成进度。
- 注意字段名差异。CLI 的 id 和 pred 使用固定 ID，row 和 rowPred 对应显示序号。CLI 输出的计算 start 与最早约束 earliest 不可混用。磁盘 asOf 在部分命令回执里为 asof。预演不得写计划、创建历史或修改绑定。命令能力回执需要与实际可用功能相符。
- 先读取当前文件并计算小写 SHA-256。提交比对 `--if-match` 时，检查与写入同属一次互斥操作，过期返回 `stale_project`。整组操作先在内存校验和排期，成功才原子替换。用 [ConcurrentPlan.swift](../Sources/ConcurrentPlan.swift) 中的三方合并行为验收。监听被替换文件时不能只监听已失效的旧文件句柄。
- 同名选择仅存于本机项目的飞书账号绑定。`peopleChoices` 按姓名保存已确认的人员 ID 和按任务固定 ID 指定的例外，人员选择不写入项目文件。换账号不得复用。部门、邮箱等候选信息仅用于展示。
- 单独管理选择后以 `peopleNeedSync` 标记待同步，成功核对后清除。同步时复核原账号仍在候选内，原账号不可见时不能自动改成另一位。命令行的 `peopleChanged` 和 `rememberedPeopleCount` 分别表示选择有待同步的变更和已记住的姓名数。
- 飞书单选（含状态）按单项字符串列表写入。回读兼容单项列表、旧文本和空值，禁止把多个选项静默截成一个。多选忽略顺序。状态和自定义字段参与同步核验。
- 若旧绑定的 `statusColumn` 为「状态（单选）」，则「状态」只作文字备份。仍存在的原文字列保持原值，移除备份不会中断同步。当前单选列优先按字段 ID 识别，旧绑定缺少 ID 时可按项目中明确指定的状态列名核对。同步成功后保存实际使用的字段 ID，不改动项目文件格式。
- 已绑定多维表格的更新以任务固定 ID 对应飞书记录。阶段汇总、序号、阶段归属、大纲级别、父任务 ID、显示顺序、上级路径和父记录由本地计划生成。历史核对取上次确认版本至本次提交快照之间的单个完整版本，按 ID 核对任务业务内容、人员 ID、待匹配姓名和自定义字段。写入只改差异，完整回读才保存回执。保留原有绑定格式和普通电子表格的核对规则。
- `sync FILE --reconnect URL --if-match REVISION` 只读核对已有多维表格，不建立或修复任何云端对象。核对字段类型、任务、人员、顺序、父子关系和层级视图后才保存本机绑定。成功时 `action=reconnect`、`written=false`。`--dry-run` 仅在本机预览。首次写入后核验失败返回 `feishu_verify_failed`。
- `APLUS_PROJECT_HOME` 必须能隔离本地资料库及飞书状态，测试须用临时目录。禁止在公共测试中调用真实登录、同步、替换或清空。可复用 [飞书模拟](../Tests/FeishuFlow.swift)。

## 标准数据与验收

| 输入 | 格式 | 任务 | 预期交付 | 故意覆盖 |
| --- | ---: | ---: | --- | --- |
| [Headset](../Examples/Headset.aproj) | 1 | 18 | 2026-12-30 | 基本关系与里程碑 |
| [Outline](../Examples/Outline.aproj) | 2 | 18 | 2026-12-30 | 子树、乱序固定 ID 与行号 |
| [Tracking](../Shared/Fixtures/Tracking.aproj) | 3 | 3 | 2026-12-18 | 预测交期为 12 月 21 日，计划保持不变 |
| [Mixed](../Shared/Fixtures/Mixed.aproj) | 4 | 8 | 2026-12-18 | 四种连接、同时刻、缓冲、补班、待排及受阻 |
| [Fields](../Shared/Fixtures/Fields.aproj) | 5 | 3 | 2026-12-18 | 列别名、状态显示名、业务状态、多选 ID 和延期显示 |
| [Agile](../Examples/Agile.aproj) | 5 | 7 | 待排 | 敏捷看板三列、进度待估、无固定日期与任务往返 |
| [Review](../Examples/Review.aproj) | 1 | 18 | 2027-01-06 | 基线、分组建议、跨年 |
| [Showcase](../Shared/Fixtures/Showcase.aproj) | 1 | 18 | 2027-01-07 | 双端视觉基准，固定第 8 项 |

在根目录用 Python 3.9 或更高版本运行，无额外 Python 依赖。Windows 示例路径指向实际构建的可执行文件，命令仅作开发验收。

```powershell
python Tools/sync.py --check
python Tests/parity.py --cli ".\Windows\Dist\APlus Project\aplus-project.exe"
python Tests/parity.py --cli ".\Windows\Dist\APlus Project\aplus-project.exe" --write-copies .work\from-windows
```

将新建的 from-windows 目录复制到 Mac 的 .work 下，再用可工作的 Mac CLI 回读。反向也要测。文件夹只应包含上表的全部公开样本。

```sh
python3 Tests/parity.py --cli ./aplus-project --read-copies .work/from-windows
python3 Tests/parity.py --cli ./aplus-project --write-copies .work/from-mac
```

每组测试结果只适用于运行它的机器。另需检查真实窗口、复杂导出效果、系统安装和独立授权的飞书测试表。生成测试数据与应用的实际输出不得互为自动覆盖。只有明确修改了规则时才更新 [Expected.json](../Shared/Expected.json)，逐项评审对旧计划的影响。
