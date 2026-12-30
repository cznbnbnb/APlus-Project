# 把界面操作交给 AI

打开「AI 协作」，安装或更新本机 Agent 工具。在能操作这台电脑的 AI 助手里说出需求即可。每台电脑有自己的星标、顶栏和个人偏好，分享计划不会改动同事的设置。

| 可以这样说 | 助手应当怎么做 |
| --- | --- |
| 取消样机项目的星标，保留在最近项目 | 先按名称查找，再对匹配的文件取消星标。如果同名，先核对路径。 |
| 把刚收起来的样机项目放回最近项目 | 从全部已登记项目找回，保留原来的星标和历史。 |
| 把甘特图放在瀑布后，再把周会的看板和日历并排放 | 调整这台电脑的顶栏，创建并固定一个组合。 |
| 帮我保存一个只看未完成任务的筛选，别影响同事 | 保存为个人视图，保留项目里同名的共享视图。 |
| 查第 6 行负责人上次是谁，只恢复这个人 | 先把行号换成任务编号。检查单元格历史，预览后仅恢复负责人，保留新进度。 |
| 把首版样机装配整体推迟到 12 月 9 日，先看交期 | 找到对应阶段，预演整组平移，列出会跟着变动的任务和预计交付日。 |
| 解散装配阶段，保留里面的任务 | 核对要去掉哪层，预演后报告原任务是否恢复、下级任务归到哪里。 |

## 查命令和项目

从 2.16.1 开始，可用中文关键词、菜单名称或英文命令搜索。以下命令由助手在本机执行。文件路径含空格时用引号包住，FILE 取自查找结果的 `file`。查找范围是本机登记过的项目，包含已从最近列表收起的项目。

```sh
aplus-project capabilities --query 关闭星标
aplus-project projects --query 样机
aplus-project --agent unstar "FILE" --dry-run
aplus-project --agent unstar "FILE"
aplus-project projects --starred
```

可以一次指定多个不同文件。预览会列出每份项目是否需要改动。已取消星标的项目再次执行会返回 `changed: 0`。星标、最近项目和导入合集各自独立。

## 操作对照表

下表省略程序名。AI 写入时在命令名前加 `--agent`。涉及计划内容时先查 `check FILE`，用当前的 `revision` 作为 `--if-match REVISION`。如果计划已变，重新核对。VERSION 是本机历史版本号，ID 是任务固定编号。

| 操作 | 命令示例 | 影响范围 |
| --- | --- | --- |
| 查看或管理项目 | `projects`、`recent`、`drafts`、`collections`、`star FILE`、`unstar FILE` | 本机项目库 |
| 最近项目和导入合集 | `recent --remove FILE`、`recent --add FILE`、`collect 合集名 FILE`、`uncollect FILE` | 保留项目文件 |
| 打开或复制 | `open FILE`、`copy FILE --output 副本.aproj` | 打开会调起应用。复制省略输出路径将创建草稿 |
| 新建与导入 | `create -`、`init FILE --project-type agile`、`demo FILE`、`import 来源.xlsx FILE` | 新项目或草稿 |
| 整理顶栏 | `views pin 甘特图 --after 瀑布`、`views hide 日历`、`views reset` | 本机所有项目，恢复默认保留组合 |
| 自建组合 | `views create 看板 日历 --name 周会 --pin`、`views edit 周会 --axis 上下`、`views swap 周会`、`views remove 周会` | 仅删除指定组合，收起请用 hide |
| 偏好 | `settings --appearance system --resume on --tips off` | 本机外观、恢复上次工作和技巧提示 |
| 保存筛选 | `workspace FILE --personal --put-view -`、`workspace FILE --personal --remove-view 周会` | 有 --personal 时仅本机此项目，省略后随项目共享 |
| 卡片、自由板和分工 | `workspace FILE --query -`、`workspace FILE --owners ID`、`workspace FILE --set -` | 查询或修改指定的视图、位置、堆叠和便签分区 |
| 查任务与排期 | `locate FILE --row 6`、`list FILE`、`get FILE ID`、`check FILE`、`critical FILE`、`insights FILE --task ID` | 只读，包括开工和完成受哪些前置限制 |
| 维护计划 | `project FILE --name 新名称`、`calendar FILE`、`fields FILE`、`layout FILE --links off`、`baseline FILE --set 首版` | 项目内容或布局。项目名称与磁盘文件名分别管理 |
| 维护任务 | `add FILE --title 复测`、`insert FILE --before ID --title 准备`、`update FILE ID --owner 甲`、`delete FILE ID` | 计划中的任务，删除前先预览 |
| 新增阶段 | `add FILE --phase 样机验证 --title 确认测试清单 --dry-run` | 预览阶段和第一项任务。也可以把任务移入已有任务，让它自动转为阶段 |
| 整组平移 | `move-phase FILE ID --start 2026-12-09 --dry-run` | 以原任务 ID 找阶段。要移动单独创建的阶段，用该段首项 ID 并加 `--depth 层级` |
| 解散阶段 | `dissolve-phase FILE ID --dry-run`、`dissolve-phase FILE ID --depth 0 --dry-run` | 前者恢复原任务，直接子任务升一级。后者去掉最外层阶段名，两者都保留全部任务 |
| 层级与排期 | `move FILE ID --direction indent`、`outline FILE -`、`chain FILE 1,2`、`splice FILE 2 --from 1 --to 3`、`adjust FILE 1,2 --by +2` | 计划中的顺序、依赖或工期 |
| 复制与复用 | `duplicate FILE 1,2`、`templates save FILE 周会 --ids 1,2`、`template FILE 周会` | 复制和插入会改变项目。任务、列布局和导入模板保存在本机 |
| 试排与批量改动 | `impact FILE -`、`context FILE --ids 1,2`、`review FILE - --ids 1,2`、`batch FILE - --dry-run` | 预览，应用建议时核对授权范围和当前版本 |
| 历史与回放 | `history FILE --delivery`、`history FILE --since VERSION`、`diff FILE VERSION`、`replay FILE --summary`、`replay FILE --mark-read VERSION` | 本机记录。只有最后一项改变已读状态 |
| 单元格恢复 | `history FILE --id ID --field owner`、`restore FILE VERSION --id ID --field owner --dry-run` | 只恢复该字段，按原排期规则重算。多个来源时用 --source 选择 |
| 导出与回填 | `export FILE 计划.xlsx`、`export FILE 排期.pdf`、`merge FILE 回填.xlsx --dry-run` | 新文件或预览。正式回填前核对字段冲突 |
| 查找数据表 | `sync --tables URL` | 读多维表格目录、记录数和链接。未指定具体表时让用户选择 |
| 首次写入所选表 | `sync FILE --append-to TABLE_URL --dry-run` | 本地预览。确认要增加项目记录和必要列后，用同一链接和 `--if-match REVISION` 发布。以后直接同步原表 |
| 飞书 | `sync FILE --status`、`sync FILE --dry-run`、`sync FILE --unbind --dry-run` | 查询、预览或预览解除本机绑定。解除不会删除原云表 |
| 助手工具 | `agent status`、`capabilities --query 个人视图` | 查询本机工具与可用命令 |

