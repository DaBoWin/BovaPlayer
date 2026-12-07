# BovaPlayer macOS Debug 构建与启动

以下命令使用本机的 Flutter SDK，从当前工作区的 `lib/main.dart` 构建 macOS Debug 版。换机器时，按实际位置调整 Flutter SDK 和仓库路径。

## 重新构建并打开

如果 BovaPlayer 正在运行，先在应用里按 `⌘Q` 退出，确保重新启动时加载这次生成的构建。

首次构建或 Flutter 依赖有变动时，先在 `ui/flutter_app` 目录运行 `/Users/robert/code/rea/.tools/flutter/bin/flutter pub get`。下面的 `--no-pub` 会复用已解析的依赖。

```zsh
(
  cd /Users/robert/code/rea/code/BovaPlayer/ui/flutter_app &&
  export PATH="/Users/robert/code/rea/.tools/flutter/bin:/opt/homebrew/bin:/usr/local/bin:$PATH" &&
  flutter build macos --debug --no-pub --target lib/main.dart &&
  open "$PWD/build/macos/Build/Products/Debug/BovaPlayer.app"
)
```

构建成功后，`open` 会打开刚生成的 `build/macos/Build/Products/Debug/BovaPlayer.app`。

## 打开已构建的 App

```zsh
open /Users/robert/code/rea/code/BovaPlayer/ui/flutter_app/build/macos/Build/Products/Debug/BovaPlayer.app
```

窗口出现后，可以用下面的命令核对运行进程的路径。

```zsh
pgrep -fl '/Build/Products/Debug/BovaPlayer\.app/Contents/MacOS/BovaPlayer'
```

## 可选：构建前跑播放器测试

```zsh
cd /Users/robert/code/rea/code/BovaPlayer/ui/flutter_app &&
BOVA_FFI_LIBRARY="$PWD/macos/libbova_ffi.dylib" \
  /Users/robert/code/rea/.tools/flutter/bin/flutter test --no-pub \
  test/mdk_session_lifecycle_test.dart test/dual_engine_routing_test.dart
```
