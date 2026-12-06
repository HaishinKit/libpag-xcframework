# 🎞️ libpag.xcframework

[![Build](https://github.com/HaishinKit/libpag-xcframework/actions/workflows/build.yml/badge.svg)](https://github.com/HaishinKit/libpag-xcframework/actions/workflows/build.yml)
![Platforms](https://img.shields.io/badge/platforms-iOS%2015%2B%20%7C%20macOS%2012%2B-blue)
![Upstream](https://img.shields.io/badge/libpag-4.5.106-blue)
[![libpag License](https://img.shields.io/badge/libpag-Apache--2.0-green)](https://github.com/Tencent/libpag/blob/611f3fc6bd4190d8ce2c2002dccefeae930c61ef/LICENSE.txt)

An unofficial, source-built [libpag](https://github.com/Tencent/libpag) distribution
maintained for HaishinKit. It exposes libpag's C API to Swift and can be used independently.

## ✨ Features

- Static XCFramework for iOS devices, iOS Simulator, and macOS; **arm64 only**.
- Pinned libpag **4.5.106** and dependency revisions.
- OpenGL ES on iOS, OpenGL on macOS; Apple ImageIO/CoreText and system compression.
- No bundled FFmpeg, Qt, GPL/LGPL components, software H.264 decoder, or extra image codec libraries.
- C API module `libpag`, with a SwiftPM `PAG` wrapper carrying system link settings and a Privacy Manifest.

PAGView and the Objective-C/C++ interfaces are not exposed by the module.
This does not add tvOS, Mac Catalyst, visionOS or watchOS support.
Some assets may require codecs omitted from this build; validate your own files.

## 📦 Installation

Until a version tag and its binary asset have been published, build a local package:

```sh
./build.sh
./build.sh verify
```

In the consuming package:

```swift
dependencies: [.package(path: "../libpag-xcframework")],
targets: [
    .target(name: "MyApp", dependencies: [
        .product(name: "libpag", package: "libpag-xcframework")
    ])
]
```

Use `import PAG` for the wrapper, or `import libpag` for the C module.
After a release is published, replace the local dependency with this repository's
URL and its exact published version. `main` is a development reference, not a binary release.
See the [upstream API source](https://github.com/Tencent/libpag/tree/v4.5.106/include/pag/c).

## 🛠️ Build and release

Requires Apple silicon, Xcode **27.2**, CMake **3.22+**, Ninja, Node.js, Git and Ruby.
The single entry point is `build.sh`; helpers use Ruby's standard library.

```sh
./build.sh prepare
./build.sh build macos       # Or ios / ios-simulator; no argument builds all
./build.sh package
./build.sh local
./build.sh verify
```

Set `CMAKE=/path/to/cmake` and `JOBS=4` as needed.
Read [BUILDING.md](BUILDING.md) for pinned sources, validation, manual release,
Actions publishing and failure recovery. Builds do not publish anything.

## 📄 Licenses

**libpag is licensed under Apache-2.0.** Bundled dependencies retain their own
licenses; the source preparation and release assets record exact revisions and changes.
The packaging scripts, SwiftPM wrapper and other original code in this repository
use [BSD-3-Clause](LICENSE), following the packaging-code policy of
libsrt-xcframework and libdatachannel-xcframework. This does not relicense libpag
or its dependencies.
The binary ZIP includes `libpag.xcframework/Licenses/`; the release also provides
notices and the selected source bundle separately.

**App distributors must preserve the applicable notices in their app resources or
accompanying documentation.** SwiftPM does not copy the top-level `Licenses/`
directory into an app automatically. The wrapper copies the upstream Privacy Manifest
as a resource; verify its presence and accuracy in the final app archive.
When linking the XCFramework directly without SwiftPM, copy its top-level
`PrivacyInfo.xcprivacy` into the consuming app's resources. Static `.a` libraries
do not embed resources; the declaration is not copied automatically. Preserve any
existing app declarations and verify the combined declarations in the final `.xcarchive`.
Source builds exclude Tencent's additional prebuilt usage-statistics module.
Copyright-license review does not establish codec patent or PAG asset rights.
