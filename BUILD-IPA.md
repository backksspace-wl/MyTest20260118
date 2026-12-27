# 用 GitHub Actions 编译未签名 IPA

这个仓库包含 [OpenMinis](https://github.com/OpenMinis/OpenMinis) 的完整源码和上游提交历史，加上两个 workflow：

| Workflow | 作用 |
|---|---|
| `Build OpenMinis unsigned IPA` | 在 `xcode-27` runner（Xcode 27.x，1.16 起需要 iOS 27.1 SDK）上按 [BUILDING.md](BUILDING.md) 编译本仓库的代码，产出**未签名** `.ipa` |
| `Sync upstream OpenMinis` | 把上游的新版本（分支或 tag）合并进来，保留本地修改，成功后自动开始构建 |

根目录的 `README.md` 保持上游原样，方便以后合并上游时不冲突；本仓库自己的说明都在这个文件里。

## 编译

两种方式会触发构建：

- **推送到 `main`**：只要改动不全是文档（`*.md`、`docs/`、`assets/`）或 Android 代码（`src/android/`），就自动编译。
- **手动**：Actions → **Build OpenMinis unsigned IPA** → Run workflow。在 "Use workflow from" 里选分支；`configuration` 选 Release / Debug；`xcode` 留空用 runner 默认版本；勾上 `release` 会同时发布到本仓库 Releases，手机上下载更方便。

跑完后在运行页面底部的 **Artifacts** 下载（外层是 GitHub 打的 zip，解压后就是 `.ipa`），保留 30 天。

耗时：首次约 28 分钟（原生依赖约 7 分钟，App 约 20 分钟）。FFmpeg / LAME / iSH / Alpine rootfs / rclone 的产物会缓存，只要 `deps/` 下的脚本与源码、iSH 子模块和 Xcode 版本没变，后续只编 App。

## 修改代码

直接改仓库里的文件并推送到 `main` 即可，常见位置：

- iOS App：`src/ios/`（Swift / SwiftUI，含分享、小组件、文件提供程序扩展）
- 共享资源：`src/shared/`
- 原生依赖构建脚本：`deps/*.sh`；rclone / Tailscale 的 Go 代码：`deps/rclone-mobile/`
- 构建期配置：`src/ios/Configs/ProviderCustomization.xcconfig`——仓库里没有这个文件时，构建用 `.example` 模板的空值；需要的话可以自己提交一份

`deps/ish`（iSH 内核）和 `deps/proot` 是**子模块**，指向上游的 `OpenMinis/ish-arm64` 和 `OpenMinis/proot`。要改它们，得先把对应仓库 fork 到自己账号，再把 `.gitmodules` 里的地址和子模块指针改成你的 fork。

## 同步上游新版本

Actions → **Sync upstream OpenMinis** → Run workflow：

- `upstream_ref`：上游分支或 tag，默认 `main`。上游发布新版本后填对应 tag（例如 `1.16`）或保持 `main`。
- `build`：合并成功后是否自动开始构建（默认开）。

结果：

- 已经是最新：什么都不做。
- 合并成功：推送到当前分支，并启动构建。
- 有冲突（上游改了你也改过的同一处）：**不推送任何东西**，运行摘要里列出冲突文件，需要手动解决合并后再推送。
- 上游如果新增了 `.github/workflows/` 下的文件，`GITHUB_TOKEN` 没有权限推送这类改动，同步会在推送时失败，也需要手动推送。

## 本仓库相对上游的修改

当前基线：上游 iOS **1.16**（`91901db`）。同步上游时如果这些文件冲突，保留这里的改动（代码里都带 `[T-prompt-cache-…]` / `[T-sideload-…]` 标记）。

| 改动 | 文件 | 说明 |
|---|---|---|
| 冻结 system prompt 里的记忆日志 | `src/ios/Agent/Chat/AIChatViewModel+SystemPrompt.swift`、`AIChatViewModel+AgentLoop.swift`、`AIChatViewModel.swift` | 最近 3 天的记忆日志按会话采集一次并复用，只在缓存必然已冷时刷新（空闲超过 15 分钟，开增强缓存时 60 分钟），或会话切换、满 3 小时。否则每写一条记忆，下一回合整段对话的缓存就失效（上游 #357）。代价：别的会话新写的记忆要等下次刷新才出现在 system prompt 里（`memory_get` 随时可查） |
| 1 小时缓存的 TTL 顺序 | `src/ios/Providers/Anthropic/OAuthHTTPClient.swift` | 开启增强缓存时 tools 段也带 `ttl: "1h"`，符合「长 TTL 在前」 |
| 保活请求与真实请求一致 | `src/ios/Providers/Anthropic/AnthropicAgentProvider.swift`、`src/ios/Agent/Background/CacheKeepAliveManager.swift`、`AIChatViewModel+ProviderFactory.swift` | 保活（warm-up）请求带上同样的 thinking / effort 和 `tool_choice`，否则在 Claude 4.6+ / 5.x 上刷新不到真实请求的缓存 |
| 侧载（SideStore / AltStore 等重签）不闪退 | 新增 `src/ios/Shared/AppGroupResolver.swift`（主 App、分享扩展、FileProvider 扩展三个 target），以及 `MinisApp.swift`、`AIChatViewModel+RequestBudget.swift`、`Shared/SharedContainerStore.swift`、`FileProvider/*`、`Views/Settings/SharedFolderVisibility.swift`、`Debug/DebugJSONRPC.swift` | 重签工具会把 App Group 改名为 `group.com.openminis.app.<TEAMID>`，上游写死旧 ID 并强制解包，启动即崩溃。这里在运行时从 `ALTAppGroups` / 内嵌描述文件解析实际可用的 App Group，找不到时退回 App 私有目录 |
| 没有 iCloud 权限时不碰 CloudKit | `Agent/Sync/CloudSyncEngine.swift`、`Agent/Sync/V2/SyncV2Bootstrap.swift`、`Agent/Sync/V2/MigrationEngine.swift` | 重签后没有 iCloud 权限，创建 `CKContainer` 会抛异常。同步引擎不启动，同步页的云端操作改为报错而不是崩溃 |

上游 1.16 已自行修好、这里不再保留的改动：时间移出 system prompt（改为随用户消息附带），以及用量统计里缓存命中被清零。

## 安装

IPA 未签名，需用 Sideloadly、AltStore / SideStore、TrollStore 等工具自行签名安装。

- 免费 Apple ID：App 带 3 个扩展，加上主程序共占 4 个 App ID；免费账号每 7 天最多注册 10 个，证书 7 天过期。
- 未签名构建不带 entitlements。HealthKit、HomeKit、iCloud/CloudKit、推送、WeatherKit、NFC 等依赖苹果特殊授权的功能，用普通证书重签后基本不可用。
- `ProviderCustomization.xcconfig` 为空值时：API Key 登录正常，Claude OAuth 登录不可用。

## 排障

- 所有 workflow（包括最简单的）都在排队约 3 分钟后以 `startup_failure` 结束、一个 job 都没有：在 claude.ai 重新关联 GitHub 账号后再试。
- 构建失败时，运行会额外上传 `xcodebuild-log` artifact（完整编译日志）。

## 许可

上游为 GPLv3（链接了 iSH 和 PRoot），修改和再分发同样受 GPLv3 约束，见 [LICENSE](LICENSE)。
