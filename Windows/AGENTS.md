# Windows 端接手说明

使用 [APlus-Project](https://github.com/cznbnbnb/APlus-Project) 主仓库的完整工作区。先读[根目录约定](../AGENTS.md) 和[构建说明](README.md)。历史独立仓库保留旧版本和问题讨论。

1. 从根目录检查 `git status -sb`、`git remote -v` 及 `git rev-parse HEAD`。如果当前是旧仓库，在旁边另行克隆主仓库，保留原目录及未提交的改动。已有主仓库且主线干净时用 `git pull --ff-only`。不要用 ZIP 覆盖开发目录。
2. 先执行 `python Tools/sync.py --check` 和 `python Tools/sync.py`，了解本次受影响模块与待验项。主线已同时提供共享逻辑和 WPF 实现。优先直接编译，按[本版复测](README.md#本版复测) 实际运行。
3. 由本机承担 Windows 编译、实机检查和打包，不在 GitHub 上编译。在 Windows 桌面会话运行 `pwsh -NoProfile -File .\Windows\build.ps1 -Test -Package`。完整构建会重新编译核心、执行离线测试并生成安装包。检查终端退出码与测试记录，失败时先修复并重测。
4. 本地负责处理编译、依赖、安装、DPI、中文输入法、键鼠、焦点、布局、动画及 Windows 特有缺陷。用短分支 `codex/windows-主题` 将修改以 PR 交回本仓库的 main。发现跨端业务或协议问题，保留最小复现、实际结果和期望结果，交给主维护端统一解决。不得改写共享期望值来消除差异。
5. 用合成项目核对界面及旧文件，验证 MSI 安装、升级、卸载与便携版。保留用户资料，测试云端默认用模拟服务。记录通过和未通过的项目，实测证据放在 Windows/Verification/版本号/。只更新已通过的 status.json 模块。保留未验项。
6. 交付时写明主仓库提交、系统与缩放、实测结果、修复、待办、产物和校验值。将已验收的 MSI 和同目录的 SHA256.txt 交给原发布 Mac 补齐应用内更新。已发布的同版本文件不要覆盖。提交源代码与脱敏证据，不提交安装包和本地工具链。公开发布、操作真实云表或关闭历史问题需另有明确要求。
