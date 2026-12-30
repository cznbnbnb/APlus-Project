# APlus Project for Windows

本地项目排期工具，支持任务分级、依赖关系、甘特图、关键路径、试排、历史回放和飞书同步。可以用图形界面编辑计划，也可以通过命令行或 AI 助手操作同一份 `.aproj` 文件。

**[下载最新版 Windows 11 x64 安装包](https://github.com/cznbnbnb/APlus-Project/releases/latest/download/APlus-Project-win-x64.msi)**　[使用说明](Windows使用说明.md) · [2.13.8.1 修改与复测](Verification/2.13.8.1/README.md) · [移植基准](Verification/2.13.8/README.md) · [双端主仓库](../README.md) · [MIT + NO CLAUDE 许可](LICENSE)

双击 MSI，输入路径或点「浏览」选择安装文件夹。推荐使用独立的空目录。再次运行同一安装包会显示版本与位置，可打开应用、修复缺失文件或卸载。升级前请保存工作并退出应用。卸载保留项目、草稿和历史记录。

**Windows 2.16.3**　有子任务的任务会自动变成阶段。拖动阶段条左端或中间可整组移动，右键「解散阶段」可恢复原任务。**打开旧计划时，请核对预计交付日。** 阶段自身的工期不再重复计算，依赖阶段的后续任务会按子任务的汇总日期排期。详见[使用说明](Windows使用说明.md)和[本轮四项实测](#本轮四项实测)。

点首页「新建项目」、标签栏的「＋」或按 Ctrl+N、Ctrl+T，选择「瀑布计划」或「敏捷看板」。编辑时直接切换清单、看板、表格、自由板、瀑布、甘特图和日历。左上角会写明上次使用的另一种视图，例如「回到自由板」。

点「瀑布」打开左侧表格和右侧甘特图。点「甘特图」单独查看时间轴。[更多视图](../docs/visual/more-views.png)支持拖入、拖出、右键和图钉。在「更多视图 → 新建组合」中自选两种视图，左右或上下排列。参见[看板和甘特图](../docs/visual/pair-board-gantt.png)、[清单和日历](../docs/visual/pair-list-calendar.png)与[使用说明](Windows使用说明.md)。

在「瀑布」中把一个任务的六点手柄向右拖，看到「降一级」及上级名称再松手。上级变成可折叠的阶段。拖动子任务时，所有上级的汇总条一起更新。拖汇总条的起点或中间，整组按工作日移动。按 Esc 取消，按 Ctrl+Z 一次撤销整组。右键「解散阶段」或移出最后一个子任务，即可恢复原任务。若阶段在第 1 行，给组外任务填入前置 `1FS`，折叠后检查连线是否从汇总条右端出发，拖动整组时核对下游日期。

[Windows 2.16.3 实机验收记录与安装包校验值](Verification/2.16.3/README.md) · [历史版本 2.16.1](Verification/2.16.1/README.md) · [2.15.0](Verification/2.15.0/README.md)

从 Windows 2.16.1 升级到 2.16.3，可在首页左下角点「检查更新」，查看日志并确认下载。下载完成后点「安装更新」。默认不新建系统还原点，勾选「请求创建系统还原点」后，准备阶段可能需要几分钟。直接安装 MSI 时系统可能显示「未知发布者」。

[2.13.20 飞书与反馈验收](Verification/2.13.20/README.md) · [2.13.19 升级验收](Verification/2.13.19/README.md) · [2.13.18 实机验收](Verification/2.13.18/README.md) · [2.13.17 实机验收](Verification/2.13.17/README.md) · [AI 回放与实时跟随](Verification/2.13.17/README.md#agent) · [深色控件](Verification/2.13.17/widgets-dark.png) · [安装和修复](Verification/2.13.17/README.md#安装与升级)

[2.13.16 本机验收记录](Verification/2.13.16/README.md)包含旧项目状态列同步、甘特图预览、帮助搜索和更新检查。2.13.15 可在应用内检查并下载 [2.13.16](https://github.com/cznbnbnb/APlus-Project/releases/tag/v2.13.16)。

[2.13.10 验收结果](Verification/2.13.10/README.md) · [甘特图拖动与闪烁修复](Verification/2.13.10/Gantt.md)

本目录从 [Windows 2.13.8.1](https://github.com/cznbnbnb/APlus-Project-Windows/commit/9334ce25e282f15c4a1e4174dba5b0da2c460f4f) 合入。两次原始提交、[总单与 40 条子项](Verification/2.13.8.1/README.md) 及旧版截图均保留。下面是历史实测画面。

主维护端统一更新功能、交互和两端源码。Windows Agent 按[接手说明](AGENTS.md) 编译、调试、优化细节与打包，在本仓库提交修复和实测证据。旧独立仓库不用再拉取或覆盖。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Verification/2.13.8/evidence/showcase-dark.png">
  <img alt="Windows 版甘特图中的试产计划、任务依赖和关键路径" src="Verification/2.13.8/evidence/showcase.png">
</picture>

## 从源码运行

从 [APlus-Project](https://github.com/cznbnbnb/APlus-Project) 获取完整仓库，保留 `Sources`、`Shared`、`Tests` 和 `Windows` 的同级目录结构。源码包不含编译好的程序。请在 Windows 11 x64 上准备 PowerShell 7、.NET 10 SDK、[Swift 6.4.4 及其运行库](https://www.swift.org/install/windows/)、Visual Studio 2022 的 x64 C++ 构建工具和 Windows SDK。确保 `dotnet` 和 `swiftc` 可在终端执行。在仓库根目录运行以下命令。

```powershell
pwsh -NoProfile -File .\Windows\build.ps1
& ".\Windows\Dist\APlus Project\APlus Project.exe"
```

首次构建需要恢复 NuGet 包，并从 larksuite/cli 下载 Windows x64 版 lark-cli 1.0.99。脚本对压缩包和程序分别校验 SHA-256。离线环境可提前恢复 NuGet 缓存，并将[官方压缩包](https://github.com/larksuite/cli/releases/download/v1.0.99/lark-cli-1.0.99-windows-amd64.zip)中的 `lark-cli.exe` 放入 `Windows/Dependencies/lark/`。若 Swift 运行库不在默认目录，请附加 `-SwiftRuntimeDir '实际的 Runtimes\6.4.4\usr\bin 路径'`。

首次运行可打开首页的「交付评审示例」，在「分析」里开始试排，改变工期并观察交付日。格式 5 支持自定义字段、选项和交付版号。若还需用 2.9.2 打开原项目，请在启用这些功能前另存副本。

## 测试和打包

更新组件使用 [WinSparkle 0.9.4](https://github.com/vslavik/winsparkle/releases/tag/v0.9.4)。首次构建会核对压缩包和 x64 DLL 的 SHA-256。离线构建可将官方包的 `x64/Release/WinSparkle.dll` 放在 `Windows/Dependencies/winsparkle/` 下。发布 MSI 的步骤见[应用内更新](../CONTRIBUTING.md#应用内更新)。

```powershell
pwsh -NoProfile -File .\Windows\build.ps1 -Test -Package
```

- 已打开旧版时，附加 `-OutputRoot "Dist\2.16.3"` 即可输出到独立目录，避免覆盖运行中的文件。
- `-Test` 与 `-Package` 需要 Python 3.9 或更高版本。`-Test` 还需要 Windows 桌面会话。它在独立的临时项目库中验证命令行、跨平台文件、升级、排期、飞书模拟和 WPF 交互。
- `-Package` 需要 WiX 5.0.2 和 Visual Studio x64 C++ 工具。安装包、便携 ZIP 和校验值生成在 `Windows/Dist/`。便携包请完整解压。
- `-UseBundledEngine` 适合已有本地构建、只改动界面时使用。它复用本机的 Swift 程序与运行库，跳过 Swift 编译和 Swift 模拟测试。
- 开发工作区在仓库根目录或其父目录的 `.tools/` 中提供工具链时，脚本会优先使用其中的 .NET、Swift 和 WiX。

## 2.16.3 Windows 接手步骤

1. 在 Windows 11 x64 维护机检查分支、远程和未提交改动。按[接手说明](AGENTS.md)同步主线，记录提交号并确认版本为 2.16.3。使用临时资料库、[样机试用反馈](../Examples/Agile.aproj)和[试产计划](../Shared/Fixtures/Showcase.aproj)的副本。飞书使用离线模拟，不连接真实账号或项目。
2. 在仓库根目录执行下方命令。完整编译共享 Swift 引擎和 WPF，检查每条命令的退出码并保存日志。本轮包含阶段汇总、预览和保存协议变化，不能用 `-UseBundledEngine` 复用旧引擎。

```powershell
git rev-parse HEAD
python -B Tools/sync.py --check
python -B Tools/sync.py
pwsh -NoProfile -File .\Windows\build.ps1 -Test -Package -OutputRoot 'Dist\2.16.3'
python -S -X utf8 -B Tests/updates.py --windows-only
```

3. 先看完整测试日志中的「Windows 阶段协议」结果。[协议测试](../Tests/Features/PhaseBridgeTests.swift)核对预览、写入和撤销。[界面专项](ChartDragChecks.cs)用 WPF 的实际命中区域与拖动处理检查结果。需要单独复现时用 `--test-ui <目录> --rollup-only` 和 `--test-ui <目录> --kanban-only` 分别后台重跑。

```powershell
$app = Join-Path $PWD 'Windows\Dist\2.16.3\APlus Project\APlus Project.exe'
$oldHome = $env:APLUS_PROJECT_HOME
try {
    foreach ($case in 'rollup', 'kanban') {
        $root = Join-Path $env:TEMP ("APlus-$case-" + [guid]::NewGuid())
        $report = Join-Path $root 'Report'
        $env:APLUS_PROJECT_HOME = Join-Path $root 'Library'
        $argsUI = '--test-ui "{0}" --{1}-only' -f $report, $case
        $test = Start-Process -FilePath $app -ArgumentList $argsUI -WindowStyle Hidden -Wait -PassThru
        Get-Content -LiteralPath (Join-Path $report 'test.txt') -Tail 24
        if ($test.ExitCode -ne 0) { throw "$case 测试失败，日志位于 $root" }
    }
} finally {
    $env:APLUS_PROJECT_HOME = $oldHome
}
```

### 本轮四项实测

后台用例使用合成任务和窗口内的坐标。实机另开隔离资料库，在 100%、125%、150% 显示缩放下用鼠标操作，尤其要检查拖拽中断和混合 DPI 双屏。记录窗口大小、缩放、起点、落点、任务编号和撤销后的结果。没有相应设备时注明待验。

1. **把一项任务变成阶段。** 新建瀑布计划，点「新增阶段」，填「试产 / 校准」和首项「产品交付」。为它填负责人、备注、1 天工期及 49% 进度，记下编号。再加「样机验证」「功能测试」「资料准备」。把后三项一起选中后从六点手柄右拖，核对「→ 降一级」和目的地名称，松手后再把「功能测试」移入「样机验证」。单击标题选中母任务，双击改名，点小三角或甘特空白折叠、展开。母任务与手动新建的阶段各只有一条汇总条。核对母任务没有独立工期条、连线手柄、负责人、状态、剩余工期或任务详情菜单。收起中间层再展开，检查进度和工期均未重复计入。
2. **平移整组。** 在周六日休息、无例外的测试日历中，把「功能测试」定为 2026-12-07 开始的 3 天任务，「资料准备」定为 12-10 开始的 2 天任务。汇总应为 12-07 至 12-11，共 5 天。拖子任务的右端和进度点，观察每一层的日期及进度预览，按 Esc 取消。再把「产品交付」的汇总条从 12-07 拖到 12-10，两项应分别在 12-10 至 12-14、12-15 至 12-16，工期仍是 3 天和 2 天。按 Ctrl+Z 一次恢复。再试拖动具名阶段、起点和中部、折叠、快速反向与丢失捕获。原周一拖回前一个周日应对齐原日，文件和历史不变。
3. **核对受限与批改范围。** 另建阶段外的 3 天任务，设为「功能测试」的完成后开始前置，尝试把整组提前到前置完成之前。预览应指出具体前置，松手后没有一项改期。试把子任务都设为待排，检查阶段无条、日期和工期为「待排」。撤销后，在表格里折叠一层，核对全选、填充及多行粘贴只改可见的普通任务。切清单、看板、日历和自由板，确认母任务不重复成卡，按上级名搜索能找到子任务，进行中计数准确。另测只选一部分卡片批改阶段应拦截，选齐整组可改。
4. **恢复原任务。** 将「功能测试」左拖一级，看到「← 升一级」及「恢复为普通任务」再松手，确认「样机验证」恢复。试拖最上层和同级第一项，确认有原因提示，文件不变。在开启和关闭系统动画时分别验证文字方向与回弹。撤销后右键「产品交付 → 解散阶段」，核对其原编号、资料、工期和进度恢复，「功能测试」仍在「样机验证」下。撤销后右键「校准 → 解散阶段」，只去掉「校准」这一级。测试重做、保存和重开。

### 一并验收 2.16.2 的 Windows 改动

1. **看板拖放。** 打开敏捷示例副本，在「待办」第一张卡片上依次试单击负责人、双击标题，再从「开始」按钮拖到「已完成」。松手应只移动这张卡，按 Ctrl+Z 恢复。再从标题、进度和负责人起拖，分别落在列标题、另一张卡、空列提示和底部空白。把第一张拖到第二、三张之间，核对蓝线和放手后的顺序。清除自动排序后才可同列手排，撤销手排应保留上一次指派。增加足够的卡片和负责人列，停在上下沿滚动、左右沿翻列。试快速松手、Esc、切换窗口丢失捕获和移出看板，确认没有误点、重复写入或残留提示。按负责人分列时拖走甲，乙应保留。再在「日历 + 看板」核对未设交期任务的负责人。
2. **同步到选定的飞书数据表。** 按「选择多维表格中的数据表 → 搜索表名 → 下一步 → 核对并确认 → 同步当前计划」的顺序，分两段核验。用 [WPF 选表用例](CloudChecks.cs)核对 15 张模拟表，整本链接不默认选第一张，按名称搜索、选中再清空搜索应保留选择，带表号的链接应预选对应表，取消后不触发同步。用[共享引擎离线用例](../Tests/FeishuBaseTests.swift)核对首次确认中的表名、记录数和补充列。修改任务名后再次同步，原记录编号应保留，不能重复追加或改动其他记录、附件、公式和视图。另查改列名、重新关联、冲突暂停和删除带附件记录的保护。将窗口与引擎结果分别记为离线验证。
3. **AI 回放后的标记。** 在示例副本上用 `--agent` 分别新增、改名、完成、删除不同任务，保留被删任务的编号和原行号。点「查看回放」，播到最后再关闭窗口。核对蓝色新增、紫色修改、绿色完成和黄色删除提示。点「删除」核对原行号、编号、名称。切换表格、瀑布和看板，隐藏再显示标记，在本机重开同一版本。仅查看或收起标记时，文件和历史不应变化。再检查低配机、远程桌面、实时跟随和取消 AI 建议。

### 兼容性和安装回归

1. **连续切换视图。** 在宽度 900、1170、1500 下，分别检查 100%、125%、150% 缩放和深浅外观。对照[原生工具栏](../docs/visual/view-strip.png)逐个切换，按钮等宽，标签不加粗、不截字，图标和下边线保持对齐。清单搜索并筛选两张任务，多选后经瀑布、表格切回清单，再到日历和自由板。核对左上角目的地、项目名、撤销、重做、搜索、筛选、AI、七个默认视图按钮和「更多视图」的位置。表格和甘特图的缩放、各列及自由板的滚动位置可分别恢复。单纯切换后对比原文件和历史版本数。
   - **顶栏与 AI。** 打开「更多视图」拖入、拖出、排序和取消，复查右键、图钉、当前项、窄窗与重启。按 [AI 操作对照表](../docs/AI-CLI.md) 在隔离资料库检查星标、最近项目、合集、组合、偏好、同名个人与共享筛选、模板和单格恢复。打开首页后在终端取消星标，文件与其他列表应保持不变。验证原装 Skill 升级、自定义文件保留。
   - **自定义组合。** 对照[设置小窗](../docs/visual/pair-picker.png)。在瀑布和敏捷中分别试建「看板 + 甘特图」和「清单 + 日历」。检查改名、重名提示、单侧替换、交换、方向、拖动分隔线、双击等分。交换表格与甘特图后，左右滚动时两侧仍须行对齐。放大任一侧再回到组合，核对选中任务。
   - **联动编辑。** 检查两个窗格搜索到一项和零项、改标题与人员、看板拖动、关联阻断、自由板拆叠、日历拖动、甘特拖动与撤销。取消 AI 预览和试排后应留在原组合。重开后在另一项目中复用，再移除组合。仅改组合时项目文件和历史不变。检查原生用例 `PairJourneys`。
   - **鼠标与键盘。** 在「自由板 + 表格」叠放三张卡，表格点第二项，检查自由板是否翻到同一张。多选后拖动分隔线，再全选、清空选择，核对两边的任务编号。表格按方向键、F2、回车、Esc，再点右键、双击详情。直接输入任务名，检查首字和取消。组合带甘特图时用 Ctrl+Alt+G、方向键和 Esc，再缩放时间轴，两个窗格应保持打开。
2. **逐步缩小范围。** 在报告中筛出两项，切到卡片再按 Ctrl+A，核对 AI 和粘贴预览的编号。卡片先筛出两项，甘特图再缩到一项，回清单只应全选这一项。逐个清除范围，确认原筛选仍在。增删任务后直接进入只读演示，核对行号、内容和退出后的视图。
3. **快改与撤销。** 测试完整姓名和更长姓名同时存在、拼音、多选、备注转详情、滚轮及 Ctrl+S。两种顺序填写「进行中」和 50%，重开核对进度。指派后只调同列顺序，第一次撤销只恢复排序，第二次才撤销指派。测试废弃的新增草稿、已离开成员的共享筛选和 Ctrl+D 的作用范围。
4. **前置与进度。** 新建两项，把第二项前置设为 1FS。第一项未完成时，将后项拖入进行中或已完成列，再拖甘特条下沿进度点。预览应说明原因，松开不改文件，点「查看前置」找到第一项。卡片中试填 100% 被拒绝后直接点「查看前置」，改完前置状态后仍选中原卡，原卡进度不变。试填 10%0 和 10%% 均应拒绝。核对多前置、SS、FF、SF、正负间隔和实际完工日。用旧文件副本确认原有冲突只提示、进度保留。
5. **叠放、日历与粘贴。** 先全选，确认不会把整板叠成一组。手选两张叠放，再测试拖到中心停留、翻页、展开、收起、取出、拆开和撤销。折叠时全选只含正面，检查部分成员被筛掉的情况。跨两周、跨月及跨日检查日历。按可见顺序粘贴会打乱排序的日期，核对每个原编号。复制任务组到另一个项目，检查阶段、负责人、工期、交期、内部依赖和源项目。
6. **Excel 与回放。** 常规 Excel 修改状态、交期、受阻原因和待排任务结束日。核对原值、本机值、将写入的值、倒推开始日和联动组。冲突组默认不选，错误单元格有说明且无法勾选。复测旧文件关闭重开、个人视图、AI 预览、低配回放与实时跟随、两万项卡片滚动。再按下方复测表检查既有功能。
7. **安装与发版。** 检查全新安装、从 2.16.1 升级到 2.16.3、卸载、便携包和历史保留。按下节提交 2.16.3 本机证据，通过后仅由 Windows 维护端上传同一次构建的 MSI。最后在 2.16.1 上核对检查更新、更新日志、下载、安装和重开。若测试失败，保留日志和上一版公开包，修复后重跑。

## 本机打包和应用内更新

Windows 维护者在 Windows 电脑上同步主线，记录 `git rev-parse HEAD` 和产品版号，运行上面的完整测试与打包命令。不要用 GitHub Actions 编译。若 Mac 版已先发，请核对当前源码与待补发的版本一致。同一版已有安装包时，本地复测无需替换公开文件。

在 Windows 电脑上完成下表的实机验收，保留同一次构建的 MSI、SHA256.txt 和便携包。将 SHA256.txt 中 MSI 的整行原样复制到 `Windows/Verification/2.16.3/README.md` 的代码块里，合入主线后同步本地。发布时用仓库所有者的 GitHub CLI 登录，按实际版本和目录执行以下命令。

```powershell
python -B Tools/publish.py --publish-windows "Windows/Dist/2.16.3/APlus-Project-2.16.3-win-x64.msi"
```

命令会上传已经验收的 MSI、请求 GitHub 签发并等待发布结果。无需 Mac 远程连接或手动传包。见[发布步骤](../CONTRIBUTING.md#在维护端发布)。在上一版中核对「检查更新」出现对应版本与日志，下载后点「安装更新」，确认已有项目和版本历史保留。

## 本版复测

在临时项目库中使用[样机试用反馈](../Examples/Agile.aproj)的副本。对照[新建选择窗](../docs/visual/project-picker.png)、[浅色看板](../docs/visual/agile-board.png)和[深色看板](../docs/visual/agile-board-dark.png)，验证 100%、125% 和 150% 缩放下的输入、搜索与跨列拖动。

验证飞书账号窗口延迟和取消、补充人员搜索授权及保留待匹配姓名。区分云表编辑权限和通讯录授权。核对诊断日志默认不附、预览和导出。测试结束日期冲突后改选有效日期并撤销。

在上一版 2.16.1 检查更新，确认识别旧版位置。检查默认更新、勾选系统还原点、再取消勾选和首次安装。只有默认交互升级应跳过本次系统还原点。保留安装回滚和用户显式参数。

运行 `python Tools/sync.py` 可查看待验模块，`python Tools/sync.py --since 2.13.8` 可查看移植后新增的交互。Windows 2.13.8.1 已实现部分甘特图改动，先复测现状。

| 操作 | 预期 |
| --- | --- |
| 新建项目 | 首页、标签栏「＋」、Ctrl+N、Ctrl+T 都能选择类型。按 Esc 不留空标签，按回车默认选瀑布计划。试用示例看板应有七张卡片，未修改不写草稿。选择敏捷看板，新增第一张卡片后有草稿，日期待排。打开旧项目不弹选择窗。 |
| 看板进展 | 示例三列分别有 3、2、2 张卡片。搜索「第二轮试用」命中 3 项。点卡片编辑负责人和备注，跨列拖动，点「完成」「重开」，用 Ctrl+Z 撤销并用 Ctrl+Y 重做。 |
| 视图和文件 | 清空搜索，切到表格把「优化配对失败提示」改到 100%，从甘特图点「看板」确认进入「已完成」。保存并重开后仍是看板，未排日期保持待排。用 Mac 回读同一份 .aproj。 |
| AI 创建 | `create` 顶层输入 `"projectType":"agile"`，核对类型、待排数和打开后的卡片。省略类型应创建瀑布计划。 |
| 使用帮助 | 搜索九个主题，验证无结果提示、AI 演示、减少动画、重看、回放和问题反馈。确认问卷不附带项目数据。 |
| 检查更新 | 首页左下角和 Ctrl+K 同步显示检查、下载、安装操作。后台检查不弹窗。悬停预览更新日志。点击查看说明，确认下载后验证 MSI，等点击安装才启动安装程序。取消后能重试。缺包、错误签名不能启动安装。合成项目的待保存、试排、飞书未同步提示保留。检查 MSI 升级、开始菜单、历史、文件关联及便携目录不被覆盖。 |
| 两次打开与实时跟随 | 打开 V1，后台用 `--agent` 写 V2，人工写 V3，再用 `--agent` 写 V4、V5。回前台默认列出 V2、V4、V5，V4 对比 V3。打开弹窗、看报告不改变区间。 |
| 自选区间与历史 | 从历史多选 V2、V4，应包含 V3、V4。改为仅 AI 只剩 V4。按本地时间输入区间，核对 AI 次数与跳过的修改。同秒多次保存时选中最后一版，也能在下拉框精确选版。选中单个历史版本只播放该次。首版提示无前一版。 |
| 可读性与操作 | 在[报告](../docs/visual/replay-report.png)按里程碑和时间筛选，核对修改前后和长文本。拖动列表、表格和详情边界，双击表格分隔线恢复。验证窄窗、两种外观、125% 和 150% 缩放。 |
| 轻量动效 | 在 240 行示例第 1、2、6、7 步检查焦点任务名和分屏增删。对照 replay-title-ink.png、replay-light.png。低图形层级或远程桌面应默认用轻量过渡，连续慢帧后不再画聚散微粒。检查暂停、倒拖、两端日期、行高、最终结果和接管操作。 |
| 回放与撤销 | 首页 240 行样例共七步。播放、暂停、拖进度、调速后计划不变。检查同时改第 2 行与第 222 行。关键依赖在普通线之上。 |
| 甘特图 | 左右竖条分别调整起止日期，外侧圆点建依赖，中间平移。点选一条连线后连续按两次 Delete 不删除任务。Ctrl+Z 恢复。 |
| 文件和飞书 | 用八个合成样本验证五代格式。离线模拟连续改列名、原字段丢失和云端改动冲突。真实项目及云表不参与测试。 |
| 分发 | 全新用户安装、升级、卸载、关联打开、便携包路径含空格和中文。安装后核对 `aplus-project.exe --version`、`capabilities`、内置技能和本地资料保留。 |

实测后按[证据规范](Verification/README.md)更新[已验收模块](status.json)。对照[历史需求](Sync-2.13.8.md)时以当前 [PRD](../docs/PRD.md) 为准。

## 项目结构

桌面界面使用 .NET 10 WPF，在本机启动独立的 Swift 排期进程。两端通过标准输入输出传递 JSON。构建时直接引用根目录的[共享源码清单](../Shared/SwiftSources.txt)、[图标](../Shared/APlusProject.ico)、[设计参数](../Shared/Design.json)、[示例](../Examples/)与[回归样本](../Shared/Fixtures/)。

| 目录 | 用途 |
| --- | --- |
| Engine | 桌面进程协议、结构化回放数据、渲染和系统适配。排期与文件协议直接使用根目录 Swift 源码 |
| Native | Windows SDK 的 SQLite、系统 SHA-256、进程互斥和 LZFSE 压缩接口 |
| SwiftRuntime | 构建时生成的 Windows x64 排期程序与运行库 |
| Dependencies | 构建所需的 [lark-cli 1.0.99](https://github.com/larksuite/cli/releases/expanded_assets/v1.0.99) Windows x64 组件和 [LZFSE 1.0](https://github.com/lzfse/lzfse/tree/lzfse-1.0) |
| Tests | Windows 安装、升级和进程接口测试。CLI、飞书和文件互通测试位于根目录 [Tests](../Tests/) |
| Setup | 生成当前用户安装包、便携 ZIP 和 SHA-256 清单 |
| Dist | 编译发布目录，重新构建时生成 |

应用运行不需要开发工具。测试用临时项目库，不调用用户已登录的飞书账号。程序仅在用户明确选择安装 Agent 工具后，才写入用户目录下的技能和启动脚本。MSI 注册开始菜单和 .aproj 的打开方式，保留已有的个人项目库。

## 平台习惯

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
| 新建项目 | ⌘ N 或 ⌘ T | Ctrl + N 或 Ctrl + T |
| 独立窗口 | ⇧⌘ N | Ctrl + Shift + N |

采用 Windows 自己的窗口按钮、文件对话框、字体和输入法。相同的是内容层级、文字、色彩、行距、交互结果和默认项。Windows 系统或输入法占用组合键时给出本地替代键，同时更新菜单、底栏和帮助。

## 开发注意事项

- `Engine/main.swift` 分派普通命令和供 WPF 进程使用的 `--desktop`。常规命令通过 `aplus-project.exe capabilities` 查看。
- 编辑后按修订摘要比较并保存。文件在此期间被改动时，按固定 ID 进行三方合并。项目路径与版本库关联。不能只备份 SQLite 文件而遗漏草稿和独立项目。
- WPF 的 `--test-ui` 仅用于指定全新、独立的 `APLUS_PROJECT_HOME` 和测试输出目录。它会写测试文件。不要指向真实项目目录。
- MSI 未做 Windows 代码签名。应用内更新使用独立的更新签名。实机验收范围见[2.16.3 验收记录](Verification/2.16.3/README.md)。

## 许可

Windows 版新增内容采用 [MIT + NO CLAUDE 1.0](LICENSE)。除第 2 条界定的 Anthropic 等被排除方外，其他人可免费使用、修改、分发和商用，须保留版权声明、许可及排除条款。该许可按[开放源代码定义第 5 条](https://opensource.org/osd)属于源码公开许可。原有 Mac 代码和第三方组件保留各自许可，详见 [NOTICE](NOTICE.md)。

The Windows contributions are source-available under [MITNC-1.0](LICENSE). Commercial use is permitted for non-excluded parties, subject to the license terms. Upstream and third-party rights are preserved.
