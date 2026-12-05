#!/usr/bin/env ruby
require 'json'
require 'fileutils'
require 'open3'
require 'digest'
require 'pathname'
require 'shellwords'

module PAGBuild
  ROOT = File.expand_path('..', __dir__)
  BUILD = ROOT + '/build'
  CONFIG = JSON.parse(File.read(__dir__ + '/config.json'))
  SOURCES = BUILD + '/sources'
  PLATFORMS = {
    'macos' => ['macosx', 'arm64-apple-macos12.0', '12.0', 'MACOS'],
    'ios' => ['iphoneos', 'arm64-apple-ios15.0', '15.0', 'IOS'],
    'ios-simulator' => ['iphonesimulator', 'arm64-apple-ios15.0-simulator', '15.0', 'IOSSIMULATOR']
  }.freeze
  FORBIDDEN = %r{(?:/|\b)(?:ffavc|ffmpeg|libavc|freetype|harfbuzz|rttr|libwebp|libjpeg-turbo|libpng|zlib|angle|swiftshader|flatbuffers|expat|digestpp|Qt\w*)(?:/|\b)}i
  module_function

  def run(*args, **options)
    puts "+ #{args.shelljoin}"
    unless system(*args, **options)
      log = options[:out]
      if log.respond_to?(:path)
        log.flush
        warn File.readlines(log.path).last(50).join
      end
      abort "Command failed: #{args.first}"
    end
  end

  def capture(*args, **options)
    output, status = Open3.capture2e(*args, **options)
    abort "#{args.first} failed: #{output}" unless status.success?
    output
  end

  def cmake
    ENV.fetch('CMAKE', 'cmake')
  end

  def component_dir(c)
    SOURCES + '/' + c.fetch('directory')
  end

  def write_json(path, data)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, JSON.pretty_generate(data) + "\n")
  end

  def inventory
    files = Dir.glob(SOURCES + '/**/*', File::FNM_DOTMATCH).select { |f| File.file?(f) }
    files.reject! { |f| f.include?('/third_party/out/') || f.include?('/out/') || f.include?('/.git/') }
    files.sort.to_h { |f| [f.delete_prefix(SOURCES + '/'), Digest::SHA256.file(f).hexdigest] }
  end

  def assert_sources
    abort 'Source configuration changed; use a new build directory and prepare again.' unless JSON.parse(File.read(BUILD + '/source-config.json')) == CONFIG
    expected = JSON.parse(File.read(BUILD + '/source-hashes.json'))
    abort 'Source files changed; use a new build directory and prepare again.' unless inventory == expected
  end

  def prepare
    FileUtils.mkdir_p(BUILD)
    if File.exist?(BUILD + '/source-hashes.json')
      assert_sources
      return
    end
    abort 'Partial sources exist; move build/sources aside before retrying.' if File.exist?(SOURCES)
    FileUtils.mkdir_p(SOURCES)
    CONFIG.fetch('components').each do |c|
      checkout = BUILD + '/checkouts/' + c.fetch('name')
      local = ENV['SOURCE_CACHE'] && File.join(ENV['SOURCE_CACHE'], c.fetch('name'))
      checkout = local if local && File.directory?(File.join(local, '.git'))
      unless File.directory?(checkout)
        FileUtils.mkdir_p(File.dirname(checkout))
        run('git', 'clone', '--no-checkout', '--filter=blob:none', c.fetch('url'), checkout)
      end
      revision = c.fetch('revision')
      _, present = Open3.capture2e('git', '-C', checkout, 'cat-file', '-e', revision + '^{commit}')
      run('git', '-C', checkout, 'fetch', '--depth=1', 'origin', revision) unless present.success?
      dest = component_dir(c)
      FileUtils.mkdir_p(dest)
      # Export the pinned commit, never dirty files or upstream prebuilt vendor binaries.
      exclusions = %w[assets test tests benchmarks examples viewer exporter android mac ios win linux ohos web vendor resources]
      entries = capture('git', '-C', checkout, 'ls-tree', '--name-only', revision).lines.map(&:strip)
      selected = entries.reject { |e| exclusions.include?(e) }
      # Apple sources and privacy files are retained: platform implementations live under src/.
      commands = [['git', '-c', 'filter.lfs.required=false', '-c', 'filter.lfs.process=', '-C', checkout, 'archive', revision, '--', *selected], ['tar', '-x', '-C', dest]]
      statuses = Open3.pipeline(*commands)
      abort "Source export failed for #{c['name']}" unless statuses.all?(&:success?)
    end
    FileUtils.cp_r(SOURCES + '/libpag/third_party/vendor_tools', SOURCES + '/tgfx/third_party/vendor_tools')
    %w[libpag tgfx].each do |name|
      path = SOURCES + "/#{name}/third_party/vendor_tools/vendor.cmake"
      text = File.read(path)
      text = "# Modified by HaishinKit: explicit source root for pinned vendor-build.\n" + text
      text = text.gsub('/vendor-build -p', '/vendor-build -s "${CMAKE_CURRENT_SOURCE_DIR}" -p')
      File.write(path, text)
    end
    path = SOURCES + '/tgfx/vendor.json'
    data = JSON.parse(File.read(path))
    data['vendors'].find { |v| v['name'] == 'highway' }['cmake']['arguments'] = %w[-DHWY_ENABLE_TESTS=OFF -DHWY_ENABLE_EXAMPLES=OFF -DHWY_ENABLE_CONTRIB=OFF ]
    File.write(path, JSON.pretty_generate(data) + "\n")
    types = SOURCES + '/libpag/include/pag/c/pag_types.h'
    text = File.read(types).sub("#include <cstddef>\n#include <cstdint>", "// Modified by HaishinKit: make the public C API importable from C and Swift.\n#include <stddef.h>\n#include <stdint.h>\n#include <stdbool.h>")
    text = text.sub('#include <stdbool.h>', "#include <stdbool.h>\n#ifdef __cplusplus\n#define HK_PAG_DEFAULT(value) = value\n#else\n#define HK_PAG_DEFAULT(value)\n#endif")
    text = text.gsub(/ = (0x[0-9A-Fa-f]+|0|nullptr);/) { " HK_PAG_DEFAULT(#{$1});" }
    text = text.sub('typedef struct pag_decoder PAGDecoder;', "typedef struct pag_decoder pag_decoder;\ntypedef struct pag_decoder PAGDecoder;")
    File.write(types, text)
    # tgfx registers its task-pool drain before the first VideoToolbox decode. Ordinary
    # function-static graveyard destructors would therefore run before that drain at exit.
    # These holders must have process lifetime, like tgfx::TaskGroup itself.
    context = SOURCES + '/libpag/src/platform/cocoa/private/HardwareDecodeContext.mm'
    text = File.read(context)
    text.sub!("  static std::mutex mutex;\n", "  // Modified by HaishinKit: survive tgfx's asynchronous task-pool shutdown.\n  static auto& mutex = *new std::mutex();\n") || abort('VT graveyard mutex seam changed')
    text.sub!("  static std::vector<VTDecodeOutputContext*> graveyard;\n", "  // Modified by HaishinKit: pending callbacks/tasks may still sweep during shutdown.\n  static auto& graveyard = *new std::vector<VTDecodeOutputContext*>();\n") || abort('VT graveyard storage seam changed')
    File.write(context, text)
    write_json(BUILD + '/source-config.json', CONFIG)

    write_json(BUILD + '/source-hashes.json', inventory)
  end

  def build_flags(platform)
    sdk, _, minimum, = PLATFORMS.fetch(platform)
    flags = %w[-G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES=arm64 -DPAG_BUILD_FRAMEWORK=OFF -DPAG_BUILD_SHARED=OFF -DPAG_BUILD_TESTS=OFF -DPAG_USE_C=ON -DPAG_USE_OPENGL=ON -DPAG_USE_SYSTEM_LZ4=ON -DPAG_USE_QT=OFF -DPAG_USE_FFAVC=OFF -DPAG_USE_LIBAVC=OFF -DPAG_USE_FREETYPE=OFF -DPAG_USE_HARFBUZZ=OFF -DPAG_USE_RTTR=OFF -DPAG_USE_ANGLE=OFF -DPAG_USE_SWIFTSHADER=OFF -DPAG_ENABLE_PROFILING=OFF -DTGFX_USE_INSPECTOR=OFF -DTGFX_BUILD_SVG=OFF -DTGFX_BUILD_PDF=OFF -DTGFX_BUILD_LAYERS=OFF -DTGFX_BUILD_DRAWERS=OFF -DTGFX_BUILD_TESTS=OFF -DCMAKE_EXPORT_COMPILE_COMMANDS=ON]
    %w[PNG JPEG WEBP].each { |c| %w[DECODE ENCODE].each { |d| flags << "-DPAG_USE_#{c}_#{d}=OFF" } }
    flags += ["-DTGFX_DIR=#{SOURCES}/tgfx", "-DCMAKE_OSX_SYSROOT=#{sdk}", "-DCMAKE_OSX_DEPLOYMENT_TARGET=#{minimum}", '-DCMAKE_C_FLAGS_RELEASE=-O3 -DNDEBUG -g', '-DCMAKE_CXX_FLAGS_RELEASE=-O3 -DNDEBUG -g']
    unless platform == 'macos'
      flags += %w[-DCMAKE_SYSTEM_NAME=iOS -DIOS=ON -DCMAKE_SYSTEM_PROCESSOR=aarch64]
      flags << '-DSDK_NAME=iphonesimulator' if platform == 'ios-simulator'
    end
    flags
  end

  def build(platform)
    abort 'Unknown platform' unless PLATFORMS.key?(platform)
    assert_sources
    flags = build_flags(platform)
    dir = BUILD + '/' + platform
    FileUtils.mkdir_p(dir)
    File.open(dir + '.log', 'w') do |log|
      run(cmake, '-S', SOURCES + '/libpag', '-B', dir, *flags, out: log, err: log)
      run(cmake, '--build', dir, '--target', 'pag', '-j', ENV.fetch('JOBS', '4'), out: log, err: log)
    end
    assert_sources
    write_json(dir + '/provenance.json', {config: CONFIG, options: flags, sources: JSON.parse(File.read(BUILD + '/source-hashes.json')), xcode: capture('xcodebuild', '-version')})
  end

  def notices
    assert_sources
    code_files = Dir.glob(SOURCES + '/**/*.{h,c,cpp,cc,m,mm,js,rb}').reject { |f| f.include?('/third_party/out/') }
    copyleft = /GNU (?:Lesser |Affero )?General Public License|SPDX-License-Identifier:.*\b(?:GPL|LGPL|AGPL)-/i
    abort 'Copyleft source requires review before distribution' if code_files.any? { |f| File.read(f).match?(copyleft) }
    dest = ROOT + '/dist/licensing'
    FileUtils.mkdir_p(dest)
    pag = File.read(SOURCES + '/libpag/LICENSE.txt')
    tgfx = File.read(SOURCES + '/tgfx/LICENSE.txt')
    texts = [File.read(ROOT + '/LICENSE'), pag.split('Other dependencies and licenses:').first, tgfx.split('Other dependencies and licenses:').first,
      File.read(SOURCES + '/tgfx/third_party/pathkit/LICENSE'),
      tgfx.split('Open Source Software Licensed under the BSD 3-Clause License:')[1].split('Open Source Software Licensed under the IJG License')[0],
      File.read(SOURCES + '/tgfx/third_party/highway/LICENSE'), File.read(SOURCES + '/tgfx/third_party/highway/LICENSE-BSD3'),
      File.read(SOURCES + '/tgfx/third_party/concurrentqueue/LICENSE.md')]
    File.write(dest + '/THIRD-PARTY-LICENSES.txt', texts.map(&:strip).join("\n\n--------------------\n\n") + "\n")
    write_json(dest + '/SOURCES.json', CONFIG.merge('modifications' => ['vendor_tools source-root workaround', 'Highway tests/examples/contrib disabled', 'C-compatible pag_types.h includes, guarded C++ initializers and decoder typedef', 'packaged extension header include paths adjusted', 'VideoToolbox context graveyard holders have process lifetime to survive tgfx task-pool shutdown'], 'excluded_runtime_dependencies' => %w[ffavc FFmpeg Qt libavc FreeType HarfBuzz RTTR libwebp libjpeg-turbo libpng zlib ANGLE SwiftShader Inspector FlatBuffers]))
    File.write(dest + '/SOURCE-NOTICE.txt', "Unofficial libpag build maintained by HaishinKit. No Tencent endorsement.\nExact source revisions and modifications: SOURCES.json.\nThe source archive includes selected build sources and original notices, but omits assets, samples, test suites and prebuilts.\nCopies of optional-component GPL/LGPL license texts in upstream source notices do not indicate that those components are linked.\nPreserve THIRD-PARTY-LICENSES.txt with binary redistribution.\nApple SDK frameworks and system compression are not bundled. Imported PAG assets require their own rights. Codec patents are outside this copyright-license inventory.\n")
    capture('ditto', '-c', '-k', '--keepParent', SOURCES, dest + '/libpag-sources.zip')
  end

  def framework(platform)
    sdk, _, minimum, = PLATFORMS.fetch(platform)
    path = BUILD + '/frameworks/' + platform + '/libpag.framework'
    FileUtils.rm_rf(path)
    FileUtils.mkdir_p(path + '/Headers/pag/c')
    FileUtils.mkdir_p(path + '/Modules')
    FileUtils.cp(BUILD + '/' + platform + '/libpag.a', path + '/libpag')
    FileUtils.cp_r(Dir[SOURCES + '/libpag/include/pag/c/*'], path + '/Headers/pag/c')
    # Keep the C module self-contained in a framework header search path.
    Dir[path + '/Headers/**/*.h'].each do |header|
      text = File.read(header)
      if text.include?('#include "pag/c/')
        text = "// Modified by HaishinKit: framework-relative header imports.\n" + text.gsub(/#include "(pag\/c\/[^\"]+)"/, '#include <libpag/\1>')
        File.write(header, text)
      end
    end
    FileUtils.cp(ROOT + '/support/libpag.h', path + '/Headers')
    FileUtils.cp(ROOT + '/support/module.modulemap', path + '/Modules')
    FileUtils.cp(ROOT + '/Sources/PAG/PrivacyInfo.xcprivacy', path)
    File.write(path + '/Info.plist', <<~XML)
      <?xml version="1.0" encoding="UTF-8"?>
      <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
      <plist version="1.0"><dict>
      <key>CFBundleIdentifier</key><string>com.haishinkit.libpag</string>
      <key>CFBundleExecutable</key><string>libpag</string>
      <key>CFBundleName</key><string>libpag</string>
      <key>CFBundlePackageType</key><string>FMWK</string>
      <key>CFBundleShortVersionString</key><string>#{CONFIG.fetch('upstream_version')}</string>
      <key>CFBundleVersion</key><string>1</string>
      <key>MinimumOSVersion</key><string>#{minimum}</string>
      <key>CFBundleSupportedPlatforms</key><array><string>#{ {'macos'=>'MacOSX','ios'=>'iPhoneOS','ios-simulator'=>'iPhoneSimulator'}.fetch(platform) }</string></array>
      </dict></plist>
    XML
    if platform == 'macos'
      FileUtils.mkdir_p(path + '/Versions/A/Resources')
      %w[Headers Modules libpag].each { |name| FileUtils.mv(path + '/' + name, path + '/Versions/A/' + name) }
      %w[Info.plist PrivacyInfo.xcprivacy].each { |name| FileUtils.mv(path + '/' + name, path + '/Versions/A/Resources/' + name) }
      FileUtils.ln_s('A', path + '/Versions/Current')
      %w[Headers Modules Resources libpag].each { |name| FileUtils.ln_s('Versions/Current/' + name, path + '/' + name) }
    end
    path
  end

  def package
    assert_sources
    PLATFORMS.each_key do |platform|
      provenance = JSON.parse(File.read(BUILD + '/' + platform + '/provenance.json'))
      abort 'Stale platform build' unless provenance['config'] == CONFIG && provenance['options'] == build_flags(platform) && provenance['sources'] == JSON.parse(File.read(BUILD + '/source-hashes.json'))
    end
    notices
    output = ROOT + '/libpag.xcframework'
    FileUtils.rm_rf(output)
    args = PLATFORMS.keys.flat_map { |p| ['-framework', framework(p)] }
    run('xcodebuild', '-create-xcframework', *args, '-output', output)
    FileUtils.mkdir_p(output + '/Licenses')
    %w[THIRD-PARTY-LICENSES.txt SOURCE-NOTICE.txt SOURCES.json].each { |name| FileUtils.cp(ROOT + '/dist/licensing/' + name, output + '/Licenses') }
    zip = output + '.zip'
    FileUtils.rm_f(zip)
    run('ditto', '-c', '-k', '--keepParent', output, zip)
    sha = Digest::SHA256.file(zip).hexdigest
    File.write(zip + '.sha256', sha + "  libpag.xcframework.zip\n")
    paths = [zip, *Dir[ROOT + '/dist/licensing/*']].select { |p| File.file?(p) && File.basename(p) != 'SHA256SUMS.json' }
    write_json(ROOT + '/dist/licensing/SHA256SUMS.json', paths.to_h { |p| [p.delete_prefix(ROOT + '/'), Digest::SHA256.file(p).hexdigest] })
  end

  def manifest(tag = nil)
    text = File.read(ROOT + '/support/Package.swift')
    if tag
      tag = release_tag(tag)
      checksum = Digest::SHA256.file(ROOT + '/libpag.xcframework.zip').hexdigest
      text = text.sub('path: "libpag.xcframework"', "url: \"https://github.com/#{CONFIG['repository']}/releases/download/#{tag}/libpag.xcframework.zip\", checksum: \"#{checksum}\"")
    end
    File.write(ROOT + '/Package.swift', text)
    FileUtils.mkdir_p(ROOT + '/dist')
    File.write(ROOT + '/dist/Package.swift', text)
  end

  def release_tag(value)
    abort 'Expected a stable version such as 4.5.106 or v4.5.106.' unless value && value.match?(/\Av?\d+\.\d+\.\d+\z/)
    'v' + value.delete_prefix('v')
  end

  def verify
    assert_sources
    report = {}
    xc = JSON.parse(capture('plutil', '-convert', 'json', '-o', '-', ROOT + '/libpag.xcframework/Info.plist'))
    abort 'Wrong slice count' unless xc.fetch('AvailableLibraries').size == PLATFORMS.size
    PLATFORMS.each do |platform, (_, _, _, expected)|
      dir = BUILD + '/' + platform
      abort 'Forbidden build input' if File.read(dir + '/build.ninja').match?(FORBIDDEN)
      deps = capture('ninja', '-C', dir, '-t', 'deps')
      abort 'Forbidden header dependency' if deps.match?(FORBIDDEN)
      binary = dir + '/libpag.a'
      entry = xc.fetch('AvailableLibraries').find do |item|
        item['SupportedPlatform'] == (platform == 'macos' ? 'macos' : 'ios') && item['SupportedPlatformVariant'].to_s == (platform == 'ios-simulator' ? 'simulator' : '')
      end
      abort 'Missing packaged slice' unless entry
      packaged = ROOT + '/libpag.xcframework/' + entry.fetch('LibraryIdentifier') + '/' + entry.fetch('LibraryPath') + '/libpag'
      abort 'Packaged binary differs from verified build' unless Digest::SHA256.file(binary).hexdigest == Digest::SHA256.file(packaged).hexdigest
      sdk, triple, = PLATFORMS.fetch(platform)
      sdk_path = capture('xcrun', '--sdk', sdk, '--show-sdk-path').strip
      run('xcrun', 'clang', '-target', triple, '-isysroot', sdk_path, '-fsyntax-only', '-x', 'objective-c', '-F' + BUILD + '/frameworks/' + platform, '-include', 'libpag/libpag.h', '/dev/null')
      arch = capture('xcrun', 'lipo', '-archs', binary).strip
      abort 'Unexpected architecture' unless arch == 'arm64'
      commands = capture('xcrun', 'otool', '-l', binary)
      number = {'MACOS'=>1, 'IOS'=>2, 'IOSSIMULATOR'=>7}.fetch(expected)
      platforms = commands.scan(/platform\s+(\d+)/).flatten.map(&:to_i).uniq
      abort 'Wrong binary platform' unless platforms == [number]
      symbols = capture('xcrun', 'nm', binary)
      abort 'Forbidden runtime symbols' if symbols.match?(/\b_?(?:avcodec_|avformat_|avutil_|sws_|swr_|ffavc_|FT_Init_FreeType|hb_shape|Qt_)/)
      abort 'Missing PAG C API' unless symbols.match?(/\b_pag_file_load\b/)
      member = capture('xcrun', 'ar', '-t', binary).lines.map(&:strip).find { |name| name.end_with?('.o') }
      abort 'Missing archive objects' unless member
      probe = dir + '/debug-probe.o'
      File.binwrite(probe, capture('xcrun', 'ar', '-p', binary, member))
      dwarf = capture('xcrun', 'dwarfdump', '--debug-info', probe)
      abort 'Missing debug line information' unless dwarf.include?('DW_TAG_compile_unit') && dwarf.include?('DW_AT_stmt_list')
      report[platform] = {architecture: arch, sha256: Digest::SHA256.file(binary).hexdigest, platform: expected, dependency_checks: 'passed', debug_information: true}
    end
    FileUtils.mkdir_p(BUILD + '/consumer/Sources/Consumer')
    File.write(BUILD + '/consumer/Package.swift', <<~SWIFT)
      // swift-tools-version: 5.9
      import PackageDescription
      let package = Package(name: "Consumer", dependencies: [.package(path: "#{ROOT}")], targets: [.executableTarget(name: "Consumer", dependencies: [.product(name: "libpag", package: "libpag-xcframework")])])
    SWIFT
    FileUtils.cp(ROOT + '/tests/smoke.swift', BUILD + '/consumer/Sources/Consumer/main.swift')
    ENV['CLANG_MODULE_CACHE_PATH'] = BUILD + '/module-cache'
    ENV['SWIFTPM_MODULECACHE_OVERRIDE'] = BUILD + '/module-cache'
    run('swift', 'run', '--disable-sandbox', '--cache-path', BUILD + '/swift-cache', '--config-path', BUILD + '/swift-config', '--security-path', BUILD + '/swift-security', '--package-path', BUILD + '/consumer', 'Consumer')
    {'ios' => 'generic/platform=iOS', 'ios-simulator' => 'generic/platform=iOS Simulator'}.each do |platform, destination|
      File.open(BUILD + "/swiftpm-#{platform}.log", 'w') do |log|
        run('xcodebuild', '-scheme', 'libpag', '-destination', destination, '-derivedDataPath', BUILD + "/consumer-#{platform}", 'CODE_SIGNING_ALLOWED=NO', 'build', out: log, err: log)
      end
    end
    write_json(ROOT + '/dist/verification.json', report)
  end

  def main(args)
    command = args.shift || 'all'
    case command
    when 'all'
      prepare
      PLATFORMS.each_key { |p| build(p) }
      package
      manifest
    when 'prepare' then prepare
    when 'build' then (args.empty? ? PLATFORMS.keys : args).each { |p| build(p) }
    when 'package' then package
    when 'local' then manifest
    when 'verify' then verify
    when 'release' then manifest(args.fetch(0))
    when 'help', '--help', '-h'
      puts 'Usage: ./build.sh [all|prepare|build [macos|ios|ios-simulator]|package|local|verify|release TAG]'
      puts 'CMAKE, JOBS and SOURCE_CACHE configure local builds. release only generates a manifest; it does not publish.'
    else abort 'Unknown command; use ./build.sh help'
    end
  end
end
PAGBuild.main(ARGV) if $PROGRAM_NAME == __FILE__
