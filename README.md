# OpenMinis 未签名 IPA 云端编译

用 GitHub Actions 的 macOS runner（`macos-26`，Xcode 26.x）按上游 [BUILDING.md](https://github.com/OpenMinis/OpenMinis/blob/main/BUILDING.md) 编译 [OpenMinis](https://github.com/OpenMinis/OpenMinis) 的 iOS 版，产出**未签名**的 `.ipa`。不需要 Mac。

## 用法

1. 打开仓库的 **Actions → Build OpenMinis unsigned IPA → Run workflow**。
2. 参数：
   - `ref`：上游分支 / tag / commit，默认 `main`，也可以填 `1.15` 这类 tag。
   - `configuration`：`Release`（默认）或 `Debug`。
   - `xcode`：留空用 runner 默认 Xcode；需要固定版本时填 `26.6`、`26.5` 等。
   - `release`：勾上后会把 IPA 同时发布到本仓库的 Releases（手机上直接下载更方便）。
3. 跑完后在该次运行页面底部的 **Artifacts** 下载 IPA（外层是 GitHub 打的 zip，解压后就是 `.ipa`）。

首次运行要从源码编译 FFmpeg / LAME / iSH / Alpine rootfs / rclone，实测全程约 28 分钟（原生依赖约 7 分钟，App 本体约 20 分钟）。原生依赖会进 Actions 缓存，之后只要上游的 `deps/` 脚本、iSH 子模块和 Xcode 版本没变，就直接复用，只编 App 本体。

如果所有 workflow（包括最简单的）都在排队约 3 分钟后以 `startup_failure` 结束、一个 job 都没有创建，先在 claude.ai 重新关联 GitHub 账号再试。

## 安装

IPA 没有签名，需要用 Sideloadly、AltStore / SideStore、TrollStore 等工具自行签名安装。

- 免费 Apple ID 签名：App 带 3 个扩展（分享、小组件、文件提供程序），每个都占一个 App ID，而免费账号每 7 天只能注册 10 个 App ID，证书 7 天过期。
- 未签名构建不带 entitlements。HealthKit、HomeKit、iCloud/CloudKit、推送、WeatherKit、NFC 这些依赖苹果特殊授权的功能，用普通开发者证书重签后大概率不可用；App Group 由签名工具改写后通常还能用。

## 说明

- 上游许可证为 GPLv3。
- 构建期的 `ProviderCustomization.xcconfig` 使用上游模板的空值：API Key 登录正常，依赖该值的 Claude OAuth 登录不可用。