`-` 表示从标准输入提供内容。例如个人筛选可以传入 `{"name":"周会","mode":"list","query":{"filters":["open"]}}`。运行 `aplus-project --help` 查参数。导入时指定 `--save-template` 会保留本机映射规则，仅预览数据时请省略该选项。

飞书命令中，`--to URL` 会新增一张专用表，`--append-to TABLE_URL` 会在选定表内增加本项目记录，`--reconnect TABLE_URL` 只读核对后恢复本机绑定。已绑定的项目直接用 `sync FILE --if-match REVISION` 按固定编号更新。遇到原记录变化要先查看差异。

## 用示例试排阶段

以下命令在仓库根目录运行，只预览[装配分工示例](../Examples/Outline.aproj)。正式修改自己的项目时，换成实际文件和固定 ID，带上 `check` 返回的 `--if-match REVISION`，预览、提交都用同一个版本。

```sh
aplus-project get Examples/Outline.aproj 8
aplus-project --agent move-phase Examples/Outline.aproj 8 --start 2026-12-09 --dry-run
aplus-project --agent dissolve-phase Examples/Outline.aproj 8 --dry-run
aplus-project --agent dissolve-phase Examples/Outline.aproj 5 --depth 0 --dry-run
```

- **读阶段**　第 6 行的固定 ID 是 8。看 `task.phaseSummary` 可知「首版样机装配」有 2 项任务，从 12 月 7 日到 14 日，共 6 个工作日，进度 57%。外层的 `task.duration` 是原任务保留的 2 天，解散后才重新参与排期。
- **平移**　把该阶段移到 12 月 9 日，任务 6 和 7 随之移动，阶段到 16 日结束。看 `impact.shifted` 里的 `direct` 区分直接调整和跟随变化。预计交付日从 28 日变成 30 日。
- **解散**　最后两条命令分别试两种范围。省略 `--depth` 时，编号 8 恢复为普通任务。指定 `--depth 0` 时，从编号 5 开始去掉外层「硬件与结构」，保留内层「首版样机装配」。层级从 0 数起，同名但不相邻的阶段分别处理。

批量操作时可把下面的数组传给 `aplus-project --agent batch FILE - --if-match REVISION --dry-run`。操作按顺序执行，先平移装配，再去掉外层标题。

```json
[
  {"op":"move-phase","id":8,"start":"2026-12-09"},
  {"op":"dissolve-phase","id":5,"depth":0}
]
```

## 仍需在界面完成的操作

- 飞书首次登录、系统权限确认和安装应用更新需要本人操作。真实云表写入前应明确目标和范围。
- 首页的磁盘文件重命名、将草稿移入系统回收站、窗口分离与合并仍由桌面端处理。移出最近项目或取消星标都不会删除文件。
- 回放命令能查记录和标记已读，逐帧播放、拖动窗口和鼠标悬停等交互仍在界面完成。

## 维护检查

[机器可读清单](../Shared/Capabilities.json)和应用内的 `capabilities` 同步发布。新增命令时同步中文操作示例、Mac 与 Windows 的使用说明。运行 [双端协议测试](../Tests/parity.py) 核对命令、帮助、成对操作、中文别名和个人资料隔离。用 [命令行测试](../Tests/cli.py) 覆盖预览、实际提交、重复执行、失效版本与错误输入。
