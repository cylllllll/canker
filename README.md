<div align="center">
  <img src="docs/icon.png" width="120" alt="Canker 图标" />
  <h1>Canker</h1>
  <p><strong>在 iPhone 和 iPad 上查看和控制 Anker Prime 160W 充电器。</strong></p>
  <p>简体中文 · <a href="README_EN.md">English</a></p>
  <p>
    <a href="https://github.com/cylllllll/canker/stargazers"><img src="https://img.shields.io/github/stars/cylllllll/canker?style=flat-square" alt="GitHub Stars" /></a>
    <img src="https://img.shields.io/badge/iOS%20%7C%20iPadOS-27%2B-black?style=flat-square&logo=apple" alt="iOS 27+" />
    <img src="https://img.shields.io/badge/Swift-6-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6" />
    <img src="https://img.shields.io/badge/UI-SwiftUI%20%C2%B7%20Liquid%20Glass-3478F6?style=flat-square" alt="SwiftUI · Liquid Glass" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="MIT" /></a>
  </p>
</div>

<p align="center">
  <img src="docs/screenshots/overview.png" width="200" alt="总览" />
  <img src="docs/screenshots/settings.png" width="200" alt="设置" />
  <img src="docs/screenshots/welcome.png" width="200" alt="首次设置" />
</p>
<p align="center">
  <img src="docs/screenshots/ipad.png" width="820" alt="iPad 上的总览" />
</p>

Canker 是 **Anker Prime 160W（A2687）** 的非官方开源 iOS / iPadOS 应用，通过蓝牙直连充电器，不经过任何云端。

