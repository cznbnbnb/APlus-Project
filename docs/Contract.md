# 两端共用的文件、排期和命令行规则

[PRD](PRD.md) · [CLI 功能清单](../Shared/Capabilities.json) · [参考输出](../Shared/Expected.json) · [实际验收程序](../Tests/parity.py)

双端验收目标是用任一平台直接打开另一端保存的 `.aproj` 文件。Windows 实际兼容性待实机验证。源文件的任务、排期设置与版式随文件移动。历史库、最近记录、临时编辑状态、登录信息和飞书绑定只在当前设备维护。产品版本、文件格式版本和历史记录序号是三个独立概念。

## 文件格式

帮助内容和示例动画留在本机。问题反馈仅在点击后打开固定的公开问卷，不附带项目、路径、账号、截图或日志。表单和历史记录的权限由飞书管理。应用不读取反馈结果。

应用内更新只更换程序。更新清单使用 Sparkle RSS 格式，独立于项目文件、历史版本号与交付版号。保持原项目库位置、五代读写规则以及文件关联，检查和下载时不打开项目库。见[发布约定](../CONTRIBUTING.md#应用内更新)。

UTF-8 JSON，日期按公历 YYYY-MM-DD 存储，按日期而非时间戳运算。对象字段次序可不同，数组顺序有意义。与参考数据对比时，文件内容比较 JSON 语义，revision 比较磁盘上的原始字节。不要自动改写仅打开或预览过的文件。

| 结构 | 需要保留 |
| --- | --- |
| 根对象 | `version`、`name`、`start`、`nextId`、`calendar`、`tasks`。可选 `projectType`、`layout`、`baseline`、`columnLayout`、`trackingLayout`、`fields`、`edition`、`cardWorkspace` |
| 日历 | `preset` 取 CN 或 none，`weekend` 以周日为 0，`holidays` 和 `workdays` 为日期数组 |
| 任务 | `id title phase owner duration links progress note`。可选 `start` 是手动下限，不能把求出的日期反填成限制 |
| 关系 | `id` 指向上游固定 ID，`type` 取 FS、SS、FF、SF，`lag` 为带符号整数。可选 `sameTime` 和 `bufferUntil` |
| 项目字段 | `fields.names` 按列键记录别名，`statesByName` 按原状态名记录显示名。`business` 与 `columns[].options` 用稳定 id，改名保留 id。任务 `businessState` 指向业务选项，`values` 按列 id 存字符串数组，文本列存原文，选择列存选项 id。`showLate` 默认 false。`edition` 包含 enabled 和 number。 |
| 结构与执行 | `parentId`、`actual`、`remaining`、`asOf`、`state`、`blocked`、`due`、`priority` |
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

## 2.15.0 工作台

瀑布和敏捷项目都可以打开工作台。切换视图、分列、筛选、排序、叠放和摆放不改变任务原序、固定 ID、项目类型或排期。任务的 `priority` 可为高、中、低，留空时省略。交期日历读取 `due`，无值时显示未设交期。逾期表示尚未完成且交期早于本机今天。工作台的风险筛选取逾期或受阻的任务。排期预测仍使用原有计算规则。两端请使用 2.15.0 或以上版本保存含新字段的文件，旧版重新保存可能丢失新增内容。

| 数据 | 范围与规则 |
| --- | --- |
| 个人视图 | 仅在本机按项目保留，首次保存前保留在当前标签页。不会写入 `.aproj`，命令行无法读取或修改。 |
| `cardWorkspace.views` | 项目共享视图。名称 `name` 必填且唯一。可存 `mode`（`board`、`list`、`calendar`、`free`）、`query`、附加单选字段 `field`、进行中上限 `limit`。 |
| `positions`、`stacks` | 自由板位置以固定 ID 字符串为键，坐标为非负整数 `x`、`y`。每组叠放是 `{"ids":[2,3]}`，至少两张，同一任务至多属于一组。删除任务同步清理位置、叠放与共享视图手动顺序。 |
| `notes` | 项目便签包含唯一 `id`、`text`、`x`、`y`。随原文件和本地版本保存。对外副本会移除整个 `cardWorkspace`。 |

成员候选来自本项目已填的负责人。多人按原有分隔符拆分，同一人同一任务只计一次。优先保留当前选择，按同迭代或同阶段、直接依赖、父子和同级任务的相关数排序，同等相关时优先未完成任务较少者。负责人分列让多人任务出现在每位负责人的列中，结果的 `ids` 只计一次。拖动时替换来源列对应的成员，拖到未指派列只移除该成员。

批量粘贴复用制表符解析，支持多行文字和带引号的单元格。表头提供初始映射，每列可改选或忽略。新增时需要任务名，已有任务按用户当前排序后的固定 ID 逐行写入。单行内容可填充整个选区，多行必须与选中数量一致。空白格保留原值，空行保留对应位置。重开任务会列出将清除的实际完工日。整批通过校验且用户确认后一次应用，可整批撤销。

优先级和工作台布局本身不改变旧文件的排期规则。为旧瀑布计划设置交期沿用 v4 日期迁移。两端同时新增时，本地重新编号的任务连同位置、叠放和手动顺序一起改号。普通 Excel 的隐藏「排期选项」保留任务优先级，作为新项目导入可恢复。个人视图、共享视图与自由板均不导出到 Excel。对外 Excel 还会移除负责人、描述和上述隐藏选项。飞书沿用原同步列，目标日和受阻原因继续参与同步，优先级和工作台配置只保留在项目内。追加导入与飞书反馈回填保留原有优先级和工作台。

### 查询与修改

`workspace FILE` 默认只读，返回共享设置 `workspace`、匹配任务 `board.ids` 和分列 `board.columns`。默认省略便签条目，只显示 `noteCount`。显式传入 `--include-notes` 才包含共享便签全文。`--summary` 只返回概况。用 `--owners ID` 获取成员候选和推荐理由。用 `--view 名称` 读取已保存的共享视图，或用 `--query 查询.json|-` 临时查询。两种方式都不保存筛选。

```json
{
  "group": "owner",
  "filters": ["open"],
  "rules": [{"key":"priority","op":"eq","value":"高"},{"key":"due","op":"soon"}],
  "any": true,
  "sort": [{"key":"due"},{"key":"progress","descending":true}]
}
```

这条查询按负责人分列，在未完成任务中找高优先级或从今天起七天内到期的任务。先按交期升序，同日按进度降序，空值排在最后。

- `group` 默认为 `status`，支持 `owner`、`phase`、`priority` 及项目已有单选字段的 ID。业务状态和自定义选项用稳定 ID，显示名只用于展示。停用项保留已有任务，禁止拖入。
- `text` 支持关键词与 `#固定ID`。`filters` 的条件同时生效。`rules` 默认全部满足，设 `any:true` 后至少符合一项。操作符和快捷条件见 `capabilities.workspace`。排序相同时依次使用 `order` 中的固定 ID 顺序和原始任务顺序。优先级默认高到低。
- `workspace FILE --set 设置.json|- --if-match REVISION --dry-run` 预演共享设置。JSON 只提供要替换的分区，`views`、`positions`、`stacks`、`notes` 各自整体替换，未提供的原样保留。例 `{"stacks":[{"ids":[2,3]}]}` 替换全部叠放，`{"notes":[]}` 清空全部共享便签。先保留同一分区内的其他内容，再预演并使用同一版本正式提交。无净变化时 `saved:false`。
- `context`、`review` 返回 `revision`，可用 `--if-match` 校验。默认只授权 `duration`。`--columns` 接受 `capabilities.proposal.columns` 中的键。新增授权列 `priority`、`due`、`blocked` 均可用空字符串清除。授权建议通过 `progress` 更新状态，完成受阻任务会清除受阻原因，需同时授权 `blocked`。预览 `changes` 会列出连带改动。共享视图、自由板和便签独立通过 `workspace --set` 修改。

## 2.15.1 执行进度、建议与回填

### 执行进度

`progress` 为 0 到 100 的整数。显式进行中且没有估算时可传 `待估`，查询仍返回 `progress:null`。进度大于零或显式进行中才表示已开工。仅受阻或设置业务标签不代表已开工。进度达到 100% 才算已完成。填写实际完工日会一并完成任务。重开已有实际完工日的任务时，需明确清除该日期。粘贴或导入时不会把 99.5% 取整成已完成。

| 前置关系 | 开始或推进当前任务前 | 完成当前任务前 |
| --- | --- | --- |
| 默认、FS、FS= | 前置已完成 | 前置已完成 |
| SS | 前置已开始 | 前置已开始 |
| FF | 无开始限制 | 前置已完成 |
| SF | 无开始限制 | 前置已开始 |

上表适用于零间隔和正间隔。明确的负间隔允许提前。多个前置需同时满足。日期仍按下节计算。间隔缺少实际日期时提示核实，不用计划日或今天代填。已知实际完工日早于按前置实际日期算出的界限时，保留日期并提示核实。

单改、批量、粘贴、选定的建议组、Excel 和飞书回填都检查最终结果。新增违反前置的进度或关系会使整次提交失败。重开前置时不会自动重置下游。旧文件、整版恢复和导入保留历史记录。已有冲突允许修改无关字段，继续推进前须先消除对应冲突。直接命令用内置状态键或业务选项 ID，粘贴和表格回填先按显示名识别。新状态名不能占用其他内置状态的键。

共享实现见 [Changes.swift](../Sources/Changes.swift)，回归见 [Progress.swift](../Tests/Features/Progress.swift)。Windows 桌面任务快照按需返回 `startBlocker`、`finishBlocker` 及对应的 `startBlockerId`、`finishBlockerId` 和 `startBlockerIds`、`finishBlockerIds`。首项 ID 用于跳转，完整列表按前置录入顺序去重。`progressConflict` 提醒核对已有记录，`progressTimingNote` 解释间隔。这些提示不写进项目文件。

`insights FILE --task ID` 返回的 `wait` 仍解释计划日期。新增的 `progressChecks` 对象按同一规则返回 `startBlockerIds`、`finishBlockerIds` 两个固定 ID 数组及适用的 `startBlocker`、`finishBlocker`、`progressConflict`、`progressTimingNote`。无等待时对应数组为空。不指定 `--task` 时省略此对象。

### AI 建议

`context.tasks[].earliest` 返回建议 `start` 的输入值。显式待排为 `pending`，自动排期为 `auto`，其余为最早开始日。受待排前置影响的任务仍保留自己的输入。计算后的起止日只供参考。回传原工期、原前置或原日期输入不会解除原表约束。建议确需解除该约束时要同时授权 `start`。

在 `review` 返回的 `groups` 中取从 1 开始的 `index` 再传给 `--groups`。不指定时采用全部建议进行预演。选组后重新核对前置、授权范围、联动的 `changes` 和排期 `impact`。只有加 `--apply`、未加 `--dry-run` 且有实际变化才写入。正式提交沿用预演时的建议内容、组号、范围和 `--if-match REVISION`。

### Excel 增量回填

`merge FILE 回填.xlsx --if-match REVISION --dry-run` 按固定 ID 比对导出版本、本机当前版本和回填表。缺失或重复的固定 ID 会中止回填，已删除或未匹配的 ID 归入 `skipped`。回填采用导出时的行号解释前置。预演确认后去掉 `--dry-run` 写入，沿用相同版本和所选格子。

- `changes[]` 含 `id`、`title`、`field`、`base`、`current`、`value`、`conflict`、`derived` 和可选的 `warning`。`derived:true` 标识联动项，如完成时清除受阻原因、由结束日和工期倒推待排任务的开始日。
- `linked` 是若干组从 **0** 开始的 `changes` 数组下标。默认跳过冲突项和同组改动。`--use 2.owner,3.duration` 只采用指定格子，参数使用固定 ID 和列键。选择某个联动组时须明确列出整组，包括衍生项。
- 存在 `warning` 的格子及关联项不能强行写入。按提示核对未计算或出错的公式、非法输入、被重新分配的状态或选项、无法满足的开始日和本机已有的实际完工信息。其他独立项仍可单独采用。示例和验证见 [ExcelMerge.swift](../Sources/ExcelMerge.swift) 与 [cli.py](../Tests/cli.py)。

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

- Windows 目标入口是 `aplus-project.exe`。CLI 与 GUI 共享数据模型及排期引擎。保留 [41 个命令及参数分组](../Shared/Capabilities.json) 和 [完整帮助](../Sources/Commands.swift)，包括 create、workspace、impact、batch、review、history、restore、sync。成功 JSON 发 stdout，失败 JSON 发 stderr，退出码分别为 0 和 1。版本与帮助沿用纯文本。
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
