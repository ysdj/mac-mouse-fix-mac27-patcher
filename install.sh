#!/bin/bash
set -euo pipefail

REPO_RAW_BASE_DEFAULT="https://raw.githubusercontent.com/ysdj/mac-mouse-fix-mac27-patcher/main"
PATCH_BASE_URL="${MMF_PATCH_BASE_URL:-$REPO_RAW_BASE_DEFAULT}"
APP_PATH="${MMF_APP_PATH:-/Applications/Mac Mouse Fix.app}"
BACKUP_DIR="${MMF_BACKUP_DIR:-$HOME/Library/Application Support/Mac Mouse Fix Mac27 Patcher/Backups}"
IDENTITY="${MMF_CODESIGN_IDENTITY:--}"
NO_LAUNCH="${MMF_NO_LAUNCH:-0}"
SKIP_STOP="${MMF_SKIP_STOP:-0}"
SKIP_ACCESSIBILITY_UI="${MMF_SKIP_ACCESSIBILITY_UI:-0}"
WORK_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/mmf-mac27-patcher.XXXXXX")"
PATCH_DYLIB="@executable_path/../Frameworks/libMMF27Patch.dylib"
HELPER_REL="Contents/Library/LoginItems/Mac Mouse Fix Helper.app"
HELPER_APP="$APP_PATH/$HELPER_REL"
HELPER_EXE="$HELPER_APP/Contents/MacOS/Mac Mouse Fix Helper"
HELPER_FRAMEWORKS="$HELPER_APP/Contents/Frameworks"
MAIN_SWIFT="$APP_PATH/Contents/Frameworks/libswift_Concurrency.dylib"
HELPER_SWIFT="$HELPER_FRAMEWORKS/libswift_Concurrency.dylib"
SPARKLE="$APP_PATH/Contents/Frameworks/Sparkle.framework"
PATCH_LIB="$HELPER_FRAMEWORKS/libMMF27Patch.dylib"
MODE="${1:-install}"

log() {
  printf '\033[1;34m==>\033[0m %s\n' "$*"
}

warn() {
  printf '\033[1;33mwarning:\033[0m %s\n' "$*" >&2
}

die() {
  printf '\033[1;31merror:\033[0m %s\n' "$*" >&2
  exit 1
}

cleanup() {
  rm -rf "$WORK_ROOT"
}
trap cleanup EXIT

download() {
  local url="$1"
  local out="$2"
  curl -fsSL "$url" -o "$out"
}

require_tool() {
  command -v "$1" >/dev/null 2>&1 || die "Missing required tool: $1"
}

run_osascript_quit() {
  osascript -e 'tell application "Mac Mouse Fix" to quit' >/dev/null 2>&1 || true
}

current_macos_major() {
  sw_vers -productVersion | awk -F. '{print $1}'
}

sign_path() {
  local path="$1"
  codesign --force --sign "$IDENTITY" --timestamp=none --options runtime "$path"
}

sign_app_with_entitlements() {
  local path="$1"
  local entitlements="$2"
  codesign --force --sign "$IDENTITY" --timestamp=none --options runtime --entitlements "$entitlements" "$path"
}

verify_helper_loaded_patch() {
  local pid
  pid="$(pgrep -x "Mac Mouse Fix Helper" | head -n 1 || true)"
  if [[ -z "$pid" ]]; then
    return 1
  fi
  vmmap "$pid" 2>/dev/null | grep -q "libMMF27Patch.dylib"
}

print_permission_note() {
  cat <<EOF

System permission note:
- This patcher re-signs Mac Mouse Fix locally. macOS may treat the helper as a
  changed app for Privacy & Security permissions.
- The installer tries to trigger Mac Mouse Fix's own Accessibility permission UI.
- If mouse features still do not work after patching, open:
  System Settings > Privacy & Security > Accessibility
- Enable "Mac Mouse Fix Helper". If it is already enabled but still not working,
  remove the old entry and add it again from:
  $HELPER_APP

EOF
}

trigger_mmf_accessibility_flow() {
  if [[ "$SKIP_ACCESSIBILITY_UI" == "1" ]]; then
    warn "MMF_SKIP_ACCESSIBILITY_UI=1 is set; not triggering Mac Mouse Fix's Accessibility UI."
    return
  fi

  log "Refreshing Mac Mouse Fix Accessibility registration"
  if ! open -W -n -a "$HELPER_APP" --args forceUpdateAccessibilitySettings >/dev/null 2>&1; then
    warn "Could not run Mac Mouse Fix Helper's forceUpdateAccessibilitySettings mode."
  fi

  log "Triggering Mac Mouse Fix permission UI"
  open "$APP_PATH" >/dev/null 2>&1 || true
  sleep 2
  open "macmousefix:restarthelper?delay=0" >/dev/null 2>&1 || true
}

restore_latest_backup() {
  local latest_file latest_backup
  latest_file="$BACKUP_DIR/latest-backup.txt"
  [[ -f "$latest_file" ]] || die "No latest backup marker found at: $latest_file"
  latest_backup="$(cat "$latest_file")"
  [[ -d "$latest_backup" ]] || die "Latest backup app was not found at: $latest_backup"

  log "Stopping Mac Mouse Fix"
  run_osascript_quit
  pkill -x "Mac Mouse Fix" >/dev/null 2>&1 || true
  pkill -x "Mac Mouse Fix Helper" >/dev/null 2>&1 || true
  sleep 1

  log "Restoring backup"
  rm -rf "$APP_PATH"
  ditto "$latest_backup" "$APP_PATH"
  xattr -cr "$APP_PATH"
  log "Restored: $APP_PATH"

  open "$APP_PATH" >/dev/null 2>&1 || true
  print_permission_note
  printf '\nRestore complete.\n'
}

