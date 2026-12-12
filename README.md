# SciFin Calc

Offline-first, zero-permission scientific and global financial calculator built with Flutter and a deterministic pure-Dart engine for Android and macOS.

## Features
- **Rule-of-9 Math Engine (`lib/core/math/`):** `1×1`–`9×9` matrices, `2`–`9` linear systems, degree `2`–`9` polynomials, complex numbers, fractions, base conversions, and adaptive 2D graphing.
- **Global Financial Engine (`lib/core/finance/`):** TVM, NPV, XIRR, loan amortization, bonds, compound savings, DCA/SIP, retirement drawdown, and global tax brackets.
- **Privacy & Testing:** Zero permissions, sandboxed local storage, and **95 automated unit and widget tests**.

## Quick Start
    flutter pub get
    flutter test
    flutter build macos --release
    flutter build apk --release --target-platform android-arm64

*(Copy `android/key.properties.example` to `android/key.properties` for release signing, or omit to use debug signing.)*

## License
MIT — see [LICENSE](LICENSE).
