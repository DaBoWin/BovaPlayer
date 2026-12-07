#!/usr/bin/env bash
# 在已安装 Flutter、Xcode、CocoaPods、Rust、FFmpeg 的 macOS 上复现本机验证。
# 先激活所需 SDK/缓存环境；本脚本不修改 shell 配置、不安装依赖、不删除文件。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
APP="$ROOT/ui/flutter_app"
MODE="${1:-help}"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
OUT="${BOVA_RESULTS_DIR:-$APP/build/validation/run-$STAMP}"
FIXTURES="${BOVA_FIXTURE_DIR:-$APP/build/validation/fixtures}"

if [[ "$MODE" == help || "$MODE" == --help || "$MODE" == -h ]]; then
  printf '%s\n' \
    '用法: bash scripts/validation/validate_macos.sh MODE' \
    'MODE: rust | unit | analyze | native | integration | benchmark | release | all' \
    'rust/unit 覆盖 LibraryIndex 与 SourceUri：MediaId 由 Rust 计算，Dart 不再自带一份。' \
    '可选: BOVA_FIXTURE_DIR、BOVA_RESULTS_DIR；使用当前 PATH 中的 Flutter/Rust。' \
    'all 的顺序: Rust → 单元测试 → XCTest → 实播集成 → Release 实测 → 正常 Release 包。' \
    'analyze 保留全部警告/提示及原始退出码，单独运行，不把 lint 藏在成功状态里。' \
    'integration 使用 flutter drive：flutter test 的包装入口不会启动子窗口用例。' \
    'benchmark 临时构建独立实测入口；release 会重新构建 lib/main.dart，避免交付测试应用。'
  exit 0
fi
case "$MODE" in rust|unit|analyze|native|integration|benchmark|release|all) ;; *) printf '未知模式: %s\n' "$MODE" >&2; exit 2 ;; esac
[[ "$(uname -s)" == Darwin ]] || { printf '此脚本仅用于 macOS。\n' >&2; exit 2; }
[[ -f "$APP/pubspec.yaml" && -f "$ROOT/core/Cargo.toml" ]] || { printf '仓库根目录校验失败。\n' >&2; exit 2; }
command -v flutter >/dev/null
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd -P)"
printf '验证输出: %s\n' "$OUT"
export LANG="${LANG:-en_US.UTF-8}"

run_logged() {
  local name="$1" directory="$2"
  shift 2
  printf '\n=== %s ===\n' "$name"
  (cd "$directory" && "$@") 2>&1 | tee "$OUT/$name.log"
}

DISPLAY_GUARD_PID=""

stop_display_guard() {
  if [[ -n "$DISPLAY_GUARD_PID" ]]; then
    kill "$DISPLAY_GUARD_PID" 2>/dev/null || true
    wait "$DISPLAY_GUARD_PID" 2>/dev/null || true
    DISPLAY_GUARD_PID=""
  fi
}

require_display() {
  python3 - <<'PY' | tee "$OUT/display-preflight.json"
import ctypes as C
import json
import sys
cg = C.CDLL('/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics')
cv = C.CDLL('/System/Library/Frameworks/CoreVideo.framework/CoreVideo')
cg.CGGetActiveDisplayList.argtypes = [C.c_uint32, C.POINTER(C.c_uint32), C.POINTER(C.c_uint32)]
cg.CGGetOnlineDisplayList.argtypes = cg.CGGetActiveDisplayList.argtypes
active, online = C.c_uint32(), C.c_uint32()
active_status = cg.CGGetActiveDisplayList(0, None, C.byref(active))
online_status = cg.CGGetOnlineDisplayList(0, None, C.byref(online))
cv.CVDisplayLinkCreateWithActiveCGDisplays.argtypes = [C.POINTER(C.c_void_p)]
link = C.c_void_p()
clock_status = cv.CVDisplayLinkCreateWithActiveCGDisplays(C.byref(link))
created = bool(link.value)
if created:
    cv.CVDisplayLinkRelease.argtypes = [C.c_void_p]
    cv.CVDisplayLinkRelease.restype = None
    cv.CVDisplayLinkRelease(link)
print(json.dumps({'activeStatus': active_status, 'activeDisplayCount': active.value,
                  'onlineStatus': online_status, 'onlineDisplayCount': online.value,
                  'clockCreateStatus': clock_status, 'clockCreated': created}, indent=2))
if active_status != 0 or active.value == 0 or clock_status != 0 or not created:
    print('请先在运行验证的 Mac 上解锁并唤醒显示器；无活动显示器的运行不计为通过。', file=sys.stderr)
    sys.exit(1)
PY
}

start_display_guard() {
  require_display
  if [[ -z "$DISPLAY_GUARD_PID" ]]; then
    # 仅在本脚本存活期间防止自动休眠，不解锁屏幕，不修改全局电源设置。
    /usr/bin/caffeinate -d -i -w "$$" &
    DISPLAY_GUARD_PID=$!
    trap stop_display_guard EXIT
  fi
}

