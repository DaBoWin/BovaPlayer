# Development Guide

## Workspace

BovaPlayer is currently centered on the Flutter application in `ui/flutter_app`.

Primary areas:

- `ui/flutter_app/lib/core/` shared theme, shell, reusable widgets
- `ui/flutter_app/lib/features/` feature modules such as auth, discover, media library
- `ui/flutter_app/lib/player_window/` desktop window bootstrapping
- `.github/workflows/build.yml` CI builds and release packaging
- `scripts/` local helper scripts

## Environment

Copy `ui/flutter_app/.env.example` to `ui/flutter_app/.env` and fill the values you actually use.

Common keys:

- `SUPABASE_URL`
- `SUPABASE_ANON_KEY`
- `TMDB_READ_ACCESS_TOKEN` or `TMDB_API_KEY`
- `GITHUB_CLIENT_ID`
- `GITHUB_REDIRECT_URI`

## Local Run

macOS:

```bash
./scripts/run_macos.sh
```

Android:

```bash
cd ui/flutter_app
flutter run -d <device-id>
```

Windows:

```bash
cd ui/flutter_app
flutter run -d windows
```

## Local Build

Use the unified local build script:

```bash
./scripts/build_local.sh macos
./scripts/build_local.sh android
./scripts/build_local.sh windows
```

Notes:

- `windows` builds must run on Windows.
- `macos` builds must run on macOS.
- Android builds require Flutter + Android SDK.

## Quality Checks

```bash
cd ui/flutter_app
dart format lib
flutter analyze
```

## Release Flow

Normal release flow:

1. Commit the release-ready changes.
2. Create a new annotated version tag like `v0.7.0` on that commit.
3. Push `main` and that specific tag atomically.
4. GitHub Actions validates the tag, builds the selected platforms, and publishes the release after every selected build succeeds.

Published tags stay immutable. Use a new version for subsequent fixes instead of moving a released tag or using a force push. The workflow ignores ordinary branch pushes.

| Tag | Builds |
| --- | --- |
| `v0.7.0` | Windows, macOS, Android |
| `v0.7.0-macos` | macOS |
| `v0.7.0-windows` | Windows |
| `v0.7.0-android` | Android |
| `v0.7.0-crossplatform` | Windows, macOS, Android; legacy compatibility |

The tag supplies the application version; the Actions run number supplies the build number. Android reads both from Flutter instead of hardcoding its version. macOS rebuilds the universal Rust FFI library and runs Rust and playback regression tests; Android also runs the MPV Kotlin unit tests. A failed or canceled selected build prevents Release publication. Platform jobs skipped by a platform suffix are expected.

CI pins Flutter 3.50.0 stable. Android uses Gradle 9.3.1, AGP 9.1.1 and Kotlin 2.4.10 to meet that SDK's supported minimums. Windows extracts the MDK SDK into fvp's real package directory before CMake runs, avoiding archive extraction through Flutter's plugin symlink.

Examples:

```bash
git add -A
git commit -m "feat: release BovaPlayer 0.7.0"
git tag -a v0.7.0 -m "BovaPlayer 0.7.0"
git push --atomic origin main refs/tags/v0.7.0
```

```bash
git tag -a v0.7.0-android -m "BovaPlayer 0.7.0 for Android"
git push --atomic origin main refs/tags/v0.7.0-android
```

For a build without publishing a Release, open Actions → Build All Platforms → Run workflow and select `all`, `windows`, `macos`, or `android`.

## Useful Scripts

- `scripts/build_local.sh` local build entry point
- `scripts/run_macos.sh` quick macOS run helper
- `scripts/update_icons.sh` regenerate launcher icons
- `scripts/verify_android_smb.sh` Android SMB integration sanity check
