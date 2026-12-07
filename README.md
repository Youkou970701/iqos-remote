# IQOS Remote · iPhone 上控制 IQOS ILUMA

**中文** · [English](README.en.md) · [日本語](README.ja.md)

网页版的 IQOS 控制工具用的是网页蓝牙（Web Bluetooth），**iPhone 上的所有浏览器都不支持**，所以只能安卓用。
这个项目是一个原生 iOS App，用 iPhone 蓝牙直接连 IQOS ILUMA：

- **电量**：充电盒电量、烟杆电量、充电盒电压
- **累计根数**（设备记录的加热次数，没抽完的也算）
- **震动寻机**：找不到 IQOS 时让它震 10 秒
- **设备锁**：一键上锁 / 解锁
- **LED 亮度**：高亮 / 柔光
- **FlexBattery**：性能 / ECO，以及 Pause Mode（暂停模式）
- **FlexPuff**、**AutoStart**（插入自动加热）、**SmartGesture**（抬手唤醒）
- **震动提醒**：加热开始、可以开始使用、即将结束、手动结束、开始充电，五项分别开关
- 记住设备，靠近自动连接、断线自动重连
- 调试页：实时显示收发的原始数据，可手动发十六进制命令、导出日志

所有设置写入后都会读回设备确认。不联网、不需要账号。

> ⚠️ **非官方项目**，与 Philip Morris International（IQOS 品牌方）无任何关系，IQOS / ILUMA 是其商标。
> 协议来自社区逆向，写入设置有让设备出现异常的可能，**风险自负**。仅供已成年的 IQOS 用户管理自己的设备。

## 支持的设备

| 机型 | 状态 |
|---|---|
| ILUMA i PRIME | ✅ 实测（全部功能） |
| ILUMA i / ILUMA i ONE | 应该可用，未实测 |
| ILUMA / ILUMA PRIME / ILUMA ONE | 基础功能应该可用，未实测 |
| ILUMA 之前的老款（IQOS 3 DUO 等） | ❌ 不支持 |

App 会按机型自动隐藏不支持的开关（比如 ONE 一体机没有烟杆电量、ONE 和老款 ILUMA 没有 FlexBattery）。
用其他机型测过的话欢迎提 Issue 告诉我结果。

系统要求：**iOS 17 及以上**。

## 怎么装到自己的 iPhone

没有上架 App Store（烟草类 App 基本过不了审），需要自己签名安装。两种方法任选：

### 方法一：Sideloadly 装 IPA（Windows / Mac 都行，不用 Xcode）

1. 去 [Releases](../../releases) 下载最新的 `IQOSRemote-unsigned.ipa`。
2. 电脑上装 [Sideloadly](https://sideloadly.io)（Windows 还要先装 iTunes 和 iCloud 的**官网版**，不要用微软商店版）。
3. iPhone 用数据线连电脑，打开 Sideloadly，把 ipa 拖进去，填你的 **Apple ID**，点 Start。
   建议用一个小号 Apple ID，Sideloadly 只用它向苹果申请签名证书。
4. 第一次装完，手机「设置 → 隐私与安全性」打开**开发者模式**（会重启）。
5. 手机「设置 → 通用 → VPN 与设备管理」里，点你的 Apple ID → **信任**。

### 方法二：用 Xcode 自己编译（需要 Mac）

1. Mac 上从 App Store 装 **Xcode**（16 或更新），第一次打开时同意许可，并在 Settings → Components 装 iOS 平台。
2. Xcode → Settings → Accounts，用你的 Apple ID 登录。
3. 下载本仓库，复制签名配置并填上你自己的：
   ```bash
   cp Config/Local.example.xcconfig Config/Local.xcconfig
   ```
   `DEVELOPMENT_TEAM` 填你的个人团队编号；`BUNDLE_ID_PREFIX` 随便填一个独有的前缀（比如 `com.你的名字`）。
   不知道团队编号的话：用 Xcode 打开 `IQOSRemote.xcodeproj`，在 Signing & Capabilities 里选你的 Personal Team 即可。
4. iPhone 用数据线连 Mac，在手机「设置 → 隐私与安全性」打开**开发者模式**（会重启）。
5. Xcode 顶部选你的 iPhone，点运行 ▶︎。第一次打开 App 前，在手机「设置 → 通用 → VPN 与设备管理」里信任你的开发者证书。

### 关于 7 天过期

**免费 Apple ID 签名的 App 每 7 天会过期**，过期后点开会闪退。重新装一次就好（方法一再拖一次 ipa，方法二再点一次运行），设置不会丢。
付费开发者账号（688 元/年）装一次管一年。

## 第一次连接

1. 打开 App，允许使用蓝牙。
2. **打开 IQOS 充电盒的盖子**（或按一下按钮）把它唤醒。IQOS 休眠时不广播蓝牙，搜不到。
3. 点「搜索 IQOS」，列表里点你的设备。
4. 如果 iPhone 弹出蓝牙配对请求，点「配对」。

之后 App 会记住这台设备，下次打开 App、唤醒 IQOS 就会自动连上。

## 常见问题

**搜不到设备**：IQOS 没唤醒，打开盖子再搜；或者它正连着别的手机，先在那台手机上断开。

**配对过的 IQOS 只认这台手机**：实测配对后，别的设备（比如 Mac）能扫到但连不上。要换手机的话，先在旧手机「设置 → 蓝牙」里忽略这台 IQOS。

**累计根数比我实际抽的多**：设备记的是加热次数，中途关掉的、插进去就自动加热的（AutoStart）、帮别人加热的都算。抽一根中间暂停不会多算。

**某个开关拨了又弹回去**：说明设备没接受这个设置，回读到的还是旧值。去「调试」页导出日志，提 Issue 时附上。

## 原理

IQOS ILUMA 用低功耗蓝牙（BLE）通信：

- 核心服务 `DAEBB240-B041-11E4-9E45-0002A5D5C51B`
- 控制通道 `E16C6E20-B041-11E4-A4C3-0002A5D5C51B`：写入命令帧，设备用通知（notify）回复
- 电池 `F8A54120-B041-11E4-9BE7-0002A5D5C51B`：`[2]` 充电盒电量 %，`[4..5]` 充电盒电压 mV（小端），`[6]` 烟杆电量 %

命令和回复格式见 [`IQOSRemote/IQOSProtocol.swift`](IQOSRemote/IQOSProtocol.swift)。
统计数据里的计数器，目前只确认了 `0x8E` 是累计根数（抽一根 +1）；`0x20`、`0x17`、`0x18` 含义未知，App 首页「原始计数器（实验）」里会显示出来。

代码结构：

| 文件 | 作用 |
|---|---|
| `IQOSProtocol.swift` | UUID、命令字节、回复解析 |
| `IQOSManager.swift` | CoreBluetooth 连接、自动重连、串行请求队列（按回复头匹配应答） |
| `Views.swift` | 界面：设备 / 控制 / 调试 三个页 |

## 致谢

协议细节来自这些开源逆向项目：

- [okhsunrog/iqos](https://github.com/okhsunrog/iqos)（Rust）
- [hauntedfail/iqos_cli](https://github.com/hauntedfail/iqos_cli)（Rust）

电池字段的解析和 `0x8E` 计数器的含义是本项目实测得出的。

## 许可证

[GPL-3.0](LICENSE)：本项目使用了上面 GPL-3.0 项目的协议数据，所以同样以 GPL-3.0 开源。
