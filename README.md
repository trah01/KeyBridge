# KeyBridge

[English](README.en.md)

原生 macOS 遥控器与手柄多方案按键映射、全修饰键语音输入桥接工具（无第三方运行时依赖）。

## 项目简介

**开发初衷**：最初只是拿蓝牙遥控器做 Vibe Coding 语音输入，但在 Vibe 之余和等待 AI 回答的时间里，也想让手里的遥控器真正当回「遥控器」——不止是一支无线麦克风，更能顺手完成翻页浏览、切换窗口与媒体控制。虽然实际用下来，还是键盘快捷键搭配麦克风的开放自由麦更方便一点，不过遥控器买都买了，总不能浪费吧。

`KeyBridge` 将蓝牙语音遥控器与主流游戏手柄整合为高效的 macOS 桌面控制与语音输入工作流，提供多按键方案、输入法风格的悬浮方案切换窗口（HUD）、前台应用自动识别切换、全修饰键语音触发监测（含 `Ctrl` / `Shift` 与组合键）、浅色/深色外观、中英双语实时切换以及基于 GitHub Releases 的应用内自动更新。

## 主要功能

1. **多按键方案与可视化悬浮切换（HUD）**
   - 自适应多行方案卡片网格，支持创建、编辑、删除多个映射方案；子方案自动继承默认方案并可按单键独立覆写。
   - **按已连接设备与布局动态驱动首页按键分配**：自动识别已接入的遥控器型号（如 Apple Siri Remote 第 1 代触控面无方向键款 / 第 2·3 代方向环款、Chrome / Chromecast 语音遥控器、小米遥控器），未能识别时支持手动切换布局方案，直接决定首页展示的快捷键分组，且按遥控器布局**独立记忆**全局切方案键；游戏手柄仅作为可选设备种类，在连接手柄后自动展示。
   - **Apple 触控面滑动手势**：支持第 1/2/3 代 Siri Remote 触控表面四向轻扫手势映射、触控平滑滚动页面与直接移动鼠标指针三种模式，无需私有接口即可将轻扫映射到任意快捷键或 HUD 切方案导航。
   - 支持遥控器或手柄全局切方案键，按下后在当前活动屏幕居中弹出纵向输入法风格的非抢焦悬浮窗口（HUD），支持连按循环、方向键选择与自动收起。
   - 支持前台应用自动切换：为方案绑定一个或多个 macOS 应用，切换至目标软件时自动启用对应方案，切出后恢复默认方案；新建方案内置「SenPlayer / 分栏影音」「虚拟鼠标与网页」「桌面与窗口管理」快捷模板。
   - 每个按键均支持单击、双击、长按三类手势，可绑定：
     - **模拟鼠标与滚动**：四向 60Hz 平滑加速光标移动、窗口左侧栏/右侧区/中央一键跳转与左右区切换、单/双/右/中键模拟点击、左键拖拽开关、自定义窗口相对坐标点击（支持 3 秒倒计时捕获光标位置）、平滑像素/按行四向滚动及锁定窗口区域滚动。
     - **一键虚拟鼠标模式**：任意键触发切换，开启后方向键直接变为 60Hz 平滑光标、确定键变左键（支持双击与按住拖拽）、返回键变右键、菜单键切左右区。
     - **多步组合动作（宏序列）**：串联最多 8 步按键、鼠标定位点击、滚动与延时（内置「移至右区并点击」「移至左栏并点击」等分栏播放器快捷配方）。
     - **完整系统与窗口预设**：自定义快捷键、窗口左/右半屏/最大化/居中、焦点切换（`⇧Tab` / `⌃Tab`）、页面前进后退缩放、媒体快进快退与屏幕亮度控制、启动指定应用、切换方案或触发语音输入。

2. **扩展语音输入桥接与全修饰键监测**
   - 支持小米（RC001 / RC003）与 Chrome / Chromecast 语音遥控器 BLE ATVV 16 kHz / 8 kHz IMA-ADPCM 实时语音解码（8 kHz 自动上采样至 16 kHz），并将音频写入虚拟声卡（如 `MiRemoteV 2ch`、`BlackHole 2ch`），不篡改系统默认输入/输出设备；Apple Siri Remote 等遥控器的语音键也可直接绑定为 Mac 麦克风语音触发键。
   - 语音触发键与物理键盘监听完整覆盖全部 9 颗独立修饰键（`Fn`、`左/右 Command`、`左/右 Option`、`左/右 Control`、`左/右 Shift`）、多修饰键组合（如 `左⌃ + 左⇧`）及任意录制快捷键。
   - 支持「按住说话 (Hold)」与「点按切换 (Typeless / 豆包免按)」两种触发模式，同时支持本机麦克风直通与手柄按键触发语音。

