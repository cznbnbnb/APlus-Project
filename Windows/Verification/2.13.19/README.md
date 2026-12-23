# Windows 2.13.19 更新验收

2026-12-24 · [构建源码 efce837](https://github.com/cznbnbnb/APlus-Project/commit/efce837fa1f82148c11d3c3556e8c8fd4c7af312) · Windows 11 x64，150%（144 DPI）。使用 Swift 6.4.4、.NET SDK 10.0.405、WiX 5.0.2。

## 首次升级等待

一次 2.13.17 升到 2.13.18 的 Windows 事件记录显示，第一轮 MSI 事务开始后约 98 秒，系统才记录还原点创建成功。同一秒事务以 1602（取消）退出。第二轮 Windows 检测到近期已有还原点，跳过创建，安装返回 0。没有证据表明第一次下载失败。这个时间差是旧版的现场记录，不能用于保证新版安装耗时。

## HOME

在独立桌面上用同一份正式 MSI 打开安装和进度窗口。向隔离会话提供旧版标记，实际点击按钮并读取安装属性，确认界面选择先于执行阶段生效。

| 操作 | 预期和实测结果 |
| --- | --- |
| 旧版直接点「更新」 | 默认未勾选，`MSIFASTINSTALL` 为 1，进度页提示准备时可能暂时不动 |
| 勾选「请求创建系统还原点」再更新 | 保留 Windows 默认策略，进度页说明可能等待几分钟 |
| 勾选后再取消勾选 | 恢复默认更新行为 |
| 模拟首次安装 | 只显示安装入口，无还原点选项，保留默认策略 |

程序只为本次交互更新设置 [Windows Installer 的选项 1](https://learn.microsoft.com/windows/win32/msi/msifastinstall)，保留事务回滚、空间检查及进度消息。未更改系统保护设置。打包脚本在编译后的 MSI 中检查动作顺序和条件，覆盖修复、卸载、显式参数、补丁、恢复和静默路径。

## FILE

正式包只读执行 `FindRelatedProducts` 和 `AppSearch`，识别到 2.13.18 及原自定义目录。界面验证停在执行安装之前，保留旧版供在线升级。未对真实安装做覆盖或计时，未主动触发整机还原点。解包核对 MSI、便携 ZIP 和构建目录，470 份文件逐一匹配。

## 构建与校验

```powershell
pwsh -NoProfile -File .\Windows\build.ps1 -Test -Package -OutputRoot 'Dist\2.13.19'
```

完整构建、MSI 条件检查与 `Windows/Tests/verify_release.py` 均返回 0。78 项核心测试、9 项双端一致性测试及 WPF 桌面检查通过。测试使用独立资料库与合成样本。本次仅发布 Windows 更新。

```text
1a189ea68649c203fbc06cdc6575c2f598c00fc682d49ac69bc7b66052f74de7  APlus-Project-2.13.19-win-x64.msi
13ca6899cd6324ac0bed84673b4553759c3c3f21de814a327a815333b27fc3d1  APlus-Project-2.13.19-win-x64-portable.zip
```