main() {
  if [[ "$MODE" == "--restore" || "$MODE" == "restore" ]]; then
    restore_latest_backup
    return
  fi
  if [[ "$MODE" != "install" ]]; then
    die "Unknown argument: $MODE"
  fi

  require_tool curl
  require_tool python3
  require_tool clang
  require_tool codesign
  require_tool ditto
  require_tool open

  if [[ "$(uname -s)" != "Darwin" ]]; then
    die "This patcher only runs on macOS."
  fi

  local major
  major="$(current_macos_major)"
  if [[ "$major" =~ ^[0-9]+$ ]] && (( major < 26 )); then
    warn "This patch is only needed on macOS 26/27+. Your system reports macOS $(sw_vers -productVersion)."
  fi

  [[ -d "$APP_PATH" ]] || die "Mac Mouse Fix was not found at: $APP_PATH"
  [[ -x "$HELPER_EXE" ]] || die "Mac Mouse Fix Helper executable was not found at: $HELPER_EXE"
  [[ -d "$HELPER_FRAMEWORKS" ]] || die "Helper Frameworks folder was not found at: $HELPER_FRAMEWORKS"

  log "Downloading patch sources"
  mkdir -p "$WORK_ROOT/src" "$WORK_ROOT/entitlements"
  download "$PATCH_BASE_URL/src/MMF27Patch.m" "$WORK_ROOT/src/MMF27Patch.m"
  download "$PATCH_BASE_URL/src/patch_macho_load.py" "$WORK_ROOT/src/patch_macho_load.py"
  download "$PATCH_BASE_URL/entitlements/local-runtime.plist" "$WORK_ROOT/entitlements/local-runtime.plist"
  chmod +x "$WORK_ROOT/src/patch_macho_load.py"

  log "Backing up Mac Mouse Fix"
  mkdir -p "$BACKUP_DIR"
  local stamp backup_app
  stamp="$(date +%Y%m%d-%H%M%S)"
  backup_app="$BACKUP_DIR/$stamp/Mac Mouse Fix.app"
  mkdir -p "$(dirname "$backup_app")"
  ditto "$APP_PATH" "$backup_app"
  printf '%s\n' "$backup_app" > "$BACKUP_DIR/latest-backup.txt"
  log "Backup saved to: $backup_app"

  log "Stopping Mac Mouse Fix"
  if [[ "$SKIP_STOP" == "1" ]]; then
    warn "MMF_SKIP_STOP=1 is set; not stopping running Mac Mouse Fix processes."
  else
    run_osascript_quit
    pkill -x "Mac Mouse Fix" >/dev/null 2>&1 || true
    pkill -x "Mac Mouse Fix Helper" >/dev/null 2>&1 || true
    sleep 1
  fi

  log "Preparing app bundle"
  find "$APP_PATH" -name embedded.provisionprofile -delete
  xattr -cr "$APP_PATH"

  log "Building universal hotpatch dylib"
  clang -arch arm64 -arch x86_64 \
    -fobjc-arc -fmodules -mmacosx-version-min=10.15 \
    -dynamiclib "$WORK_ROOT/src/MMF27Patch.m" \
    -install_name "$PATCH_DYLIB" \
    -framework Foundation -framework AppKit -framework CoreGraphics -framework QuartzCore \
    -o "$PATCH_LIB"

  log "Injecting helper load command"
  python3 "$WORK_ROOT/src/patch_macho_load.py" "$HELPER_EXE" "$PATCH_DYLIB"

  log "Re-signing app bundle"
  sign_path "$PATCH_LIB"
  [[ -f "$HELPER_SWIFT" ]] && sign_path "$HELPER_SWIFT"
  [[ -f "$MAIN_SWIFT" ]] && sign_path "$MAIN_SWIFT"
  [[ -d "$SPARKLE" ]] && codesign --force --sign "$IDENTITY" --timestamp=none --options runtime --deep "$SPARKLE"
  sign_app_with_entitlements "$HELPER_APP" "$WORK_ROOT/entitlements/local-runtime.plist"
  sign_app_with_entitlements "$APP_PATH" "$WORK_ROOT/entitlements/local-runtime.plist"

  log "Verifying code signature"
  codesign --verify --deep --strict "$APP_PATH"

  log "Starting Mac Mouse Fix"
  if [[ "$NO_LAUNCH" == "1" ]]; then
    warn "MMF_NO_LAUNCH=1 is set; skipping app launch and helper load check."
    print_permission_note
    printf '\nDone. If anything goes wrong, restore the backup at:\n%s\n' "$backup_app"
    return
  fi

  trigger_mmf_accessibility_flow

  open "$APP_PATH"
  sleep 6

  if ! pgrep -x "Mac Mouse Fix Helper" >/dev/null 2>&1; then
    warn "Helper is not running yet. Open Mac Mouse Fix and enable it in the app."
  elif verify_helper_loaded_patch; then
    log "Patch loaded in Mac Mouse Fix Helper"
  else
    warn "Helper is running, but libMMF27Patch.dylib was not observed yet. Try toggling Mac Mouse Fix off and on."
  fi

  print_permission_note
  printf '\nDone. If anything goes wrong, restore the backup at:\n%s\n' "$backup_app"
}

main "$@"
