# Orca Pets

[Orca](https://orca.dev/) 的 macOS 桌宠插件。宠物浮在其他窗口上方。任务需要你处理或一轮对话结束时，它会弹出气泡。点击气泡可回到 Orca。

## 安装

需要 macOS 13 或更新版本和 Orca 1.4.321 或更新版本。插件附带 Apple Silicon 与 Intel 通用程序。已在 Apple Silicon 上测试，Intel 版本仅完成编译。

在 Mac 本机执行以下命令，或从 [Releases](https://github.com/THU-syh/orca-pets/releases) 下载插件 ZIP，解压后在 Orca 中从文件夹安装。

```sh
orca plugin install THU-syh/orca-pets --ref v1.2.0 --json
```

按 Orca 提示核对来源和权限后确认安装。点击状态栏的 **Orca Pets**。应用仅做了本地签名，未经 Apple 公证，macOS 可能阻止首次启动。你也可以从源码构建。

## 使用

- 首次启动优先使用本机已导入的 Lulu，否则尝试其他可用宠物。没有素材时，点击爪印导入。
- 支持 ZIP、文件夹或 `pet.json`。宠物包需包含一份清单和对应图集。支持 1536 × 1872 和 1536 × 2288 两种标准 Codex 布局。
- 拖动宠物调整位置。单击查看进行中、待处理和完成未读的任务，点击任务跳到对应会话。查看后，完成项从列表消失。右键切换宠物、调整大小、管理提醒或退出。更新或卸载前请先退出桌宠。

公开版不包含第三方宠物图像。请使用有权使用的素材。项目许可证仅适用于本仓库中的代码。

## 权限与隐私

Orca 以当前账户运行 Node.js worker。它申请 `agent:read`，接收终端任务变化并向本机应用发送刷新信号。信号不包含会话内容。

Swift 应用每 5 秒及收到刷新信号时通过 Orca CLI 获取状态。为识别任务变化，程序会在内存中读取会话标题和最近回复。气泡默认显示任务标题。回复预览和查询已配对远程主机默认关闭。插件不向作者发送数据。

应用以只读方式查询本机 Orca 默认配置的活动标签页和未读标记。跳转到聊天时，请展开 Orca 侧栏的对话列表，并确保同一工作区内的对话标题唯一。

右键选择 **启用快速跳转…**，在 macOS 的 **系统设置 → 隐私与安全性 → 辅助功能** 中允许 Orca Pets。授权后桌宠可通过辅助功能直接点击 Orca 的会话按钮。未授权或无法定位按钮时，桌宠会尝试使用 Orca CLI 的电脑操作功能，该功能也需要相应权限。更新后若再次显示此菜单项，请重新授权。

导入的宠物保存在 `~/Library/Application Support/Orca Pets/Pets`。插件也会读取 Orca 已导入的自定义宠物。

## 从源码构建

需要 Xcode 命令行工具、Orca CLI 和 Node.js。仓库包含预编译的应用以支持直接安装。以下命令会用本机编译结果替换工作副本中的应用。

```sh
./build.sh
"Orca Pets.app/Contents/MacOS/OrcaPets" --check-bundle
orca plugin test . --json
orca plugin check . --json
orca plugin install . --json
```

Copyright © 2026 THU-syh · [GPL-3.0-only](LICENSE)
