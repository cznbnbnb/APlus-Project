## 用户能看到的变化

受影响模块和版本

复现步骤与改动后的结果

## 两端核对

- [ ] 补充复测，更新对应日志和产品规则
- [ ] 布局变化已附合成数据的浅色、深色及窄窗截图，或说明不适用
- [ ] 已运行同步资料检查，并列出运行过的测试和环境
- [ ] 说明旧版文件兼容性、Windows 待同步项目和未验证项
- [ ] 已排除个人计划、账号、密钥和本地路径

## 构建与实测

列出测试使用的提交号、系统、命令和结果。未运行的项目写清原因。

- 共享检查 `python Tools/sync.py --check`
- macOS 测试与打包 `./release.sh`
- Windows 实机测试与打包 `pwsh -NoProfile -File .\Windows\build.ps1 -Test -Package`

Windows 局部调整请附复现步骤、缩放比例与复测结果。涉及共享行为时说明两端预期，按[复测约定](../Windows/Verification/README.md)附证据。
