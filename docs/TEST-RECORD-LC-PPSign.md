# LiveContainer 3.8.16 + 内置 PPSign 测试记录

## 基线与环境

- LiveContainer 宿主基线：`b4ab6d089d1b4eaeda3646a0f752d9dea95ea647`（3.8.16），开发分支 `ppsign-lc-in-one`
- PPSign 固定源码提交：`3fa73d67904bd829e66d169443032f2ebb659ec4`（1.0.10，原基线 `89a57c159691925a1f8fd69427a5b4c17c53d280` 为 1.0.8），`Zsign` 子模块 `2f6dc7aec937bb993c1c07384c25d391dc344c80`
- 宿主工具链：Xcode 27.3（Build 27C47）、macOS arm64
- PPSign 构建工具链：Rust 1.101.0、`aarch64-apple-ios` target、`ldid` 2.1.5、`dylibify` 1.0（`PPSign-analysis/artifacts/dylibify`）
- 构建机缺少本地真机与免费个人证书签名环境，未执行真机安装与签名后 entitlements 检查；相关未验证项在下方逐条列出。

## 补丁与提交

| Task | 提交 | 内容 |
| --- | --- | --- |
| Task 1 | `66073fd` | PPSign 内嵌模式与受限 entitlements 移除（`0001`、`0002` patch）及检查脚本 |
| Task 2 | `4178931` | PPSign RustCore 自动启用 LiveContainer 三项内存权限（`0003` patch） |
| Task 3 | `880f27b` | LiveContainer 运行时 `isPPSign`/`ppsSignExist`、启动环境与验证脚本 |
| Task 4 | `1fa7128` | 打包脚本、LC Info.plist、workflow、`embed_ppsign.sh`、`LCAppInfo.plist` |
| Task 5 | `e423ea4` | SwiftUI 的 PPSign 入口、容器与存储/数据管理 |
| Task 6 | `ad9241a` | TweakLoader URL 透传、返回浮层按钮、本地化 |
| Task 7 | `7147771` | 分享扩展、快捷指令、证书导出与进程内回调桥接 |
| Task 8 | `685a8a5` | 移除内置 SideStore、SideStoreSupport、LiveWidget 与旧代码 |
| Task 9 | （本轮最终提交） | README、测试记录与最终验证 |

## 编译、测试与产物验证

### PPSign 补丁与构建

- 三个补丁在干净 `3fa73d6`（1.0.10）检出上 `git apply --check` 与 `git apply` 均通过。
- PPSign 1.0.10 基线升级验证：应用全部三个补丁后 `check_ppsign_patches.sh` 通过；`cargo test --lib --no-default-features --features fs-storage` 中 `same_team_resigned_livecontainer` 与 `capability_` 新增测试通过；`cargo check --manifest-path RustCore/Cargo.toml --target aarch64-apple-ios` 通过。完整 IPA 构建与嵌入验证待 CI 复核。
- 自定义 Anisette 补丁验证：`0004-anisette-custom-client-info.patch` 在 1.0.10 检出上应用通过；`check_ppsign_patches.sh` 通过；`cargo check --manifest-path RustCore/Cargo.toml --target aarch64-apple-ios` 通过；`custom_client_info_overrides_the_server` 测试通过。
- 三个补丁在干净 `89a57c1`（1.0.8）检出上 `git apply --check` 与 `git apply` 均通过；`check_ppsign_patches.sh` 通过。
- 应用全部三个补丁后执行 `make`（PPSign `89a57c1` / 1.0.8）：退出码 0，生成 `packages/PPSign.ipa`（22M，SHA-256 `72121d5fd3253d7cca11e395fbf24b0333a890951aaa3e4b94790373099a887c`）；`Info.plist` 确认 `CFBundleShortVersionString = 1.0.8`。
- 产物检查：`unzip -t` 无错误；`Info.plist` 合法；`otool -L Payload/PPSign.app/PPSign` 不含 `NetworkExtension`；二进制中存在 `EXTENDED_VIRTUAL_ADDRESSING`、`INCREASED_DEBUGGING_MEMORY_LIMIT` 能力标识，确认 `0003` 补丁已编入。
- `PPSign.entitlements` 仅保留 `get-task-allow=false`，已移除 `networkextension`、`associated-domains`、`associated-domains.mdm-managed`、`application-groups`。

### Rust 测试

- isideload：`cargo test --lib --no-default-features --features fs-storage` 在补丁后为 76 passed / 1 failed；新增两项纯逻辑测试通过。失败项为 `auth::apple_account::unreachable_tests::a_closed_port_or_unknown_host_is_unreachable`，未打补丁基线同样失败（`no-such-host.invalid` 在本机代理环境返回 503）。
- 根 crate：`cargo test --lib` 在干净基线（`cd6ae08`/`89a57c1`）与补丁后均因仓库未包含 `RustCore/testdata/p12/*`、`RustCore/testdata/identity/adhoc.mobileprovision` 夹具而在 `include_bytes!` 编译阶段失败，与本次改动无关。
- `cargo check --manifest-path RustCore/Cargo.toml --target aarch64-apple-ios`：成功（退出码 0）。

### LiveContainer 宿主构建与 IPA

