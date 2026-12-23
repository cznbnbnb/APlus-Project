# Windows 2.13.16 合并与回归

2026-12-23 在 Windows 11 专业版 x64 26300、系统缩放 150% 上，将主线 [aa0497e](https://github.com/cznbnbnb/APlus-Project/commit/aa0497efb24589a2e7f15954e2128fdcd8ec08a7) 合入 Windows 分支。最终构建 [fd097ef](https://github.com/cznbnbnb/APlus-Project/commit/fd097ef5e2dbfda19963f4705d90e5ceafa7526b)。使用 PowerShell 7.7.0、.NET 10.0.405、Swift 6.4.4、Python 3.10.11、WiX 5.0.2。

仅使用隔离项目库、合成计划和飞书模拟服务。WPF 测试在后台窗口运行，截图由应用按 96 DPI 导出。本轮没有重新手动操作实体鼠标。此前的桌面操作与逐帧对照见 [甘特图实测](../2.13.10/Gantt.md) 和 [回放与剪贴板实测](../2.13.10/README.md)。

## GANTT

拖左柄、右柄和整条任务，分别在第一次吸附、上下微动、第二次跨日请求等待中、返回后读取预览。等待时保留上一次有效的日期、任务条、后续任务、阶段和提示，新排期返回后一起切换。上下微动不改变横坐标。三组共 12 项连续性检查通过。

另测固定起止端、休息日、进度点、撤销、取消、丢失鼠标捕获和迟到响应。对 74、5,000 和 20,000 行的合成计划各做 6 次预览，核对任务、后续日期、阶段和文件内容。18 次预览全部通过，预览前后文件字节一致。引擎请求往返耗时中位数依次为 4.85、30.55、104.30 毫秒，未计入界面绘制。

[开始日](gantt-start.png) · [结束日](gantt-end.png) · [原始闪烁复现与修复对照](../2.13.10/Gantt.md#跨日闪烁复测)

## LINK

核对 FS、SS、FF、SF 端点组合、改接、单步撤销、环路拒绝和删除连线。应用内 70%、100%、150% 缩放分别检查交叉线、首尾行吸附和短任务的热区。甘特与依赖共 60 项检查通过，计入 WPF 总数。

[深色模式的连线预览](gantt-link-dark.png)

## 首页、帮助和更新

- 首页提供使用帮助、问题反馈、检查更新。打开 AI 协作，核对演示和回放入口。逐个搜索全部 9 个主题，检查 Ctrl 和 Alt 快捷键、无结果提示、清空后恢复。共新增 14 项 WPF 检查。
- 使用本机 WinSparkle 0.9.4 x64，检查 9 个调用入口及仓库中的更新公钥加载。模拟 11 组发布清单，验证完整 Windows 包、草稿、预发布、无附件、缺 MSI、缺 XML、空包、上传未完成、其他架构和两种跨平台发布顺序。较新的 Mac 包不会遮住可用的 Windows 更新。
- 读取 GitHub 当时的公开发布清单。2.13.16 仅有 Mac 应用和源码，上一组 Windows MSI 与更新清单是 2.13.15。未公开上传或签发新包，未验证真实在线下载、取消后重试、错误签名拒绝和应用内安装全流程。

[首页](home.png) · [AI 协作入门](help-ai.png)

## 文件、飞书和打包

- 命令行 78 项、跨端比对 9 项、WPF 342 项通过。另用前次两端交换的 7 份合成文件运行 9 项兼容测试。五代格式读写、混合备份、历史与未读回放、用户自定义技能保留通过。
- 共享引擎完成 250 组人员日历、200 组排期和 1,026 次工期缩短校验。模拟飞书原表中断后的层级恢复、旧状态列升级与改名、丢失备份、重复同步和字段冲突。没有访问真实云表。
- 确认当前用户没有同名安装、快捷方式或注册项后，用本地 2.13.10 安装包建立合成样例，写入两次修改（含一次 AI），原地升级到 2.13.16，再卸载本次测试安装。三次 msiexec 均返回 0。核对产品注册、开始菜单目标、OpenWith 命令和 470 个已安装文件。升级后和卸载后，项目校验值、最近列表和 3 个历史版本均保留。卸载后复查安装目录、快捷方式及关联注册项已清理。未更改默认打开方式。
- 用 WiX 解出 MSI，与完整解压后的便携包和构建目录核对全部 470 个文件，逐一比对 SHA-256 一致。中文带空格路径下的便携版通过试排、任务组、Excel、交付版、插入任务和逾期判定 6 组检查。

本轮仅更新 GANTT、LINK 的实测记录。其余模块保留原验收范围。多显示器、中文输入法实机组合、全新 Windows 用户、系统减少动画的另一种设置、真实飞书和在线升级仍需专门验证。

## 复测与产物

从主仓库根目录执行，以下命令均返回 0。构建目录与原先运行的版本分开。解包校验使用 WiX 解出的 MSI 文件及同一次构建的 WiX 清单。

```powershell
python Tools/sync.py --check
python Tools/sync.py
pwsh -NoProfile -File .\Windows\build.ps1 -Test -Package -OutputRoot 'Dist\2.13.16'
$out = 'Windows/Dist/2.13.16'
python -I -S -X utf8 Tests/parity.py --cli "$out/APlus Project/aplus-project.exe" --read-copies Windows/Verification/2.13.8/evidence/exchange
wix msi decompile "$out/APlus-Project-2.13.16-win-x64.msi" -x Windows/obj/verify216 -o Windows/obj/verify216.wxs
python -I -S -X utf8 Windows/Tests/verify_release.py Windows/obj/verify216 $out
```

完整解压 ZIP 后，在主仓库用 `python -I -S -X utf8 Windows/Tests/release_scenarios.py --distribution '解压目录/APlus Project'` 核对便携版。本地安装包与便携包的 SHA-256 如下。

```text
1a19aff734ca88cb46c3bf4ead6cdd91243d3aa0bc7eef5211984cae30de6a6d  APlus-Project-2.13.16-win-x64.msi
bf38e87c774ca44c175ae51b8186d798438cad0983c4cf6b14613db473a35e8f  APlus-Project-2.13.16-win-x64-portable.zip
```
