<div align="center">
  <img src="App/Canker/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="120" alt="Canker 图标" />
  <h1>Canker</h1>
  <p><strong>在 iPhone 和 iPad 上查看和控制 Anker Prime 160W 充电器。</strong></p>
  <p>简体中文 · <a href="README_EN.md">English</a></p>
  <p>
    <img src="https://img.shields.io/badge/iOS%20%7C%20iPadOS-27%2B-black?style=flat-square&logo=apple" alt="iOS 27+" />
    <img src="https://img.shields.io/badge/Swift-6-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6" />
    <img src="https://img.shields.io/badge/UI-SwiftUI%20%C2%B7%20Liquid%20Glass-3478F6?style=flat-square" alt="SwiftUI Liquid Glass" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="MIT" /></a>
  </p>
</div>

<p align="center">
  <img src="docs/screenshots/overview.png" width="230" alt="总览" />
  <img src="docs/screenshots/charging.png" width="230" alt="充电模式" />
  <img src="docs/screenshots/energy.png" width="230" alt="能耗" />
</p>

Canker 是 **Anker Prime 160W（A2687）** 的非官方开源 iOS / iPadOS 应用，通过蓝牙直连充电器。
它基于 macOS / Windows 应用 [Charker](https://github.com/qzz0518/Charker) 的协议实现，界面完全用 SwiftUI
原生组件重写，采用 iOS 26 起的 Liquid Glass（液态玻璃）设计语言。

> [!IMPORTANT]
> Canker 是独立项目，与 Anker 无关联、未获其背书。协议层沿用 Charker 在 160W（蓝牙固件 `v0.0.5.2`）上验证过的实现；
> Charker 中标注为「未实机验证」的控制项（如自定义充电模式、固定分配）在这里同样未验证，请谨慎使用。

## 功能

| | |
|---|---|
| **实时总览** | 总功率与 160 W 占用率；每个端口的功率、电压、电流、线材规格、快充协议；最近 5 分钟的堆叠功率曲线 |
| **端口控制** | 单独开关 C1 / C2 / C3；定时关闭（15 分钟 – 8 小时）与倒计时显示 |
| **充电模式** | AI 模式、标准模式（C1 优先 / 双笔记本）、自定义模式（每口 0 或 15–140 W，总计 ≤ 160 W，可自动回到 AI 模式） |
| **屏幕设置** | 亮度、自动锁屏、显示语言、自动旋转与手动方向 |
| **能耗统计** | 按日、按端口累计用电量，7 / 30 天图表，电价换算，CSV 导出 |
| **账号** | 邮箱密码或中国大陆手机号验证码登录，仅用于获取充电器绑定的账号 ID；也可手动填写 |
| **后台与重连** | 蓝牙后台模式与状态恢复，断线后自动重连 |
| **演示模式** | 没有充电器也能体验全部界面；演示数据不会进入能耗记录 |
| **中英双语** | String Catalog 本地化 |

尚未移植：Charker 的封面图片上传、Apple 家庭（Matter）接入，以及 250W（A2345）云端支持。

## 设计

- `TabView` + `Tab`，iPhone 上为可随滚动收起的悬浮玻璃标签栏，iPad 上自动变为侧边栏（`.sidebarAdaptable`）
- `tabViewBottomAccessory` 在其他标签页上方常驻实时功率条
- 卡片使用 `glassEffect`，充电中的端口带端口色调；`GlassEffectContainer` 让相邻玻璃正确融合
- 按钮使用 `.glass` / `.glassProminent`，工具栏使用 `ToolbarSpacer`
- 背景是随负载变化的 `MeshGradient`，让玻璃有内容可折射
- 其余尽量使用系统组件：`Form`、`Gauge`、Swift Charts、`ContentUnavailableView`、`ShareLink`、`Menu`、SF Symbols 动效

## 连接

1. **彻底关闭手机上的 Anker App**——160W 同一时间只接受一个蓝牙连接。
2. 在 **设置 › Anker 账号** 中登录（或手动填写账号 ID）。较新固件只向绑定它的账号推送数据，
   不填写时充电器可能每分钟断开一次并拒绝控制。
3. 在 **总览 › 查找充电器** 中选择你的充电器。之后 Canker 会自动重连。
4. 如需开关端口或定时关闭，在 **设置 › 控制** 中打开「允许控制端口」。

## 隐私

- 充电器数据只经本地蓝牙传输。
- 登录时密码加密后只发往 Anker 服务器，用于查询账号 ID；Canker 只保存这个 ID，不保存密码或令牌。
- 能耗记录与设置只保存在本机。没有 Canker 服务器，不收集任何使用数据。

## 从源码构建

需要 Xcode 27（iOS 27 SDK）。

```bash
git clone https://github.com/cylllllll/canker.git && cd canker
open App/Canker.xcodeproj           # 选择你的开发团队后运行到真机
```

蓝牙需要真机测试；模拟器上可以用演示模式：

```bash
# 以演示充电器启动，并直接打开某个标签页（overview/charging/display/energy/settings）
xcrun simctl launch booted io.github.canker.Canker -demo -tab energy
```

协议与会话层是独立的 Swift Package，可以在 Mac 上直接测试：

```bash
cd Packages/ChargerKit && swift test
```

## 项目结构

```
App/
  Canker.xcodeproj
  Canker/                    SwiftUI 应用（文件夹同步分组）
    App/                     入口
    Views/                   总览、充电、屏幕、能耗、设置、登录
    Support/                 本地化标签、错误提示
    Localizable.xcstrings    英文 / 简体中文
Packages/ChargerKit/
  Sources/A2687Protocol/     帧、TLV、AES-GCM / ECDH 握手、遥测解码（来自 Charker）
  Sources/ChargerKit/        CoreBluetooth 链路、演示链路、ChargerStore、能耗账本、Anker 登录
  Tests/                     Swift Testing / XCTest
Scripts/make-icon.swift      生成应用图标
```

## 贡献

欢迎 Issue 和 PR。反馈设备行为时请附上固件版本和复现步骤；**不要**上传账号 ID、序列号、蓝牙地址或原始抓包。

## 致谢与许可

协议实现来自 [Charker](https://github.com/qzz0518/Charker)，其工作又参考了
[SolixBLE](https://github.com/flip-dots/SolixBLE)、
[Anker_Prime_160W_WebBLE](https://github.com/Hyper-Beast/Anker_Prime_160W_WebBLE) 与
[anker-solix-api](https://github.com/thomluther/anker-solix-api)。

代码以 [MIT 许可证](LICENSE) 发布，详见 [`THIRD-PARTY-NOTICES.md`](THIRD-PARTY-NOTICES.md)。
Anker 商标归其所有者所有，不在本许可范围内。
