# Build and distribution

## Sources and configuration

`scripts/config.json` pins every source commit. `prepare` exports those commits,
not local uncommitted files, and never copies upstream binary vendors. Only the
selected component sources are acquired. Original notices are retained; assets,
platform sample projects, test suites, benchmarks, examples and prebuilts are excluded from the source bundle.
`SOURCE_CACHE=/path/to/cache` can point to existing Git repositories named after
the components; it is optional and exports the same pinned commits.

Preparation applies documented changes: an explicit source-root workaround for
vendor_tools; disabled Highway tests/examples/contrib; and C-compatible public
header declarations that retain C++ default initializers. Framework packaging
also adapts extension header include paths. An Apple VideoToolbox context-holder
lifetime correction keeps pending worker cleanup safe at process exit; it is recorded
in SOURCES.json and does not change normal callback reclamation or codec selections.
Configuration checks and source hashes before/after every platform build prevent accidental
source drift; packaging rejects mixed provenance. To update pins or recover a
partial preparation, preserve any needed results and start with a fresh `build/`.

Qt, ffavc/FFmpeg, libavc, FreeType, HarfBuzz, RTTR, standalone PNG/JPEG/WebP codecs,
ANGLE, SwiftShader, SVG, PDF, layers, Inspector, profiling and tests are disabled.
Apple system APIs handle images, fonts, video and LZ4 compression. GPU rendering
still uses OpenGL/OpenGL ES. This is a dependency-minimal configuration, not a
promise of full compatibility with every upstream asset or API.

## Outputs and validation

Three static-library slices are packaged: macOS arm64 (12+), iOS arm64 (15+)
and iOS Simulator arm64 (15+). No Intel slice or other Apple platform is included.
Each slice contains `libpag.a` and `Headers/libpag/module.modulemap`, with the C API
under `Headers/libpag/pag/c/`. Like libsrt and libdatachannel, the module map lives
inside a library-specific header directory rather than at the shared header root.
No framework bundle or umbrella header is required. Swift clients keep `import PAG`.
Release optimization is enabled; libpag/tgfx objects retain DWARF information.
Consumers must preserve their own app dSYM for symbolication. No standalone dSYM
is produced for the static archive; dependency objects may provide less detail.

`./build.sh verify` screens the actual build graph and included headers, verifies
archive architecture/platform and exported C symbols, screens unexpected codec
symbols, checks DWARF line references, then builds and runs a macOS SwiftPM
consumer. It also builds the SwiftPM product for generic iOS device and simulator
destinations with signing disabled. This complements per-component license review; symbol searches alone
are not a provenance proof. Device/simulator execution, app archive validation,
performance and streaming interoperability are not covered by those checks.

For optional macOS asset decoding, compile `tests/decode.cpp` against the built
archive and system frameworks. Test files are supplied by the caller; no PAG
assets are redistributed. Previous minimal dylib experiments are not evidence
for a newly built release archive.
Use `-I libpag.xcframework/macos-arm64/Headers` for the packaged C headers;
`verify` syntax-checks this decoder against that public header layout.

SwiftPM supplies the privacy declaration through its resource wrapper. Direct
XCFramework consumers must copy the supplied top-level `PrivacyInfo.xcprivacy`
into their app resources and inspect the final archive. The static libraries do
not carry resource bundles themselves.

## Release from Actions

Once the initial setup is on `main`, run **Release XCFramework** with an unused
stable package version, for example `4.5.106`. This version labels the package;
it does not change the pinned upstream sources. The workflow runs on `xcode-27`,
which includes Xcode 27.2, matching `.xcode-version`.

The workflow rejects existing tags/releases (including drafts), builds and verifies
all slices, generates a remote `Package.swift` with the binary ZIP checksum, and
saves the exact artifacts for 30 days before tagging. It then commits that manifest
and pushes only the new tag; `main` keeps its local development manifest. Finally,
it publishes the ZIP, checksum, source bundle, notices, source inventory and checksum
inventory. Actions needs permission to create tags/releases; no signing secret is
used for this static XCFramework. No release occurs on a push or pull request.

If publishing fails after the tag was pushed, download the saved artifact and
restore the exact ZIP/checksum and `dist/` at the existing tag. Do not rebuild,
move the tag or overwrite existing assets. Inspect any partial/draft release and
complete it using those saved assets. The publisher refuses to overwrite a release.

## Release from a Mac

1. Run `./build.sh` and `./build.sh verify` with a local manifest.
2. Check availability: `/usr/bin/ruby scripts/release.rb preflight v4.5.106`.
3. Run `./build.sh release v4.5.106` to generate the remote manifest.
4. Review and commit it, then tag and push the exact release commit.
5. Run `/usr/bin/ruby scripts/release.rb publish v4.5.106`.

`release` only writes files: it does not commit, tag, push or upload.
`publish` requires a clean checkout, the matching local/remote tag, the matching
ZIP checksum and all licensing assets. For local development, `./build.sh local`
restores the development manifest. Never use that manifest on a published tag.

## Redistribution

The package ships Apache-2.0/BSD-covered libpag, tgfx, pathkit, skcms, Highway and
concurrentqueue. Build-only vendor_tools is MIT. Detailed notices are derived from
the pinned sources, including skcms's notice supplied by tgfx. Conservative grouped
notices can mention additional BSD components without linking those components.
Original aggregate source notices also discuss optional GPL/LGPL components which
are excluded from the binary. Keep actual binary contents and notice inventories
in sync whenever changing the configuration.

License assets are copied inside the XCFramework and uploaded separately. A source
ZIP is supplied for reproducibility, although this configuration does not rely on
GPL/LGPL source-offer obligations. The ZIP is staged from the verified source-hash
manifest, so build caches and generated archives under `out/` are excluded even
after a full build. Original source paths, notices and executable modes are retained.
Host-specific resource forks and extended attributes are not included.
Preserve licenses/attributions, identify modified
Apache-covered files and avoid implying Tencent endorsement. Apple SDK components
are linked as system libraries, not redistributed. Codec patents, trademarks and
rights in imported assets require separate consideration.

The exposed API follows upstream C ownership/lifecycle rules. In particular,
`pag_file_load` requires a non-null path string; pass an empty string when there
is no path. A null pointer is not a supported substitute.

The prepared Apple VideoToolbox context holders have process lifetime, matching tgfx's
worker-pool lifetime. Ordinary function-static holder destructors can run before tgfx's
registered exit-time drain and destroy a mutex while a pending decode still uses it.
The source transformation is recorded in `SOURCES.json`; normal callback reclamation
and native build/dependency flags are unchanged. Check the deterministic exit order with:

```sh
/usr/bin/ruby scripts/with_xcode.rb /usr/bin/ruby tests/process_lifetime_test.rb
```
