# 在 Rio 中打开文件（Windows 11）

需要 Neovim 0.13 nightly、Rio（已实测 0.5.32）和 Windows 自带的 .NET Framework C# 编译器。使用 Windows PowerShell 5.1 或 PowerShell 7，无需管理员权限。

在此目录运行：

```powershell
.\install.ps1
```

- **右键**：文件 →「显示更多选项」→ **Open with Neovim (Rio)**。不改新式右键菜单或全局菜单样式。
- **双击**：在 Windows「设置 → 应用 → 默认应用」中，把需要的扩展名设置为 **Neovim (Rio Terminal)**；安装不会更改默认应用。
- **命令行**：`& "$env:LOCALAPPDATA\NeovimRio\nvim-rio.exe" 'C:\path\notes.txt'`。不传文件则打开或激活同一个专用实例，也可以给这个 EXE 创建快捷方式。

可用 `-Extensions @('.txt', '.md')` 自定义出现在「打开方式」和默认应用中的类型；右键命令仍适用于普通文件。安装器默认从当前 PowerShell 的 PATH 查找 `nvim.exe` 和 `rio.exe`，也可指定 `-NvimPath` / `-RioPath`。如果移动了程序或更换了安装途径，重新运行安装即可。`-PortablePath <目录>` 只构建启动器，不修改注册表。

首次打开时，启动器在文件所在目录启动专用的 Rio + Neovim。后续打开通过本地命名管道发送给同一个编辑器，在当前窗口切换到目标缓冲区，不新建标签页。已打开的文件复用原缓冲区，未保存的修改会保留。普通 `nvim`、Neovide、其他终端或其他 Windows 会话不会参与复用。想从命令行进入同一个实例时，用上面的 `nvim-rio.exe`，而不是普通 `nvim`。建议把该 Rio 窗口留给 Neovim；如果另开 Rio 标签页或窗口，启动器不会猜测要切到哪个终端标签页。切前台是尽力而为，Windows 可能不允许，文件依然会打开。

卸载：若已手动选择了 Neovim 作为默认应用，可以先在设置中改回原应用，再运行 `.\uninstall.ps1`。卸载会清理自己的注册表项和启动器，不会关闭正在运行的编辑器。

## 测试

```powershell
.\test.ps1        # 在隔离配置和临时目录中启动真实 Rio / Neovim
.\test.ps1 -Shell # 额外测试安装、右键 Shell verb、恢复最小化窗口和卸载；要求尚未安装
```

测试会创建和关闭测试用的 Rio 窗口，不修改当前默认应用。Rio 0.5.32 的 Windows ConPTY 后端会把 `-e` 的值拼回原生命令行；升级 Rio 后建议重新运行测试，尤其确认含空格和特殊字符的冷启动路径。
