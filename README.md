# KeyBridge

[English](README.en.md)

原生 macOS 遥控器与手柄多方案按键映射、全修饰键语音输入桥接工具（无第三方运行时依赖）。

## 项目简介

`KeyBridge` 将蓝牙语音遥控器与主流游戏手柄整合为高效的 macOS 桌面控制与语音输入工作流，提供多按键方案、输入法风格的悬浮方案切换窗口（HUD）、前台应用自动识别切换、全修饰键语音触发监测（含 `Ctrl` / `Shift` 与组合键）、浅色/深色外观、中英双语实时切换以及基于 GitHub Releases 的应用内自动更新。

## 主要功能

1. **多按键方案与可视化悬浮切换（HUD）**
   - 自适应多行方案卡片网格，支持创建、编辑、删除多个映射方案；子方案自动继承默认方案并可按单键独立覆写。
   - 支持遥控器或手柄全局切方案键，按下后在当前活动屏幕居中弹出纵向输入法风格的非抢焦悬浮窗口（HUD），支持连按循环、方向键选择与自动收起。
   - 支持前台应用自动切换：为方案绑定一个或多个 macOS 应用，切换至目标软件时自动启用对应方案，切出后恢复默认方案。
   - 每个按键均支持单击、双击、长按三类手势与按住连发，可绑定自定义快捷键、系统/窗口/媒体/鼠标预设、启动指定应用、切换方案或触发语音输入。

2. **扩展语音输入桥接与全修饰键监测**
   - 支持小米蓝牙语音遥控器（RC001 / RC003）BLE ATVV 16 kHz IMA-ADPCM 实时语音解码，并将音频写入虚拟声卡（如 `MiRemoteV 2ch`、`BlackHole 2ch`），不篡改系统默认输入/输出设备。
   - 语音触发键与物理键盘监听完整覆盖全部 9 颗独立修饰键（`Fn`、`左/右 Command`、`左/右 Option`、`左/右 Control`、`左/右 Shift`）、多修饰键组合（如 `左⌃ + 左⇧`）及任意录制快捷键。
   - 支持「按住说话 (Hold)」与「点按切换 (Typeless / 豆包免按)」两种触发模式，同时支持本机麦克风直通与手柄按键触发语音。

3. **遥控器与游戏手柄一体化接入**
   - **小米蓝牙语音遥控器（RC001 / RC003）**：BLE 语音通道 + IOHID 原始报告（兼容 macOS 27 双回调去重与设备级键位中和，退出自动恢复）。
   - **游戏手柄**：基于原生 `GameController` 框架支持后台全局响应，自动识别 Xbox（Series / One / Elite）、PS5 DualSense（含触控板按键）、PS4 DualShock 等标准蓝牙/USB 手柄，内置左摇杆控制鼠标指针与右摇杆像素级平滑滚动（未启用手柄映射时自动折叠子项）。

4. **外观、多语言与 GitHub Releases 更新**
   - 支持「跟随系统 / 浅色 / 深色」三种外观模式实时切换；菜单栏左键与右键单击统一弹出状态与方案菜单。
   - 内置简体中文与英文实时热切换，无需重启应用。
   - 支持检测 [GitHub Releases](https://github.com/trah01/KeyBridge/releases) 新版本，提供应用内下载、签名校验、覆盖安装并自动重启更新流程。

## 运行环境与使用限制

- **操作系统**：macOS 14.0 及以上（Apple Silicon / Intel）
- **编译环境**：Swift 6.0+（Xcode Command Line Tools）
- **虚拟声卡驱动（语音输入必需）**：需在系统中安装 `MiRemoteV 2ch` 或 `BlackHole 2ch`，并在豆包、微信输入法、Typeless 等语音工具中将该虚拟声卡设为麦克风输入源。
- **系统权限**：
  - **蓝牙**：连接小米遥控器 BLE 语音通道。
  - **输入监控（Input Monitoring）**：读取遥控器原始 HID 报告与监测物理键盘修饰键。
  - **辅助功能（Accessibility）**：向目标应用注入自定义快捷键、组合修饰键与模拟鼠标/滚轮事件。
  - **麦克风（可选）**：仅在启用本机麦克风直通或手柄触发语音时需要。
- **已知限制**：应用采用固定标识符（`cn.trah.KeyBridge`）本地签名以保持 macOS TCC 权限稳定；首次在未公证环境下打开 Release 构建包时，如遇系统拦截可在「系统设置 → 隐私与安全性」中点击「仍要打开」或执行 `xattr -dr com.apple.quarantine /Applications/KeyBridge.app`。

## 安装与运行

### 方式一：下载预编译 Release

1. 前往 [Releases](https://github.com/trah01/KeyBridge/releases) 下载最新的 `KeyBridge-macos-*.zip`。
2. 解压后将 `KeyBridge.app` 拖入 `/Applications` 并打开，按「设备连接」页提示完成所需系统权限授权。

### 方式二：从源码测试与编译打包

```bash
git clone https://github.com/trah01/KeyBridge.git
cd KeyBridge

# 运行全量单元测试
swift test

# 编译 Release 版本并生成签名应用包与 Release 压缩包
./scripts/package-app.sh
open dist/KeyBridge.app
```

打包完成后产物位于：
- `dist/KeyBridge.app`：可直接拖入 `/Applications` 运行的应用包
- `dist/KeyBridge-macos-<arch>.zip`：可直接上传至 GitHub Releases 供应用内自动更新识别的归档包

## 配置与日志路径

- **配置文件**：`~/Library/Application Support/KeyBridge/config.json`
- **运行日志**：`~/Library/Logs/KeyBridge/runtime.log`

## 许可证与致谢

- **开源协议**：本项目基于 [`GPL-3.0-only`](LICENSE) 许可证发布。任何基于本项目的修改与再分发版本均须以相同 `GPL-3.0-only` 协议公开完整源代码。
- **技术致谢**：小米遥控器 BLE ATVV 16 kHz ADPCM 语音协议与 macOS IOHID/虚拟声卡协同机制参考了开源项目 [SayAll (`remote-mic-app`)](https://github.com/xxb26553663-star/remote-bridge-hub) 的公开技术方案；本项目全部界面、品牌图标（`Resources/AppIcon.svg`）、手柄映射、多方案切换与更新模块均为独立重新设计与实现，未包含任何第三方专有品牌资产。

## 联系方式与反馈

- **仓库主页**：<https://github.com/trah01/KeyBridge>
- **问题反馈与功能建议**：请通过 [GitHub Issues](https://github.com/trah01/KeyBridge/issues) 提交。
