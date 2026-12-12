# SciFin Calc — Local Build & Verification Contract

## Specifications
- Read `CALC_PRO_SPEC.md` and `FIN_GLOBAL_SPEC.md` before writing code.
- Implement a clean-room, offline Flutter app targeting `android` (ARM64) and `macos` (Apple Silicon).

## Zero-Permission & Offline Rules
- Zero network calls, telemetry, or external font/CDN fetches (`MUSE_WEB_SEARCH_MODE=off`).
- `android/app/src/main/AndroidManifest.xml` must declare ZERO `<uses-permission>` entries.
- `macos/Runner/Release.entitlements` and `DebugProfile.entitlements` must keep App Sandbox enabled, omit `com.apple.security.network.client`, and include only `com.apple.security.files.user-selected.read-write`.

## Android Release Signing
- Configure `android/app/build.gradle` (or `build.gradle.kts`) `release` signingConfig to use `android/key.properties` (falling back to debug signing when absent).

## Verification Gate
- Keep all math (`lib/core/math/`) and finance (`lib/core/finance/`) logic in pure Dart with zero Flutter UI imports.
- All test vectors in `CALC_PRO_SPEC.md` (`M1`–`M10`) and `FIN_GLOBAL_SPEC.md` (`G1`–`G10`) must pass under `flutter test` before building release binaries.
