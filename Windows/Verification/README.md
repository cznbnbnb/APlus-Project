# Windows 实机验收

[2.13.10 回放、剪贴板与安装升级](2.13.10/README.md) · [2.13.8 基准](2.13.8/README.md) · [2.13.8.1 改进与原始问题](2.13.8.1/README.md) · [当前验收状态](../status.json)

1. 用本次要交付的 Git 提交和干净的测试目录，在 Windows 桌面完成[完整构建与测试](../README.md#测试和打包)。在安装版和便携版运行同一份合成计划。
2. 建立 `Windows/Verification/产品版本/README.md`，记录 Git 提交、系统与 DPI、编译器版本、命令、退出码、测试样本、实际观察、未通过项、产物名称和 SHA-256。按 [PRD 模块](../../docs/PRD.md) 分节，每项写明验收步骤和期望结果。截图只用合成数据。原始屏幕录像、日志、账号和真实计划留在本机。
3. 对已在 Windows 通过的模块，把 `status.json` 里的 `version` 改为对应的产品版本，`evidence` 写为相对 Windows 目录的文件路径与章节，例如 `Verification/2.13.8/README.md#home`。未通过或只做过交叉编译的模块保留原值。全部模块通过后才能提高 `verifiedThrough`。
4. 从仓库根目录运行 `python Tools/sync.py --check` 与 `python Tools/sync.py`。将脱敏证据和平台修复通过同一个 PR 交回主仓库。留意旧版本问题中尚未覆盖的真实键鼠、中文输入法、显示缩放和安装升级。

每次交付简述“已验证的版本与提交、修复了什么、还差什么、安装包在哪里”。如果结果只覆盖某种设备或缩放比例，请写出测试范围。
