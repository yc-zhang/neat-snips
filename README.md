# 只截图 · Neat Snips

macOS 14 及以上的菜单栏截图工具。用 Rust 管理全局快捷键、选区、标注、跨屏坐标和文件写入，通过 Objective-C 调用原生 AppKit、ScreenCaptureKit 与 Core Graphics。无需登录，运行时不联网，不保留历史截图。

## 安装与首次使用

1. 打开 `Neat Snips.dmg`，将 `Neat Snips.app` 拖入「应用程序」，推出磁盘映像，再双击启动。启动后看菜单栏里的取景框，无 Dock 图标。
2. 按 **⌃⌘A** 或点菜单里的「开始截图」。快捷键冲突时可选择「更改快捷键」录制新组合，也可以自己修改微信等应用里的绑定后点「重试」。选「稍后」仍可从菜单截图。
3. 第一次主动截图时允许读取屏幕。如果拒绝过，在「系统设置 → 隐私与安全性 → 屏幕与系统音频录制」中允许 Neat Snips（部分系统称「屏幕录制」），按系统提示退出并重开。每台 Mac 需分别授权。
4. 在任意屏幕拖动框选，可跨屏。松开后可拖动选区或边角，使用矩形、箭头和文字标注。点工具栏的指针回到选择状态。

| 操作 | 效果 |
| --- | --- |
| 选择状态下双击选区、回车或点完成 | 按设置输出，默认只复制。回到原应用后按 ⌘V |
| ⌘C / ⌘S | 本次仅复制 / 另存为 PNG |
| ⌘Z | 撤销最后一条标注 |
| 输入文字时回车 | 先让输入法选词，再确认文字。再按回车完成截图 |
| Esc | 先放弃正在输入的文字，再取消截图 |

「设置…」可改快捷键和完成后的去向。文件模式首次使用时选择目录。同一秒内的重名文件加序号，另存时遇到已有文件需换名。选区最多 1.2 亿像素，跨屏使用所选显示器的最高倍率，屏幕间空隙透明。

## 构建和验证

需要 macOS、Xcode 命令行工具和稳定版 Rust，含 rustfmt、Clippy。用 rustup 安装后如果当前终端找不到 cargo，先运行 `source "$HOME/.cargo/env"`。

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

本次 0.1.0 构建为 Universal 2（arm64 和 x86_64），Bundle ID 为 `com.yczhang.neat-snips`。默认使用本机 ad hoc 签名，未做 Developer ID 签名或 Apple 公证。跨机传输后系统可能拦截打开，建议在目标 Mac 从源码构建。更新后可能需要重新授权。脚本可通过 `SIGN_IDENTITY` 指定本地签名身份。

## 实机验收

在另一台 Mac 上可按以下顺序复测。

- 分别在微信运行和退出时检查默认快捷键、冲突重试、改键与重启后的设置。
- 拒绝首次授权后从系统设置授权，检查全屏应用、从主屏触发后去副屏选区、跨屏拖选和显示器拔插。
- 复制一段文字，框选后按 Esc，粘贴应仍为原文字。再画框并用中文输入法输入「看这里」，完成后直接在原文档按 ⌘V。
- 分别测试三种输出模式、取消另存、目录不可用和同秒连续保存。