rust_tests() {
  run_logged rust-tests "$ROOT/core" cargo test --locked --offline --no-default-features -p bova-library -p bova-playback -p bova-ffi
  run_logged rust-ffi-release "$ROOT/core" cargo build --locked --offline --release -p bova-ffi --no-default-features
  local lib="$APP/macos/libbova_ffi.dylib"
  [[ -f "$lib" ]] && cp "$lib" "$OUT/libbova_ffi.before.dylib"
  cp "$ROOT/core/target/release/libbova_ffi.dylib" "$lib"
  xcrun install_name_tool -id '@rpath/libbova_ffi.dylib' "$lib"
  codesign --force --sign - "$lib"
  codesign --verify --strict "$lib"
}

unit_tests() {
  run_logged flutter-unit "$APP" env "BOVA_FFI_LIBRARY=$APP/macos/libbova_ffi.dylib" flutter test --no-pub --reporter expanded
}

native_tests() {
  start_display_guard
  # xcodebuild 会沿用 Generated.xcconfig 的入口，先恢复正常主程序。
  run_logged debug-build "$APP" flutter build macos --debug --no-pub --target lib/main.dart
  run_logged native-xctest "$APP" xcodebuild -workspace macos/Runner.xcworkspace -scheme Runner -configuration Debug \
    -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath build/macos -resultBundlePath "$OUT/RunnerTests.xcresult" test
}

ensure_fixtures() {
  if [[ ! -f "$FIXTURES/manifest.json" ]]; then
    run_logged fixtures "$ROOT" bash scripts/validation/generate_fixtures.sh "$FIXTURES"
  fi
  FIXTURES="$(cd "$FIXTURES" && pwd -P)"
}

integration_tests() {
  start_display_guard
  ensure_fixtures
  run_logged dual-engine-integration "$APP" env -u BOVA_FFI_LIBRARY flutter drive --no-pub -d macos \
    --driver=test_driver/dual_engine_driver.dart --target=integration_test/dual_engine_playback_test.dart \
    "--dart-define=BOVA_FIXTURE_DIR=$FIXTURES" "--dart-define=BOVA_RESULTS_DIR=$OUT/integration"
}

release_benchmark() {
  start_display_guard
  ensure_fixtures
  run_logged benchmark-build "$APP" env -u BOVA_FFI_LIBRARY flutter build macos --release --no-pub \
    --target=tool/release_playback_benchmark.dart "--dart-define=BOVA_FIXTURE_DIR=$FIXTURES" "--dart-define=BOVA_RESULTS_DIR=$OUT/benchmark"
  # 只终止本次创建的子进程，绝不按应用名终止用户的其他播放器。
  run_logged benchmark-run "$APP" env -u BOVA_FFI_LIBRARY python3 - "$APP/build/macos/Build/Products/Release/BovaPlayer.app/Contents/MacOS/BovaPlayer" <<'PY'
import subprocess
import sys
process = subprocess.Popen([sys.argv[1]])
try:
    code = process.wait(timeout=600)
except subprocess.TimeoutExpired:
    process.terminate()
    try:
        process.wait(timeout=10)
    except subprocess.TimeoutExpired:
        process.kill()
        process.wait()
    print('Release benchmark exceeded its 600-second process deadline.', file=sys.stderr)
    code = 124
sys.exit(code)
PY
}

release_build() {
  run_logged release-build "$APP" env -u BOVA_FFI_LIBRARY flutter build macos --release --no-pub --target lib/main.dart
  local bundle="$APP/build/macos/Build/Products/Release/BovaPlayer.app"
  run_logged release-signature "$APP" codesign --verify --deep --strict --verbose=2 "$bundle"
  run_logged bundled-rust-links "$APP" xcrun otool -L "$bundle/Contents/Frameworks/libbova_ffi.dylib"
  local archive="$OUT/BovaPlayer-macOS-$(uname -m)-local.zip"
  [[ ! -e "$archive" ]] || { printf '不覆盖已有归档: %s\n' "$archive" >&2; return 2; }
  ditto -c -k --sequesterRsrc --keepParent "$bundle" "$archive"
  shasum -a 256 "$archive" | tee "$OUT/archive-sha256.txt"
  printf '本机签名验证不等于 Developer ID 签名、公证或其他系统兼容性验证。\n'
}

case "$MODE" in
  rust) rust_tests ;;
  unit) unit_tests ;;
  analyze) run_logged flutter-analyze "$APP" flutter analyze --no-pub ;;
  native) native_tests ;;
  integration) integration_tests ;;
  benchmark) release_benchmark ;;
  release) release_build ;;
  all) rust_tests; unit_tests; native_tests; integration_tests; release_benchmark; release_build ;;
esac
