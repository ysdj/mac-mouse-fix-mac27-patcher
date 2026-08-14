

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

## System Permissions

The patcher handles local code-signing, hardened runtime library validation, and helper launch constraints. It does **not** silently grant macOS privacy permissions.

Mac Mouse Fix depends on the helper's Accessibility permission to observe and remap input. Because this patcher re-signs the app locally, macOS may treat `Mac Mouse Fix Helper` as a changed app and require you to approve Accessibility again.

After patching, the installer calls Mac Mouse Fix's own Accessibility refresh flow:

- `Mac Mouse Fix Helper.app --args forceUpdateAccessibilitySettings`
- `macmousefix:restarthelper?delay=0`

This should make Mac Mouse Fix show its built-in Accessibility permission UI when approval is needed. You still have to approve the permission yourself; the installer cannot and should not bypass macOS TCC.

If Mac Mouse Fix asks for permission or mouse features do not work:

1. Open `System Settings > Privacy & Security > Accessibility`.
2. Enable `Mac Mouse Fix Helper`.
3. If it is already enabled but still not working, remove the old entry and add the helper again from:

```text
/Applications/Mac Mouse Fix.app/Contents/Library/LoginItems/Mac Mouse Fix Helper.app
```

The installer cannot bypass this step. macOS requires explicit user approval for Accessibility.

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
- Local re-signing may require re-approving `Mac Mouse Fix Helper` in Accessibility.
- If the helper does not start immediately after patching, open Mac Mouse Fix and toggle "Enable Mac Mouse Fix" off and on.

## Advanced Usage

Patch a different app path:

```bash
MMF_APP_PATH="/path/to/Mac Mouse Fix.app" /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/ysdj/mac-mouse-fix-mac27-patcher/main/install.sh)"
```

Skip stopping Mac Mouse Fix before patching:

```bash
MMF_SKIP_STOP=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/ysdj/mac-mouse-fix-mac27-patcher/main/install.sh)"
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

Skip the Accessibility UI trigger, useful for maintainer tests:

```bash
MMF_SKIP_ACCESSIBILITY_UI=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/ysdj/mac-mouse-fix-mac27-patcher/main/install.sh)"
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

## 系统权限

安装器会处理本地代码签名、hardened runtime 的 library validation、以及 helper 启动约束。它不会静默授予 macOS 隐私权限。

Mac Mouse Fix 依赖 `Mac Mouse Fix Helper` 的“辅助功能”权限来监听和改写输入。由于这个补丁会对 app 做本地重新签名，macOS 可能会把 `Mac Mouse Fix Helper` 当成“变更后的 app”，因此需要你重新批准辅助功能权限。

打完补丁后，安装器会调用 Mac Mouse Fix 自己的辅助功能刷新流程：

- `Mac Mouse Fix Helper.app --args forceUpdateAccessibilitySettings`
- `macmousefix:restarthelper?delay=0`

这样在需要重新授权时，Mac Mouse Fix 应该会弹出它自己的辅助功能授权界面。你仍然需要亲自批准权限；安装器不能、也不应该绕过 macOS TCC。

如果 Mac Mouse Fix 提示权限，或者鼠标功能没有生效：

1. 打开 `系统设置 > 隐私与安全性 > 辅助功能`。
2. 打开 `Mac Mouse Fix Helper`。
3. 如果它已经打开但仍然无效，先删除旧条目，再从下面这个路径重新添加 helper：

```text
/Applications/Mac Mouse Fix.app/Contents/Library/LoginItems/Mac Mouse Fix Helper.app
```

安装器不能绕过这一步。macOS 要求辅助功能权限必须由用户明确批准。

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
- 本地重新签名可能需要你在“辅助功能”里重新授权 `Mac Mouse Fix Helper`。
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

跳过辅助功能 UI 触发，适合维护者测试：

```bash
MMF_SKIP_ACCESSIBILITY_UI=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/ysdj/mac-mouse-fix-mac27-patcher/main/install.sh)"
```
