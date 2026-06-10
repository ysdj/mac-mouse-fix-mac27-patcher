# Mac Mouse Fix macOS 27 Patcher

Unofficial one-command hotpatch for [Mac Mouse Fix](https://macmousefix.com/) on macOS 27. It backports the macOS 26/27 three-finger swipe fallback from [noah-nuebling/mac-mouse-fix#1875](https://github.com/noah-nuebling/mac-mouse-fix/pull/1875) without requiring users to clone or build the full Mac Mouse Fix Xcode project.

This patcher injects a small Objective-C dylib into `Mac Mouse Fix Helper.app`, re-signs the local app bundle, and keeps a full backup before changing anything.

## Install

Run this in Terminal:

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/ysdj/mac-mouse-fix-mac27-patcher/main/install.sh)"
```

No `git clone` is needed.

## Requirements

- macOS 26 or 27, mainly intended for macOS 27.
- Mac Mouse Fix already installed at `/Applications/Mac Mouse Fix.app`.
- Apple Command Line Tools, because the patcher compiles a tiny local dylib.

If `clang` is missing, install Command Line Tools first:

```bash
xcode-select --install
```

Full Xcode is not required.

## Restore

The installer creates a backup under:

```text
~/Library/Application Support/Mac Mouse Fix Mac27 Patcher/Backups
```

To restore the latest backup:

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/ysdj/mac-mouse-fix-mac27-patcher/main/install.sh)" -- --restore
```

## What It Does

- Backs up `/Applications/Mac Mouse Fix.app`.
- Removes the original embedded provisioning profile from the local copy.
- Builds `libMMF27Patch.dylib` as a universal `arm64` + `x86_64` dylib.
- Adds an `LC_LOAD_DYLIB` load command to `Mac Mouse Fix Helper`.
- Re-signs the helper and main app locally.
- Adds `com.apple.security.cs.disable-library-validation` so bundled frameworks and the injected patch can load after local signing.
- Starts Mac Mouse Fix and checks whether the helper loaded the patch.

## Notes

- This is an unofficial community patch, not an official Mac Mouse Fix release.
- The patch is intended as a temporary workaround until an official Mac Mouse Fix build supports macOS 27.
- Local re-signing may make macOS treat the app as a modified local build. The script keeps a backup for this reason.
- If the helper does not start immediately after patching, open Mac Mouse Fix and toggle "Enable Mac Mouse Fix" off and on.

## Advanced Usage

Patch a different app path:

```bash
MMF_APP_PATH="/path/to/Mac Mouse Fix.app" /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/ysdj/mac-mouse-fix-mac27-patcher/main/install.sh)"
```

Use a specific code-signing identity instead of ad-hoc signing:

```bash
MMF_CODESIGN_IDENTITY="Developer ID Application: Example" /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/ysdj/mac-mouse-fix-mac27-patcher/main/install.sh)"
```

Use a custom backup folder:

```bash
MMF_BACKUP_DIR="$HOME/Desktop/MMF Backups" /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/ysdj/mac-mouse-fix-mac27-patcher/main/install.sh)"
```

Build and patch without launching Mac Mouse Fix, useful for testing on a copied app bundle:

```bash
MMF_NO_LAUNCH=1 MMF_APP_PATH="/path/to/Mac Mouse Fix.app" /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/ysdj/mac-mouse-fix-mac27-patcher/main/install.sh)"
```

---

# Mac Mouse Fix macOS 27 补丁

这是一个非官方的一行命令热补丁，用于让 [Mac Mouse Fix](https://macmousefix.com/) 在 macOS 27 上恢复三指滑动相关功能。补丁参考并回移了 [noah-nuebling/mac-mouse-fix#1875](https://github.com/noah-nuebling/mac-mouse-fix/pull/1875) 中针对 macOS 26/27 的三指滑动 fallback 逻辑，不需要用户 `git clone`，也不需要完整编译 Mac Mouse Fix 的 Xcode 工程。

这个补丁会把一个很小的 Objective-C 动态库注入到 `Mac Mouse Fix Helper.app`，然后对本机 app bundle 重新签名。修改前会自动做完整备份。

## 安装

在终端运行：

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/ysdj/mac-mouse-fix-mac27-patcher/main/install.sh)"
```

不需要 `git clone`。

## 需求

- macOS 26 或 27，主要面向 macOS 27。
- 已经安装 Mac Mouse Fix，路径为 `/Applications/Mac Mouse Fix.app`。
- 需要 Apple Command Line Tools，因为补丁会在本机编译一个很小的 dylib。

如果提示缺少 `clang`，先安装 Command Line Tools：

```bash
xcode-select --install
```

不需要完整 Xcode。

## 恢复

安装器会把备份放在：

```text
~/Library/Application Support/Mac Mouse Fix Mac27 Patcher/Backups
```

恢复最近一次备份：

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/ysdj/mac-mouse-fix-mac27-patcher/main/install.sh)" -- --restore
```

## 它做了什么

- 备份 `/Applications/Mac Mouse Fix.app`。
- 删除本地副本中的原始 provisioning profile。
- 编译 universal `arm64` + `x86_64` 的 `libMMF27Patch.dylib`。
- 给 `Mac Mouse Fix Helper` 增加一个 `LC_LOAD_DYLIB` load command。
- 对 helper 和主 app 进行本地重新签名。
- 加入 `com.apple.security.cs.disable-library-validation`，让本地重签后的内置 framework 和注入补丁可以正常加载。
- 启动 Mac Mouse Fix，并检查 helper 是否加载了补丁。

## 注意

- 这是非官方社区补丁，不是 Mac Mouse Fix 官方版本。
- 它适合作为官方 macOS 27 兼容版本发布前的临时方案。
- 本地重新签名会让 macOS 把这个 app 视为修改过的本地版本，所以脚本会先备份。
- 如果补丁后 helper 没有马上启动，打开 Mac Mouse Fix，把 “Enable Mac Mouse Fix” 关掉再打开一次。

## 高级用法

指定其他 app 路径：

```bash
MMF_APP_PATH="/path/to/Mac Mouse Fix.app" /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/ysdj/mac-mouse-fix-mac27-patcher/main/install.sh)"
```

指定代码签名证书，而不是默认 ad-hoc 签名：

```bash
MMF_CODESIGN_IDENTITY="Developer ID Application: Example" /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/ysdj/mac-mouse-fix-mac27-patcher/main/install.sh)"
```

指定备份目录：

```bash
MMF_BACKUP_DIR="$HOME/Desktop/MMF Backups" /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/ysdj/mac-mouse-fix-mac27-patcher/main/install.sh)"
```

只构建和打补丁但不启动 Mac Mouse Fix，适合在复制出来的 app bundle 上测试：

```bash
MMF_NO_LAUNCH=1 MMF_APP_PATH="/path/to/Mac Mouse Fix.app" /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/ysdj/mac-mouse-fix-mac27-patcher/main/install.sh)"
```
