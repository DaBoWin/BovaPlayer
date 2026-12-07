# Android / Windows 功能补齐记录

日期：2026-11-19。保留各平台原有播放内核，仅补齐本轮确认的五项缺口。

## 修复顺序

1. **Windows Promise 调度**：为 Chakra 注册 Promise continuation callback；按 FIFO 保存任务及其 JS 上下文，在窗口消息循环中执行。每批最多执行 256 项后重新投递消息；销毁运行时时释放待执行任务引用。
2. **Windows ES2020 转换**：移除仅处理八处操作符的限制，递归处理模板字符串 `${...}` 内的可选链和空值合并，包括米盘脚本；保留模板文字、转义插值和普通成员访问的短路行为。
3. **Android 播放会话**：原生定期发送位置、时长、暂停、音量和倍速；Flutter 转换到绝对时间轴后持久化并回传 Emby。切集时先停止旧会话，再启动新会话；退出幂等；从字幕选择等覆盖界面返回时查询真实播放状态。
4. **Android 每集元数据**：播放列表完整传递每集请求头和字幕，保留继承认证。切集时重新设置 User-Agent、Referer 和其他请求头，并重置字幕选择。其他请求头通过 MPV 原生字符串数组设置，避免逗号、反斜杠被当成列表分隔符。
5. **Android 网速**：移除“缓存时间差 × 固定 8 Mbps”估算，读取 `demuxer-cache-state/raw-input-rate`，兼容回退到 `cache-speed`。两者均不可用或无效时显示未知，不捏造吞吐；真实零速率显示 `0 B/s`。数值是 MPV 的输入速度，经过本地代理时不等同于 CDN 上游下载速度。

## 本机实际验证

| 检查 | 结果及范围 |
| --- | --- |
| Flutter 相关回归 | **58/58 通过**：ES2020、跨平台公共逻辑、Android 会话、夸克/玩偶、内容源、双内核路由、协调器、MDK 生命周期和指标。Android 平台通道在组件测试中模拟。 |
| Kotlin 原生逻辑 | **4/4 JUnit 测试通过**：真实字节速率读取、属性回退、未知/零值以及请求头数组保真和清空。 |
| Android 原生源码编译 | **通过**：Kotlin 2.2.20 编译 MPV Activity、Plugin、支持函数及弹幕依赖源码，使用实际 `mpv-android-lib:0.1.9` AAR、Flutter engine JAR 和 Android 35 SDK；资源通过 aapt2 生成。此项不是完整 APK 构建。 |
| 原生 JS 桥接集成 | **6/6 通过，运行于 macOS**：Promise 链、异步错误、并发上下文隔离、转换后嵌套模板语义、原始/转换后米盘 JSON POST。服务端为本地测试 HTTP 服务，未访问真实米盘站点。 |
| Windows C++ | **MinGW C++17 交叉语法检查通过**，使用 Flutter 实际 C++ 头文件；未运行 Windows Chakra。 |
| 修改文件 Dart 静态检查 | **0 error、0 warning、6 info**；info 为格式建议及当前 Flutter 的 material 导入弃用提示。 |
| 正常 macOS Debug 应用 | **构建通过**：集成测试后显式重新构建 `lib/main.dart`，构建目录内恢复为正常应用入口。 |

尚未完成 Windows 整包构建/实机运行、Android 完整 APK 构建/实机播放。当前本机只有 Android 35 SDK，而项目要求 compileSdk 36；上述源码编译不替代正式 Gradle 构建、JNI 运行和真机生命周期验证。

## 复测命令

以下命令从 `ui/flutter_app` 执行，并假定 Flutter 已加入 PATH、依赖已安装。`--no-pub` 复用当前锁定依赖。

### Flutter 回归

```sh
BOVA_FFI_LIBRARY="$PWD/macos/libbova_ffi.dylib" flutter test --no-pub \
  test/es2020_downlevel_test.dart \
  test/cross_platform_parity_test.dart \
  test/mpv_android_session_test.dart \
  test/quark_and_wogg_test.dart \
  test/content_sources_test.dart \
  test/dual_engine_routing_test.dart \
  test/playback_coordinator_test.dart \
  test/mdk_session_lifecycle_test.dart \
  test/playback_metrics_accuracy_test.dart
```

上面的 dylib 环境变量适用于 macOS；在其他平台执行时使用该平台的 FFI 库配置。

### macOS 原生 JS 集成与恢复正常构建

```sh
flutter test --no-pub -d macos integration_test/webox_runtime_test.dart
flutter build macos --debug --no-pub --target lib/main.dart
```

即使集成测试失败，也应在修复后重建正常入口。正常应用构建和启动详见 `docs/macos-debug-build.md`。

### Windows 后续复测（本机未执行）

在具备 Windows Flutter 桌面构建环境的机器运行：

```powershell
flutter test --no-pub -d windows integration_test/webox_runtime_test.dart
flutter build windows --debug --no-pub --target lib/main.dart
```

### Android 后续复测（本机未执行完整构建）

在具备项目要求的 Android SDK 36、Gradle 和本地库的机器运行：

```sh
flutter build apk --debug --no-pub --target lib/main.dart
cd android
./gradlew :app:testDebugUnitTest
```

连接设备后，还需验证：Emby 连续进度回传、切集后旧会话停止且新 itemId 正确、每集独立认证与字幕、字幕文件选择后返回不误退出，以及缓冲/拖动进度时的真实输入网速。原生 JS 集成测试也可用 `flutter test -d <设备ID> integration_test/webox_runtime_test.dart` 运行；测试后重新构建正常 `lib/main.dart`。
