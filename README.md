# 温室物联网系统 · 鸿蒙 App（与网页网关联动）

> 这是温室系统的**手机端**，和 [网页网关](https://github.com/jinmeng-c/greenhouse-iot-gateway) 是**同一个后端的两端**：共用设备台账、共用 30 个接口、共用人脸库和 HLS 鉴权。网页端能做的，手机端能看能控；手机端录入的人脸，网页端立刻能用来开门。

![HarmonyOS](https://img.shields.io/badge/HarmonyOS-6.1.0(23)-3B7BFF?logo=harmonyos&logoColor=white)
![ArkTS](https://img.shields.io/badge/ArkTS-5%2C828%20行-3178C6?logo=typescript&logoColor=white)
![DevEco](https://img.shields.io/badge/DevEco%20Studio-6.1-1a1a1a)

## 1. 项目概览

| 项 | 值 |
|---|---|
| 平台 | HarmonyOS 6.1.0 (API 23) |
| 代码量 | **29 个 ArkTS 文件 / 5,828 行** |
| 页面 | 7 个（首页 / 云平台登录 / 云平台监控 / 媒体监控 / 植物监控 / 人脸验证 / 人脸录入） |
| 网络 | 自封装 `HttpRequest`（统一超时、错误码、Cookie、`X-App-Token`） |
| 状态 | 构建通过，可 Run 到模拟器与真机 |

## 2. 和网页网关怎么联动

| 能力 | 网页网关 | 鸿蒙 App | 联动在哪 |
|---|---|---|---|
| 传感器 | 卡片 + 曲线 | 首页卡片、下拉刷新 | 同一个 `/api/status`，同一份 `config.yaml` 台账 |
| 控制 | 执行器开关、全部一键 | 规则开关、继电器 | 同一个 `/api/control`，功能码 05/0F |
| 登录 / 门禁 | 网页密码 + 人脸解锁 | `FaceVerify` 调网关验证 | 同一 `auth.yaml` 阈值、同一 30 s 验签窗口 |
| 人脸录入 | 网页端录入 | `FaceEnroll` 拍照上传 | 照片写入网关同一个 `face_db/` 目录，手机端录入后网页端可直接用于验证 |
| 视频 | 网页 `<video>` 播 HLS | `AVPlayer` 播 HLS | 同一套 m3u8 动态注入 token |
| 植物 | 识别 + 补光策略 | `PlantMonitor` 页 | 同一个 `/api/plant` 与 YOLO 服务 |
| 云端 | MQTT 上报 ThingsBoard | `TbApi` 登录看遥测 | 同一套 13 台设备映射 |

实测联动：手机录入人脸 → 网页端点「人脸解锁」→ 门锁继电器脉冲开合；手机切执行器 → 网页 1 s 内同步；网页改台账 → 手机下拉即见新设备。

## 3. App 内部的三条数据通道

```text
┌──────────────────── App（ArkTS / ArkUI）────────────────────┐
│  Index 首页                                                  │
│   ├─ 本地网关通道 ── HttpRequest ──► Flask 网关 :8000        │
│   │    传感器卡片 / 规则开关 / 执行器控制 / 人脸验证          │
│   ├─ 云平台通道  ── TbApi ───────► ThingsBoard (JWT)         │
│   │    登录 → 设备列表 → 遥测卡片 / 历史曲线                  │
│   └─ 媒体通道    ── MediaApi + AVPlayer ──► HLS 切片服务      │
│        直播 / 录像 / 植物生长期识别 / 人脸录入                │
└─────────────────────────────────────────────────────────────┘
```

### 3.1 本地网关通道

- `IotGatewayAPI.ets` 把网关 30 个接口封装成强类型方法，页面不直接拼 URL。
- `HttpRequest.ets` 统一处理：超时、`X-App-Token`、Cookie 回填、错误对象（`{code, msg}`）——页面层只判断 `ok`。

### 3.2 云平台通道（ThingsBoard）

- `TbApi.ets`：JWT 登录、`X-Authorization: Bearer` 注入、RPC 下发。
- `TbPrefs.ets`：`@ohos.data.preferences` 持久化站点地址 / 账号 / token；`DEMO_FORCE_TB_LOGIN` 演示开关控制冷启动是否强制重登。
- `TbDeviceMap.ets`：13 台云端设备与本地遥测键的映射表。

### 3.3 媒体通道

- `MediaMonitor.ets`：`AVPlayer` 拉 HLS，处理首帧、缓冲、黑屏兜底。
- 关键问题：**AVPlayer 拉取分片时只携带地址本身，无法附带 Cookie 与 `X-App-Token`**；处理方式为由服务端在 m3u8 内动态注入 token，与网页端保持同一套鉴权方案。
- `PlantMonitor.ets`：植物生长期识别结果 + 补光策略展示。
- `FaceEnroll.ets` / `FaceVerify.ets`：人脸录入与验证，摄像头资源与车牌/媒体互斥（人脸优先）。

## 4. 目录结构

```text
.
├─ AppScope/                 # 应用级配置与图标
├─ entry/src/main/
│  ├─ ets/
│  │  ├─ api/                # IotGatewayAPI / TbApi / MediaApi
│  │  ├─ common/             # HttpRequest、TbPrefs、DemoReset、主题、工具
│  │  ├─ model/              # Beans / TbBeans / TbDeviceMap / TbDevState
│  │  ├─ pages/              # 7 个页面
│  │  └─ entryability/       # 应用入口与备份恢复
│  └─ resources/             # 字符串、颜色、媒体资源
├─ hvigor/  hvigorfile.ts    # 构建脚本
├─ build-profile.json5       # 目标 API 23，HarmonyOS 运行时
└─ docs/                     # 交接文档、音视频方案、黑屏延迟排查记录
```

## 5. 快速开始

1. 安装 **DevEco Studio 6.1**（HarmonyOS SDK API 23）。
2. `File → Open` 打开本目录（工程根即 `build-profile.json5` 所在目录）。
3. 打开 `entry/src/main/ets/common/TbPrefs.ets`，把 `TB_LAB_URL` 改成你的网关所在电脑局域网 IP（示例已置为 `192.168.1.100`）。
4. 首次打开会提示 `Sync Now`，同步 `oh-package.json5` 依赖后 Run 到模拟器或真机。
5. 网页网关先跑起来（[网关仓库](https://github.com/jinmeng-c/greenhouse-iot-gateway)），手机端才能联动。

> **完整部署（签名、真机安装、联调验证、常见问题）见 [docs/部署指南.md](docs/部署指南.md)**。仓库不带签名配置，需你在本地用华为账号自动生成。

> 工程只保留源码与资源；`oh_modules/`、`build/`、`.hvigor/`、`.cache/`、`local.properties` 均不入库（见 `.gitignore`）。

## 6. 文档

- [`docs/部署指南.md`](docs/部署指南.md) — **从这里开始**：前置条件、SDK、签名、联调验证、常见问题
- [`docs/交接文档.md`](docs/交接文档.md) — 页面与接口对照
- [`docs/音视频监控实现方案.md`](docs/音视频监控实现方案.md) — HLS 方案与 token 注入
- [`docs/交接文档_20261201_黑屏延迟排查.md`](docs/交接文档_20261201_黑屏延迟排查.md) — 首帧黑屏 / 延迟的定位过程
- [`docs/温室物联网演示系统交接文档.md`](docs/温室物联网演示系统交接文档.md) — 端到端演示脚本（网页 + App 联动）

## 7. 脱敏说明

- `local.properties`（本机 SDK 路径）未入库。
- 实验环境的私有 IP（实验室网段）与演示手机号/邮箱已替换为示例值。
- 不含任何生产 token；ThingsBoard 登录 token 由用户登录时实时获取，仅存本地 preferences。
