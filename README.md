# Windows Cleanup Audit

**Windows 清理审计** · 中文 Agent Skill · PowerShell 5.1 / 7 · [MIT](LICENSE)

卸载之后，右键菜单为什么还在？两个同名目录能不能删？文件进了回收站，为什么可用空间没变？

这套 Skill 帮你追查 Windows 软件残留、整理自启和 PATH，并核对清理前后的磁盘变化。三个采集脚本可以单独运行。

## 一次调查会怎样进行

> 我卸载了一个软件，右键菜单里还有它。帮我查一下，先别删。

如果菜单指向一块尚未接入的移动硬盘，暂时无法判定目标程序是否已删除。如果另一个同名插件仍被编辑器加载，就保留这个插件，单独核实旧菜单的来源。

| 阶段 | 交付结果 |
|---|---|
| 找来源 | 将安装登记、进程、服务、任务和手动核对的菜单入口关联起来，注明未能核实的部分 |
| 定范围 | 按对象分开列出证据、影响、风险和恢复条件，把仍在使用的数据列为保留项 |
| 看结果 | 复查原位置和功能，分开报告处理量、回收站暂存量和各卷可用空间变化 |

随附的三个 PowerShell 脚本只读取信息，结果输出到当前会话。没有后台服务、遥测或自动删除任务。Skill 提供经授权后的操作指引，宿主 Agent 可能拥有写入权限。需要严格只读时，同时使用宿主提供的只读权限。

## 在 Codex 中试用

从仓库的 **Code → Download ZIP** 下载并解压。将 [skills/windows-cleanup-audit](skills/windows-cleanup-audit) 整个目录放入 Codex 的用户技能目录。默认位置是 `~/.codex/skills/`。保留 `SKILL.md`、`agents`、`references` 和 `scripts` 的相对位置。已有同名版本时先比较差异。

可直接发出下面任一请求。

- “用 $windows-cleanup-audit 只读排查某个桌面程序卸载后留下的右键菜单，区分失效入口和现用组件。”
- “用 $windows-cleanup-audit 查 PATH。网络盘今天没连接，请把无法验证的项单独列出。”
- “用 $windows-cleanup-audit 复查上次整理效果。文件进了回收站，为什么磁盘可用空间没增加？”

也可在 Windows PowerShell 5.1 或 PowerShell 7 中，从此项目根目录单独试用脚本。以下示例只检查项目自带的虚构数据和文件。

```powershell
$tools = Join-Path $PWD 'skills\windows-cleanup-audit\scripts'
& (Join-Path $tools 'Get-PathAudit.ps1') -SamplePath "$tools;$tools;;%UNDEFINED_EXAMPLE%"
& (Join-Path $tools 'Measure-CleanupCandidate.ps1') -LiteralPath $tools
& .\tests\Smoke.ps1
```

测试脚本在临时目录创建两份微型样本，用模拟提供程序测试残留匹配，结束时只移除自己的样本。若系统策略禁止本地脚本，先审阅代码并遵循本机策略。

## 如何读结果

- `Coverage` 表示查询过哪些来源。`Incomplete` 表示该来源未查完整。即使查询成功，某些受保护进程也可能不提供路径。
- `Partial` 为真时，体积没有覆盖全部目标。`LogicalBytes` 不扣除硬链接共享的空间，也不代表删除后能释放的字节。
- `DuplicateOf` 是同一作用域中可能重复的序号，保留原始字段供人工判断。不要整段覆盖 PATH。
- 涉及防火墙和证书时才使用 `Find-ResidueEvidence.ps1 -Product 'ExampleDesk' -Network`。只核对本地登记，不向外部发送扫描结果。

## 隐私与贡献

请使用虚构的最小样本复现问题。提交前检查文件清单，不上传本机诊断报告、注册表导出、证书、账号目录、崩溃转储或含个人信息的截图。开发测试入口是 [tests/Smoke.ps1](tests/Smoke.ps1)。

## 许可证

本项目采用 [MIT 许可证](LICENSE)。
