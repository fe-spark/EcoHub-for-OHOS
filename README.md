<div align="center">

<img src="./AppScope/resources/base/media/app_icon.png" alt="EcoHub for OHOS" width="96" />

# EcoHub for OHOS

[![Release](https://img.shields.io/github/v/release/fe-spark/EcoHub-for-OHOS)](https://github.com/fe-spark/EcoHub-for-OHOS/releases)
[![Download HAP](https://img.shields.io/badge/Download-.hap-orange?logo=huawei&logoColor=white)](https://github.com/fe-spark/EcoHub-for-OHOS/releases/latest)
[![OpenHarmony](https://img.shields.io/badge/OpenHarmony-API%2013+-blue)](https://www.openharmony.cn/)
[![License](https://img.shields.io/badge/License-PolyForm%20Noncommercial%201.0.0-blue)](./LICENSE)

**EcoHub 的 OpenHarmony / HarmonyOS 原生客户端（当前版本 `1.6.0`）**

[下载安装](#下载安装) · [功能特性](#功能特性) · [快速上手](#快速上手) · [本地开发](#本地开发) · [EcoHub 主仓库](https://github.com/fe-spark/EcoHub) · [EcoHub for Android](https://github.com/fe-spark/EcoHub-for-Android)

</div>

> [!NOTE]
> 本项目仅作为客户端，不内置、不存储任何影视资源。使用前需接入 **EcoHub v3.4+** 服务端作为软件源。

## 界面预览

<div style="display: flex; flex-wrap: wrap; justify-content: center; gap: 12px;">
  <img src="./docs/screenshots/recommend.jpg" alt="推荐首页" width="130" style="border-radius: 8px;" />
  <img src="./docs/screenshots/charts.jpg" alt="热门榜单" width="130" style="border-radius: 8px;" />
  <img src="./docs/screenshots/library.jpg" alt="片库筛选" width="130" style="border-radius: 8px;" />
  <img src="./docs/screenshots/play.jpg" alt="播放与多线路测速" width="130" style="border-radius: 8px;" />
  <img src="./docs/screenshots/live.jpg" alt="电视直播" width="130" style="border-radius: 8px;" />
  <img src="./docs/screenshots/profile.jpg" alt="个人中心" width="130" style="border-radius: 8px;" />
</div>
<p align="center"><sub>推荐首页 · 热门榜单 · 片库筛选 · 播放与多线路测速 · 电视直播 · 个人中心</sub></p>

## 下载安装

- 前往 [Releases](https://github.com/fe-spark/EcoHub-for-OHOS/releases/latest) 下载最新 `.hap` 安装包。
- 历史版本与更新说明见 [发布记录](https://github.com/fe-spark/EcoHub-for-OHOS/releases) 与 [RELEASE.md](./RELEASE.md)。

## 推荐

| 类型 | 服务商 | 说明 | 链接 |
| --- | --- | --- | --- |
| 网络 | **轻语机场** | 主力推荐，稳定网络服务 | [注册](https://www.lajiaoyun.xyz/#/register?code=oLA3JOfG) |
| 网络 | 赔钱机场 | 备选，低至 1.5 元/月 | [注册](https://xn--mes358aby2apfg.com/register?code=FA4xlzHD&cover=sfw) |
| 网络 | 良心云 | 备选，低至 2 元/月 | [注册](https://xn--9kqz23b19z.com/#/register?code=xAmvfdic) |

## 功能特性

- **浏览与检索**：支持推荐、榜单、片库、每日更新四个板块，提供关键词搜索与多维分类筛选。
- **电视直播**：推荐页右下角悬浮 Live 入口（可在设置中关闭）及个人中心入口，直达直播频道播放页，禁用直播模式倍速并防止切页后台出声。
- **多线路测速**：进入多线路影片时后台静默测速并展示结果，切换选集后自动重测当前线路并聚焦。
- **播放体验**：基于 AVPlayer 封装，支持弹幕、倍速、画面缩放、画中画（PiP）、DLNA 投屏、自动连播、自定义播放链接，以及实验性云端 M3U8 广告过滤。
- **源配置与登录分离**：独立软件源配置页与账号登录页，支持快捷切换历史软件源。
- **账号与云同步**：登录后同步云端收藏与观看历史（支持左滑删除与下架占位提示）；未登录时隐藏收藏入口，本地按源隔离保存观看历史。
- **稳定性守卫**：内置站点状态心跳与异常重连引导。

## 快速上手

### 1. 获取软件源地址

- **自建部署（推荐）**：参考 [EcoHub 部署与运维指南](https://github.com/fe-spark/EcoHub/blob/main/docs/deploy.md)，使用站点根地址，如 `http://<服务器 IP 或域名>:3000` 或 `https://<域名>`。
- **他人分享**：填入已部署或公开的 EcoHub 站点地址，例如 `https://eco.fe-spark.cn`。

### 2. 接入软件源

1. 首次打开应用进入「软件源配置页」，输入站点根地址（未填协议时默认补全 `https://`，末尾 `/api` 会自动裁剪），也可从下方历史记录快捷填入。
2. 点击「开始观影」，应用将自动探测站点连通性与访问策略。
3. 公开站点直接进入首页；若站点开启登录访问，将自动跳转「登录页」，使用账号密码登录（不再支持 URL 拼接 `?key=`）。
4. 接入后可在「我的」页面随时切换软件源、登录或退出账号。

## 本地开发

使用 [DevEco Studio](https://developer.huawei.com/consumer/cn/deveco-studio/) 打开本工程目录，或使用命令行构建 Debug HAP：

```bash
hvigorw assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

## 开源许可

本项目遵循 [PolyForm Noncommercial 1.0.0](./LICENSE) 协议，仅允许非商业用途。