3. **多遥控器与可选游戏手柄接入**
   - **Apple Siri Remote**：支持第 1 代触控面款（无上下左右实体方向键）与第 2/3 代方向环款（含上下左右方向环、中心确认、返回、TV 主页、播放/暂停、Siri、静音与音量键），自动按硬件型号识别对应布局。
   - **Chrome / Chromecast 语音遥控器**：支持方向键、Select、返回、主页、Google 语音键、YouTube / Netflix / 信源切换、电源、静音与音量键及 BLE ATVV 语音通道。
   - **小米蓝牙语音遥控器（RC001 / RC003）**：BLE 语音通道 + IOHID 原始报告（兼容 macOS 27 双回调去重与设备级键位中和，退出自动恢复）。
   - **游戏手柄（可选支持）**：基于原生 `GameController` 框架支持后台全局响应，接入 Xbox（Series / One / Elite）、PS5 DualSense（含触控板按键）、PS4 DualShock 等手柄后自动出现在首页与侧边栏中（未连接时默认不展示），内置左摇杆控制鼠标指针与右摇杆像素级平滑滚动。

4. **外观、多语言与 GitHub Releases 更新**
   - 支持「跟随系统 / 浅色 / 深色」三种外观模式实时切换；菜单栏左键与右键单击统一弹出状态与方案菜单。
   - 内置简体中文与英文实时热切换，无需重启应用。
   - 支持检测 [GitHub Releases](https://github.com/trah01/KeyBridge/releases) 新版本，提供应用内下载、签名校验、覆盖安装并自动重启更新流程。

## 运行环境与使用限制

- **操作系统**：macOS 14.0 及以上（Apple Silicon / Intel）
- **编译环境**：Swift 6.0+（Xcode Command Line Tools）
- **虚拟声卡驱动（语音输入必需）**：需在系统中安装 `MiRemoteV 2ch` 或 `BlackHole 2ch`，并在豆包、微信输入法、Typeless 等语音工具中将该虚拟声卡设为麦克风输入源。
- **系统权限**：
  - **蓝牙**：连接蓝牙语音遥控器及 BLE 语音通道。
  - **输入监控（Input Monitoring）**：读取遥控器原始 HID 报告/事件与监测物理键盘修饰键。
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

### 方式三：GitHub Actions 自动构建与发布 Release

仓库已内置 [CI 工作流](.github/workflows/ci.yml) 与 [Release 发布工作流](.github/workflows/release.yml)：
- 推送或向 `main` 提交 PR 时，自动运行 `swift test --parallel` 并验证 `arm64` / `x86_64` 双架构打包签名。
- 推送语义化版本标签（例如 `git tag v1.1.0 && git push origin v1.1.0`）或在 GitHub Actions 页面手动触发 `Release` 工作流时，自动构建并发布包含 `KeyBridge-macos-arm64.zip`、`KeyBridge-macos-x86_64.zip` 与 `SHA256SUMS.txt` 的 GitHub Release。

## 配置与日志路径

- **独立按键映射配置（可直接编辑 / 导出 / 导入）**：`~/Library/Application Support/KeyBridge/keybindings.json`（保存后自动热加载，伴随同目录写法速查 `keybindings-reference.md`）
- **应用偏好配置**：`~/Library/Application Support/KeyBridge/config.json`
- **运行日志**：`~/Library/Logs/KeyBridge/runtime.log`

## 许可证与致谢

- **开源协议**：本项目基于 [`GPL-3.0-only`](LICENSE) 许可证发布。任何基于本项目的修改与再分发版本均须以相同 `GPL-3.0-only` 协议公开完整源代码。
- **技术致谢**：小米遥控器 BLE ATVV 16 kHz ADPCM 语音协议与 macOS IOHID/虚拟声卡协同机制参考了开源项目 [SayAll (`remote-mic-app`)](https://github.com/xxb26553663-star/remote-bridge-hub) 的公开技术方案；本项目全部界面、品牌图标（`Resources/AppIcon.svg`）、手柄映射、多方案切换与更新模块均为独立重新设计与实现，未包含任何第三方专有品牌资产。

## 联系方式与反馈

- **仓库主页**：<https://github.com/trah01/KeyBridge>
- **问题反馈与功能建议**：请通过 [GitHub Issues](https://github.com/trah01/KeyBridge/issues) 提交。
