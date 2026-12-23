# APlus Project 双端开发约定

从仓库根目录工作。默认分支是唯一集成主线。每次产品变更同时考虑 macOS 和 Windows，使用同一产品版本、文件规则、测试样例和验收场景。

## 开始修改

1. 先检查当前分支与未提交改动。工作区干净时，拉取主线并从最新提交建立短分支。保留他人的改动。
2. 读[产品需求](docs/PRD.md)、[更新日志](CHANGELOG.md) 和相关模块。查看[分工与验收](CONTRIBUTING.md)。在 Windows 上另读 [Windows/AGENTS.md](Windows/AGENTS.md)。
3. 主维护端负责业务规则、文件与 CLI 协议、排期、数据迁移、交互方案、两端功能实现及版本推进。Windows 端负责本机构建、运行、调试、打包、交互细节和回归记录。

## 改动落点

- 跨端业务逻辑放入 [Sources](Sources/)，由[共享编译清单](Shared/SwiftSources.txt) 交给 Windows 编译。新增共享文件同时更新清单。不要在 Windows 下另存排期、文件、飞书或回放实现。
- Mac 视图在 Sources 下。Windows 视图在 [Windows](Windows/)，进程协议与系统适配在 [Windows/Engine](Windows/Engine/)。两端共用的结果由 Swift 计算，视图负责平台交互和呈现。
- 界面变更同步[设计参数](Shared/Design.json)、[图册](docs/Visual.md) 与两端入口。改命令时同步两端的 Agent 使用说明和[命令清单](Shared/Capabilities.json)。
- 优先保持一段逻辑完整，在接收外部数据的边界做校验。只抽取有复用价值或独立语义的函数。异常处理要恢复、转换错误或清理资源。
- 在临时项目库用合成数据验证。不得提交用户计划、凭据、个人目录、真实项目截图或构建产物。未经明确授权不对真实云表写入。
- 每次产品版本更新按[发布约定](CONTRIBUTING.md#应用内更新)上传到本仓库的 GitHub 正式发布页。GitHub 托管代码与发布文件，按需签发 Windows 更新，不启用云端编译。Mac 本地运行 `python3 -B Tools/publish.py --publish .work/notes.md`，先发布 Mac 更新、双端源码和 Windows 接手说明，无需等待 Windows。Windows 在维护者的 Windows 电脑本地编译、测试、验收和打包。Windows 维护者接到本轮发版验收任务时，验收通过并合入主线后直接运行 `python -B Tools/publish.py --publish-windows <MSI路径>`。命令上传 MSI 并主动请求 GitHub 签发同版本的更新清单。由 Windows 端跟到发布成功，核对上一版能检索到更新及日志。无需移交文件或连接 Mac。普通构建、提交及 PR 不触发发布。

## 提交前

原生测试与图册渲染默认在后台进行。新建测试窗口、表单或提示时沿用现有的后台测试配置，避免弹到用户桌面或截走鼠标点击。临时测试也要放在隔离资料库中。

运行 `python3 Tools/sync.py --check`。Mac 运行 `./release.sh`，Windows 运行 `pwsh -NoProfile -File .\Windows\build.ps1 -Test -Package`。记录实际运行的系统、命令、结果和待验项。只有 Windows 实机验收通过后才更新对应的[验收状态](Windows/status.json)。
