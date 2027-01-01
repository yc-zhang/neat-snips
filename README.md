# 只截图 · Neat Snips

**只截图，不用登微信。**

我经常在不同地方换着 Mac 工作。微信没法在我用的几台 Mac 上同时保持登录。换台电脑写文档，按下熟悉的 ⌃⌘A，却得先掏出手机扫码。

我就想，要是不用登录微信，也能按原来的习惯截图就好了。于是我从头写了 Neat Snips。因为是给自己用的，所以只做了 Mac 版。欢迎你也来用。

[**下载 Mac 版 DMG**](https://github.com/yc-zhang/neat-snips/releases/download/v0.3.1/Neat-Snips-0.3.1.dmg) · [官网与交互演示](https://yc-zhang.github.io/neat-snips/) · [版本说明](https://github.com/yc-zhang/neat-snips/releases/tag/v0.3.1)

[![Neat Snips 截图标注演示](docs/assets/share.png)](https://yc-zhang.github.io/neat-snips/)

支持 macOS 14 及以上的 Apple Silicon 和 Intel Mac。常驻菜单栏，支持多屏框选、标注和三档马赛克，运行时不联网，不保留历史截图。使用 Rust、原生 AppKit、ScreenCaptureKit 与 Core Graphics 实现。

> 0.3.1 的应用和 DMG 均使用 Developer ID Application 证书签名，已通过 Apple 公证。公证票据已附在 DMG 上。

## 安装与首次使用

1. 更新前从菜单栏退出旧版。打开下载的 DMG，按照箭头把左边的应用拖到右边的 Applications 文件夹。推出磁盘映像，从「应用程序」启动 Neat Snips。它常驻菜单栏，用取景框图标表示。
2. 首次启动若尚未授权，点 **Open System Settings / 前往系统设置**，在「隐私与安全性 → 屏幕与系统音频录制」中允许 Neat Snips（部分系统称「屏幕录制」）。按系统提示重新打开应用。选择稍后也可以从应用设置再次打开授权页面。每台 Mac 需分别授权。
3. 默认跟随系统首选语言。中文系统显示简体中文，其他语言显示英语。可在 **Settings → Language / 设置 → 界面语言** 手动选择 English、简体中文或跟随系统，立即生效。
4. 按 **⌃⌘A** 或点菜单里的「开始截图」。快捷键冲突时可选择「更改快捷键」录制新组合，也可以修改微信等应用里的绑定后点「重试」。选「稍后」仍可从菜单截图。

### 更新后已授权却仍提示缺少权限

0.3.1 首次使用 Developer ID 分发签名。从旧版升级后，macOS 可能要求重新允许屏幕录制。先退出旧版，确认已从「应用程序」打开新版。在「系统设置 → 隐私与安全性 → 屏幕与系统音频录制」中，若开关已打开却仍无法截图，移除列表中的 Neat Snips，再用「+」添加 `/Applications/Neat Snips.app`，允许后退出并重新打开。只需处理 Neat Snips 这一项。

## 框选与编辑

在任意屏幕拖动框选，可跨屏。拖动选区空白处可整体移动，拖边角可裁剪。画完标注后会自动选中，点指针可切回选择模式。完成前可以随时重新选择、修改标注。导出后，PNG 和剪贴板里的图片都已合并成一层。

| 操作 | 效果 |
| --- | --- |
| 选择状态下双击选区空白处、回车或点完成 | 按设置输出，默认只复制。回到原应用后按 ⌘V |
| ⌘C / ⌘S | 本次仅复制 / 另存为 PNG |
| 拖动标注 / 方向键 | 移动选中的对象。按住 Shift 用方向键每次移动 10 点 |
| 点九宫格图标，选「细 / 中 / 粗」后拖动 | 框选打码。默认中档，之后沿用上次选择。选中已有马赛克可以单独换档 |
| 拖动矩形或马赛克的控制点 | 调整宽高 |
| 拖动箭头两端 / 点反向按钮 | 调整起点和终点 / 交换方向。拖动时按 Shift 可吸附到 45° 的倍数 |
| 双击文字 / 点铅笔 | 重新编辑文字 |
| − / + / 色点 | 调整线宽（1–16 点）或字号（10–96 点），更换标注颜色 |
| Delete / ⌘Z | 删除选中对象 / 撤销一步修改，最多保留本次会话的 64 步 |
| 输入文字时回车 | 先让输入法选词，再确认文字。再按回车完成截图 |
| Esc | 先放弃正在输入的文字，再取消截图 |

马赛克会把区域内的像素合并成色块。密码、证件号等敏感内容建议直接裁出截图范围。

「设置…」可改快捷键和完成后的去向。文件模式首次使用时选择目录。同一秒内的重名文件加序号，另存时遇到已有文件需换名。选区最多 1.2 亿像素，跨屏使用所选显示器的最高倍率，屏幕间空隙透明。

## 构建和验证

需要 macOS、Xcode 命令行工具和稳定版 Rust，含 rustfmt、Clippy。生成带安装引导的 DMG 还需要 Python 3.11 或更高版本，首次打包时脚本会在 `target/dmg-env` 中安装锁定版本的 dmgbuild 依赖。运行应用无需 Python。用 rustup 安装后如果当前终端找不到 cargo，先运行 `source "$HOME/.cargo/env"`。

```sh
cargo fmt --check
cargo clippy --all-targets -- -D warnings
cargo test
cargo run -- --self-test
./scripts/package.sh
```

自测使用合成画面、独立剪贴板和临时目录。可选的 `cargo run -- --check-displays` 在已获权限时从各屏读取一帧，只报告尺寸，不保存画面。脚本默认构建本机架构，输出到 `dist/Neat Snips.app` 和 `dist/Neat Snips.dmg`。通用版使用以下命令。

```sh
rustup target add aarch64-apple-darwin x86_64-apple-darwin
./scripts/package.sh --universal
```

0.3.1 为 Universal 2（arm64 和 x86_64），Bundle ID 为 `com.yczhang.neat-snips`。直接运行 `scripts/package.sh` 默认使用 Apple Development 签名，生成的测试包未公证。公开发布请使用下方的 `scripts/distribute.sh`。

打包脚本在本机只有一个有效的 Apple Development 身份时自动使用它。若身份不唯一，用 `security find-identity -v -p codesigning` 查看并通过 `SIGN_IDENTITY` 指定同一个身份。更新时保持应用标识和签名身份一致。只有一次性测试才使用 `SIGN_IDENTITY=-`，临时签名每次构建都可能导致原授权失效。`DIST_DIR` 可以指定独立的输出目录。

### Developer ID 签名与 Apple 公证

在发布用的 Mac 上安装 Developer ID Application 证书及对应私钥。首次使用时运行以下命令，按终端提示配置公证凭据，保存到本机钥匙串。不要将密钥或密码写入项目。

```sh
xcrun notarytool store-credentials "Neat Snips"
```

设置 `TEAM_ID` 为证书对应的开发者团队 ID，执行 `./scripts/distribute.sh`。如果同一团队有多张 Developer ID Application 证书，可用 `SIGN_IDENTITY` 指定其 SHA-1。使用其他钥匙串配置名称时设置 `NOTARY_PROFILE`。

脚本构建通用版，使用安全时间戳签名应用和 DMG，再向 Apple 提交 DMG。Apple 接受后，脚本附加并验证公证票据，检查磁盘映像和其中应用的 Gatekeeper 结果，将通过检查的安装包写入 `dist/Neat-Snips-版本号.dmg`。构建目录和提交记录保存在 `target/`。若在提交前中断，可在相同环境下用 `./scripts/notarize.sh 路径/Neat-Snips-版本号.dmg` 直接处理已签名的安装包。

## 实机验收

在另一台 Mac 上可按以下顺序复测。

- 分别在微信运行和退出时检查默认快捷键、冲突重试、改键与重启后的设置。
- 拒绝首次授权后从系统设置授权，检查全屏应用、从主屏触发后去副屏选区、跨屏拖选和显示器拔插。
- 复制一段文字，框选后按 Esc，粘贴应仍为原文字。再画框并用中文输入法输入「看这里」，完成后直接在原文档按 ⌘V。
- 分别测试三种输出模式、取消另存、目录不可用和同秒连续保存。