它的协议层来自 macOS / Windows 应用 [Charker](https://github.com/qzz0518/Charker)，界面则用 SwiftUI 原生组件重写，
采用 iOS 26 起的 **Liquid Glass（液态玻璃）** 设计语言，iPhone 与 iPad 共用一套代码。

> [!IMPORTANT]
> Canker 是独立项目，与 Anker 无关联、未获其背书。
> 协议层沿用 Charker 在 160W（蓝牙固件 `v0.0.5.2`）上验证过的实现，但 **Canker 本身尚未在真机上完成验证**。
> Charker 标注为「未实机验证」的控制项（自定义充电模式、固定分配）在这里同样未验证，请谨慎使用。
> 欢迎有设备的朋友反馈测试结果。

## 目录

- [功能](#功能)
- [设计](#设计)
- [安装与连接](#安装与连接)
- [常见问题](#常见问题)
- [隐私](#隐私)
- [从源码构建](#从源码构建)
- [工作原理](#工作原理)
- [项目结构](#项目结构)
- [路线图](#路线图)
- [贡献](#贡献)
- [致谢与许可](#致谢与许可)

## 功能

| 模块 | 内容 |
|---|---|
| **实时总览** | 总功率与 160 W 占用率；每个端口的功率、电压、电流、线材规格（60 W / 100 W / 240 W EPR）、快充协议（Apple PD、三星、华为 SCP、小米等）；最近 5 分钟的堆叠功率曲线 |
| **端口控制** | 单独开关 C1 / C2 / C3（浮动玻璃开关，关闭充电中的端口前会确认）；定时关闭：常用档位或自定义 1 分钟至 23 小时 55 分钟，实时倒计时，可随时取消；显示所连设备的 USB 厂商与 ID |
| **充电模式** | AI 模式；标准模式（C1 口最高功率优先 / 双笔记本）；自定义模式（每口关闭或 15–140 W，总计不超过 160 W，可选「自动回到 AI 模式」） |
| **屏幕设置** | 亮度（25–100%）、自动锁屏（30 秒至 12 小时）、显示语言（英 / 简中 / 日 / 德）、自动旋转与手动方向 |
| **能耗统计** | 移植 Charker 的能耗账本：本次 / 今天 / 本周 / 本月 / 全部；能量、平均、峰值趋势图（按小时 / 日 / 月）；端口构成；负载分布；每段连接旅程；可手动结束本次统计；按电价估算费用；按范围清空；导出 CSV / JSON |
| **自定义屏保** | 导入最多 4 张图片，拖动裁剪、缩放、暗角；可显示在 3D 模型屏幕上；推送到充电器实体屏幕（带不可撤回确认与进度），并可重新指定已推送的封面 |
| **多台充电器** | 保存多台充电器，重命名、切换、忘记；序列号相同的设备自动合并 |
| **Anker 账号** | 邮箱 + 密码，或中国大陆手机号 + 短信验证码登录，仅用于获取充电器绑定的账号 ID；也可手动填写 |
| **后台与重连** | 蓝牙后台模式与状态恢复；断线后指数退避自动重连；记住上次连接的充电器 |
| **演示模式** | 内置模拟充电器，没有设备也能体验全部界面和控制；演示数据不会进入能耗记录 |
| **诊断** | 连接日志；导出诊断报告（连接阶段、读数、固件信息，序列号 / 蓝牙地址 / 账号已脱敏） |
| **iCloud 同步** | 多台设备共享能耗记录（按设备合并，不重复计算）、Anker 账号 ID、充电器和设备名称；一台设备连着充电器时，其他设备通过 iCloud 实时查看读数（约 3 秒刷新，只读） |
| **首次设置** | 欢迎页 → 登录 Anker 账号 → 查找充电器，也可直接进入演示 |
| **多语言** | English / 简体中文（String Catalog） |

Charker 中不适用于 iOS 的功能没有移植：Mac 菜单栏读数、应用内自动更新、Apple 家庭（Matter）。250W（A2345）暂不支持。

## 设计

首页是 **Anker 官方的 A2687 3D 模型**，与 Charker 使用的是同一份素材（转换为 USDZ，由 RealityKit 渲染）：
屏幕贴花替换为实时读数（或你选的屏保），正在输出的端口亮起黄色，插着线的端口会显示插头和线缆。
拖动旋转，双指缩放，双击复位。模型及其贴图版权归 Anker 所有，不在 MIT 许可范围内，见 [`THIRD-PARTY-NOTICES.md`](THIRD-PARTY-NOTICES.md)。

界面按 Liquid Glass 的层级来组织，而不是把所有东西都做成玻璃：

| 层级 | 内容 |
|---|---|
| 背景层 | 纯系统背景色，没有渐变 |
| 内容层 | 3D 模型、读数、图表，放在实色卡片上 |
| 控件层 | 浮在内容之上的 Liquid Glass：端口开关（`GlassEffectContainer` 中带 USB-C 图标的玻璃胶囊，开启时染成充电器接口原本的蓝色）、工具栏、标签栏、`tabViewBottomAccessory` 实时功率条、`.glass` / `.glassProminent` 按钮 |

只有三个标签页：总览、能耗、设置。充电模式、充电器屏幕和屏保都是设置项，放在设置里。

配色克制：**黄色代表充电**，所有正在输出功率的读数都是黄色；C1 / C2 / C3 端口用 USB-C 图标和充电器接口原本的蓝色；其余保持中性灰。
浅色模式下文字用较深的琥珀色以保证可读性。

应用图标用 Icon Composer 的分层格式（`AppIcon.icon`）：石墨底色上叠一层玻璃质感的仪表弧和一层黄色玻璃闪电，系统会为浅色、深色、着色模式分别渲染。

## 安装与连接

目前还没有上架 App Store，需要[从源码构建](#从源码构建)。

1. **彻底关闭手机上的 Anker App**（从多任务中划掉）。160W 同一时间只接受一个蓝牙连接。
2. 打开 Canker，进入 **设置 › Anker 账号**，登录绑定这台充电器的账号（或手动填写 40 位账号 ID）。
3. 回到 **总览 › 查找充电器**，选择你的充电器。名称通常以 `ASHDJW` 开头。
4. 如需开关端口或设置定时关闭，在 **设置 › 控制** 中打开「允许控制端口」。

之后 Canker 会记住这台充电器，每次打开或回到范围内时自动重连。

## 常见问题

**搜不到充电器？**
多半是被 Anker App 或另一台设备连着。彻底关闭 Anker App；必要时在系统蓝牙设置里断开，或把充电器断电重插。

**连上后很快断开，或者一直「正在建立安全连接」？**
较新的固件只向绑定它的 Anker 账号推送数据。请在设置里登录正确的账号。未设置账号 ID 时，充电器可能每分钟断开一次。

**显示「充电器没有接受这个 Anker 账号」？**
读数可能还能看到，但控制会被拒绝。请确认登录的是在 Anker App 里绑定这台充电器的那个账号。

**开关端口没反应？**
先在 **设置 › 控制** 打开「允许控制端口」。这个开关默认关闭，因为关闭端口会切断所连设备的供电。

**为什么屏幕语言和标准模式分配显示「未设置」？**
充电器不会回报这两项设置，Canker 只能显示本设备最后一次发送的值。

**为什么需要登录？会保存密码吗？**
登录只是为了拿到账号 ID，这个 ID 会在蓝牙握手时发给充电器。密码加密后只发往 Anker 服务器，不会保存。

## 隐私

- 充电器数据只经本地蓝牙传输，不经过任何云端。
- 登录时，密码按 Anker 官方的方式（ECDH + AES）加密后只发往 Anker 服务器，用于查询账号 ID；Canker 只保存这个 ID，不保存密码或访问令牌。
- 能耗记录与设置保存在本机；开启 iCloud 同步时，只会存进你自己 iCloud 的私有数据库，只有登录同一 Apple 账户的设备能看到。没有 Canker 服务器，不包含任何统计或分析 SDK。
- 设置页里的序列号和蓝牙地址默认模糊显示，轻点才会显示。

## 从源码构建

**要求**：Xcode 27（iOS 27 SDK），运行 iOS / iPadOS 27 的设备。

```bash
git clone https://github.com/cylllllll/canker.git
cd canker
open App/Canker.xcodeproj
```

签名设置放在 git 忽略的 `App/Local.xcconfig` 里，只需配置一次：

```
DEVELOPMENT_TEAM = 你的 Team ID
PRODUCT_BUNDLE_IDENTIFIER = com.yourname.canker   // 可选，默认 io.github.canker.Canker
```

然后运行到真机。

iCloud 同步使用 CloudKit 容器 `iCloud.<Bundle Identifier>`。首次在真机运行前，在 **Signing & Capabilities › iCloud** 中确认该容器已勾选（Xcode 会提示注册）。发布到 TestFlight / App Store 前，需要在 CloudKit Console 中把开发环境的 Schema 部署到生产环境（记录类型 `LiveStatus`、`EnergyLedger`）。

蓝牙只能在真机上测试。模拟器上可以用演示模式：

```bash
# 以演示充电器启动，并直接打开某个标签页：overview / charging / display / energy / settings
xcrun simctl launch booted io.github.canker.Canker -demo -tab energy

# 用中文界面启动
xcrun simctl launch booted io.github.canker.Canker -demo -AppleLanguages "(zh-Hans)"
```

协议与会话层是独立的 Swift Package，可以直接在 Mac 上测试：

```bash
cd Packages/ChargerKit
swift test
```

## 工作原理

```
┌───────────────────────────── App（SwiftUI） ─────────────────────────────┐
│  总览 · 能耗 · 设置（充电模式 · 充电器屏幕 · 屏保）                                         │
│                      │ @Observable                                      │
│               ChargerStore ── EnergyLedger（本地 JSON）                   │
│                      │ ChargerLink 协议                                  │
│        ┌─────────────┴─────────────┐                                     │
│  BLEChargerLink              SimulatedChargerLink（演示）                 │
│        │ CoreBluetooth                                                   │
└────────┼─────────────────────────────────────────────────────────────────┘
         │  A2687Protocol：帧 · TLV · AES-GCM · ECDH 握手 · 遥测解码
         ▼
   Anker Prime 160W（GATT 服务 8C850001-…）
```

1. **握手**：先用固件内置的静态密钥协商能力与 MTU，再通过 P-256 ECDH 派生会话密钥，随后发送时区与账号身份（`0x0027`）。
2. **开启数据流**：发送全量读取（`0x0200`）、绑定确认（`0x020A`）与实时触发（`0x020B`），充电器开始约每秒推送一次各端口读数（`0x0300`）。
3. **保活**：每 6 秒发送一次探测，隔次附带全量读取；20 秒内没有数据视为会话失效并自动重连。
4. **控制**：端口开关 `0x0207`、定时 `0x0209`、充电模式 `0x0206`、固定分配 `0x0205`、屏幕设置 `0x0202`–`0x020D`。每次写入后都会重新读取状态，而不是只相信 ACK。

更多协议细节见 `Packages/ChargerKit/Sources/A2687Protocol/` 中的注释（来自 Charker）。

## 项目结构

```
App/
  Canker.xcodeproj
  Canker/                      SwiftUI 应用（文件夹同步分组，新增文件无需改工程）
    App/CankerApp.swift        入口
    Views/                     总览、充电、屏幕、能耗、设置、登录
    Support/                   本地化标签、错误提示、命令执行
    Support/CloudSync.swift    iCloud 同步：CloudKit 实时读数与能耗、键值存储同步设置
    Localizable.xcstrings      英文 / 简体中文
    InfoPlist.xcstrings        权限说明本地化
    Model3D/ChargerModel.swift 官方模型的加载、材质、实时屏幕、线缆
    Model3D/Assets/            A2687.usdz、A2687.hdr、贴花（Anker 素材，非 MIT）
    AppIcon.icon               分层 Liquid Glass 应用图标
Packages/ChargerKit/
  Sources/A2687Protocol/       帧、TLV、加解密、握手状态机、遥测解码（来自 Charker）
  Sources/ChargerKit/
    BLEChargerLink.swift       CoreBluetooth 链路、握手驱动、轮询、重连、状态恢复
    SimulatedChargerLink.swift 演示充电器
    ChargerStore.swift         界面绑定的状态与偏好设置
    EnergyHistory.swift        能耗账本：会话、小时 / 日 / 月汇总、导出（来自 Charker）
    CoverTransferSession.swift 屏保推送状态机（来自 Charker）
    SavedCharger.swift         已保存的充电器
    AnkerAccountClient.swift   获取账号 ID 的登录客户端
  Tests/                       协议测试（XCTest）与 ChargerKit 测试（Swift Testing）
Scripts/glb2usdz/              把 Charker 的 Draco GLB 转成 USDZ 的工具
docs/screenshots/              README 截图
```

## 路线图

- [ ] 在真机上完成连接与各项控制的验证
- [ ] 小组件与控制中心控件（总功率、端口开关）
- [ ] 实时活动 / 灵动岛显示充电功率
- [ ] App Intents 与快捷指令
- [ ] 屏保推送的真机验证
- [ ] Anker Prime Charger 250W（A2345，经 Anker 云端）

## 贡献

欢迎提 Issue 和 PR。

- 反馈设备行为时，请附上固件版本（设置 › 设备）、复现步骤和连接日志。
- **不要**上传账号 ID、序列号、蓝牙地址或原始抓包。连接日志里不包含这些信息，可以放心分享。
- 提交代码前请运行 `swift test`，并确认应用能在 iOS 模拟器中构建。
- 新增界面文字请同时在 `Localizable.xcstrings` 中补上简体中文翻译。

## 致谢与许可

- 协议实现来自 [Charker](https://github.com/qzz0518/Charker)（MIT），感谢 [@zerah_eth](https://x.com/zerah_eth) 的逆向与验证工作。
- Charker 的工作又参考了 [SolixBLE](https://github.com/flip-dots/SolixBLE)、
  [Anker_Prime_160W_WebBLE](https://github.com/Hyper-Beast/Anker_Prime_160W_WebBLE) 与
  [anker-solix-api](https://github.com/thomluther/anker-solix-api)。

代码以 [MIT 许可证](LICENSE) 发布，第三方声明见 [`THIRD-PARTY-NOTICES.md`](THIRD-PARTY-NOTICES.md)。
Anker、Anker Prime 为 Anker Innovations 的商标，不在本许可范围内。