- Task 3/5/6/7/8 各阶段 `xcodebuild build`：`BUILD SUCCEEDED`。
- Task 7、Task 8 与最终 Task 9 的 `xcodebuild archive`：`ARCHIVE SUCCEEDED`。
- 打包脚本 `PPSIGN_IPA=... archive_path=... bash .github/build_github.sh`：成功生成 `LiveContainer+PPSign.ipa`。
- `verify_ppsign_ipa.sh`：
  - `--source .`：`Source verification passed`（包含 Task 3/5/6/7/8 全部源码断言与残留白名单检查）
  - IPA 模式：`IPA verification passed`（结构、Info.plist、LCAppInfo 固定 UUID、dylib 与嵌套 Frameworks、恰好 3 个 appex、URL scheme/查询/BGTask/后台模式、禁止残留项、源 entitlements/xcconfig 边界、Task 7 二进制字符串断言）
- 最终 IPA 文件：`/Users/jasonchiang/ThirdPartySourceCode/LiveContainer + SideStore/LiveContainer+PPSign.ipa`（临时构建目录 `/private/var/folders/ww/v6yd3pvn2l3bpswt64k37t000000gn/T/opencode/final-package-108/LiveContainer+PPSign.ipa`），大小 25M，SHA-256 `7df964c86415067259d4d99b255765150b5ac6a4893ccc18e8a4e4b7d39adc86`。
- 最终 IPA 使用全部三个补丁后的 PPSign 1.0.8 `PPSign.ipa` 与当前 HEAD 的全新 `xcodebuild archive` 产物打包，`PPSIGN_IPA=... archive_path=... bash .github/build_github.sh` 退出码 0，`verify_ppsign_ipa.sh` IPA 模式全部通过。
- PPSign 1.0.8 升级验证：`.github/workflows/build.yml` 的 `PPSIGN_COMMIT` 已更新为 `89a57c159691925a1f8fd69427a5b4c17c53d280`，三个补丁在干净 1.0.8 检出上 `git apply --check`/`git apply` 均通过，重新构建后 PPSign IPA `CFBundleShortVersionString=1.0.8`、无 `NetworkExtension` 链接、内存能力标识存在，嵌入后的最终 IPA 通过 `verify_ppsign_ipa.sh`。
- 全仓残留检查：`rg -n -i "sidestore" --glob '!*.xcstrings' --glob '!*.pbxproj' --glob '!*.json' --glob '!README.md' --glob '!docs/**'` 命中 54 处，全部在白名单范围内（外部商店识别、双 App Group、外部证书导入、`LSApplicationQueriesSchemes`、历史补丁/验证脚本文本）。
- 未打补丁 PPSign 基线构建曾在 SwiftPM 依赖解析阶段超时（30 分钟），补齐缓存后的补丁后构建成功；与补丁代码无关。

## 真机与签名后检查（未执行）

以下项目需要真机、免费个人证书或 PPSign Apple ID 签名环境，本机无法执行，留待真机验收：

- 使用免费个人证书或 PPSign Apple ID 重签最终 IPA 后，`codesign -d --entitlements :-` 检查：确认包含双 App Group `group.com.SideStore.SideStore.<TEAMID>` 与 `group.com.rileytestut.AltStore.<TEAMID>`（需与 provisioning profile 一致），不含 `networkextension`、`associated-domains`、`associated-domains.mdm-managed`。
- JIT-less 诊断中 App Group 读取正常。
- LC 首页启动内置 PPSign、SwiftUI 正常渲染、返回按钮返回 LC、旧 ThemeMod/StikDebug 入口不存在。
- PPSign 设置：无 Server 安装类型、无 ServerView/Install Profile、“Use Server on Mobile Data” 隐藏、“PPSign Updates” 隐藏或短路；纯蜂窝无热点时 idevice 安装显示受限错误、不崩溃、不回退 Server。
- Classic 配对 + Wi-Fi 直连安装小 IPA成功；纯蜂窝无热点显示受限提示且不崩溃。
- 仅 RP 配对：免 VPN 直连显示需 Classic；外部 LocalDevVPN/`10.7.0.1` 回环下可完成 idevice 安装；`localdevvpn://` 可正常打开外部应用。
- 免费 Apple ID 导入并签名安装同版本 IPA；检查三项内存 entitlements 实际授予结果；刷新 LC profile 后再次检查双 App Group 与三项结果，以及 Apple 拒绝可选能力时签名/续期仍继续并留下逐项日志。
- 分享面板分享 IPA → 内置 PPSign 收到文件并进入导入页（冷启动、LC 已运行各一次）；快捷指令传入 `ppsign://library` / `feather://...` 启动内置 PPSign 并收到 URL。
- LC 设置从内置 PPSign 导入证书：PPSign 选择证书 → 返回 LC 设置显示已导入；重复两次验证无循环/崩溃；PPSign `.onOpenURL` 处理 `livecontainer://certificate?...` 无递归。
- 通知授权/本地通知、文件选择器、后台下载（三个 BGTask ID 注册不崩溃）、外部 `ppsign`/`feather` URL 冷热启动、旧 `Documents/SideStore` 目录未被自动删除。
- 安装后核查 IPA 无 SideStore/StikDebug/StikJIT/StikWidget/DDI/BundledDDI 残留、`.appex` 恰好 3 个。
