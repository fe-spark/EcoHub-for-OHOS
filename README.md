# EcoHub for OHOS

[![Release](https://img.shields.io/github/v/release/fe-spark/EcoHub-for-OHOS)](https://github.com/fe-spark/EcoHub-for-OHOS/releases)
[![Download HAP](https://img.shields.io/badge/Download-.hap-orange?logo=huawei&logoColor=white)](https://github.com/fe-spark/EcoHub-for-OHOS/releases/latest)
[![OpenHarmony](https://img.shields.io/badge/OpenHarmony-API%2013+-blue)](https://www.openharmony.cn/)

[EcoHub](https://github.com/fe-spark/EcoHub) 的 OpenHarmony / HarmonyOS 原生客户端（当前版本 `1.5.3`）。

> [!NOTE]
> 本仓库是 EcoHub 的客户端，不提供、不存储任何影视资源。安装后需配置并接入 EcoHub 软件源（服务端 v3.4+），方可浏览与观影。

相关项目：[EcoHub 主仓库（服务端 + Web）](https://github.com/fe-spark/EcoHub) · [EcoHub for Android](https://github.com/fe-spark/EcoHub-for-Android)

<div align="center">

<img src="./preview.jpg" alt="EcoHub for OHOS 截图" width="360" />

</div>

---

## 下载安装

- [下载最新版本 HAP](https://github.com/fe-spark/EcoHub-for-OHOS/releases/latest)
- [查看历史版本与更新说明](https://github.com/fe-spark/EcoHub-for-OHOS/releases)

---

## 核心能力

- **源配置与登录解耦**：`ServerConfigPage` 仅负责配置与探测软件源地址（`GET /api/config/basic`）；站点开启前台登录访问时跳转独立 `LoginPage`（`POST /api/login`，Cookie 会话）。
- **云端收藏与观看历史**：
  - **已登录**：收藏走 `/api/account/favorites`，历史走 `/api/account/history` 分页接口（支持 `baseRevision` 与 HTTP `409` 冲突重试、下架占位展示与左滑删除）。
  - **未登录**：隐藏收藏入口与角标；观看历史使用本地按源隔离存储（`film_history@<scope>`）。
  - **切换源 / 账户**：显式重置内存缓存，不同源与账号相互隔离。
- **多线路静默测速**：进入多线路影片时后台串行测速（单源上限 `512 KB` / `1800ms`），跟踪 301/302 重定向与 query 鉴权透传，不自动切源、不中断进行中的测速；选集后自动单独重测当前线路并聚焦。
- **观影体验**：支持自研 AVPlayer 封装、弹幕、画中画（PiP）、DLNA 投屏、倍速与缩放、云端 M3U8 广告过滤（实验性）以及站点心跳与异常重连守卫。

---

## 配置软件源

客户端的影视列表、分类、搜索和播放地址均由 EcoHub 软件源提供。

### 获取地址

- **自建部署（推荐）**  
  按照 [EcoHub 部署与运维指南](https://github.com/fe-spark/EcoHub/blob/main/docs/deploy.md) 部署 EcoHub 服务端，直接使用站点根地址：

  ```text
  http://<服务器 IP 或域名>:3000
  ```

  若已配置 HTTPS 或反向代理，格式为 `https://<域名>`。

- **他人分享**  
  亦可填入他人已部署或公开的 EcoHub 站点地址。示例：`https://eco.fe-spark.cn`。

### 在 App 中配置

1. 打开应用。首次启动、未配置源或连接失效时，将进入「软件源配置页」。
2. 在「软件源地址」中输入站点根地址（未填写协议时默认补全为 `https://`，末尾 `/api` 会自动裁剪），或点击下方历史记录快速填入。
3. 点击「开始观影」（重连模式为「重新接入」），应用将请求 `GET /api/config/basic` 探测连通性与登录要求。
4. 若站点公开可直接进入首页；若开启前台需登录访问，将自动跳转独立「登录页」，使用账号与密码登录（`POST /api/login`，不再支持地址拼接 `?key=` 方式）。
5. 接入后可在「我的」页查看站点卡片与独立账号卡片，随时切换软件源或登录 / 退出账号。

---

## 页面与目录概览

路由声明见 [entry/src/main/resources/base/profile/main_pages.json](entry/src/main/resources/base/profile/main_pages.json)：

| 页面 | 说明 |
| --- | --- |
| `pages/SplashPage` | 启动页，校验本地源与会话有效性 |
| `pages/ServerConfigPage` | 独立软件源配置页（拆分 `ServerConfigFormCard`、`ServerQuickHistory`、`ServerHistoryDialog`） |
| `pages/LoginPage` | 独立账号登录页（展示目标站点名称与 Logo） |
| `pages/Index` | 主框架（推荐、榜单/片库、更新、我的） |
| `pages/SearchPage` | 搜索页 |
| `pages/DailyUpdatesPage` | 每日更新页 |
| `pages/FilterPage` | 分类筛选页 |
| `pages/PlayPage` | 播放页（多线路测速、选集、弹幕、投屏、PiP；拆分 `PlaySourcePreferBar`、`PlayRelatedSection`） |
| `pages/HistoryPage` | 观看历史页（云端分页 / 本地双模式，含初始 loading 态） |
| `pages/FavoritePage` | 我的收藏页（仅登录后可用，含初始 loading 态） |
| `pages/CustomPlayerPage` | 自定义播放链接页 |
| `pages/SettingsPage` | 设置页（画中画、连播、广告过滤、缓存） |
| `pages/TipPage` | 赞赏页 |
| `pages/AboutPage` | 关于页 |

核心服务与工具（`entry/src/main/ets/`）：
- `common/network/HttpClient.ets`、`api/FilmApi.ets`、`services/ServerCompat.ets`：统一接口映射与 `GET/POST/PUT/DELETE` Cookie 会话客户端。
- `common/utils/AuthCookieUtil.ets`、`services/ServerConfigManager.ets`：Cookie 解析与按源隔离会话持久化。
- `services/FavoriteManager.ets`、`services/HistoryManager.ets`：收藏与历史状态管理、缓存隔离与 `409` 并发重试。
- `services/PlaySourceProbeTypes.ets`、`services/PlaySourceProbe.ets`、`services/PlaySourcePreferRunner.ets`：多线路静默测速与切源单测。
- `services/SiteHeartbeat.ets`、`services/SourceGuard.ets`：站点状态心跳与异常拦截。

UI 与色彩规范见 [.ai/ui-rules.md](.ai/ui-rules.md)。

---

## 推荐

### 服务器

| 服务商 | 说明 | 链接 |
| --- | --- | --- |
| CloudCone | 1. 演示站点所用服务商<br>2. 高性价比 VPS，磁盘 I/O 不受限 | [前往选购](https://app.cloudcone.com/?ref=14393) |

### 网络服务

| 服务商 | 特点 / 价格 | 链接 |
| --- | --- | --- |
| 良心云 | 低至 2 元/月<br>新用户注册即获体验流量 | [前往注册](https://xn--9kqz23b19z.com/#/register?code=xAmvfdic) |
| 赔钱机场 | 低至 1.5 元/月<br>适合高流量与备用需求 | [前往注册](https://xn--mes358aby2apfg.com/register?code=FA4xlzHD&cover=sfw) |
| 轻语机场 | 适合长期稳定 | [前往注册](https://www.lajiaoyun.xyz/#/register?code=oLA3JOfG) |

---

## 本地开发

使用 [DevEco Studio](https://developer.huawei.com/consumer/cn/deveco-studio/) 打开本工程目录，或使用命令行构建 Debug HAP：

```bash
hvigorw assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

---

## 开源许可

本项目遵循 [PolyForm Noncommercial 1.0.0](./LICENSE) 协议。
