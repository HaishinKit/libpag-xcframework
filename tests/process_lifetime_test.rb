require 'open3'
require 'tmpdir'
root = File.expand_path('..', __dir__)
sources = ARGV[0] || File.join(root, 'build/sources/libpag')
context = File.join(sources, 'src/platform/cocoa/private')
Dir.mktmpdir('pag-process-lifetime-') do |directory|
  binary = File.join(directory, 'process-lifetime')
  command = ['xcrun', 'clang++', '-std=c++17', '-arch', 'arm64', '-mmacosx-version-min=12.0', '-I', context,
             File.join(__dir__, 'process_lifetime.cpp'), File.join(context, 'HardwareDecodeContext.mm'),
             '-framework', 'Foundation', '-framework', 'CoreMedia', '-framework', 'CoreVideo', '-framework', 'VideoToolbox', '-o', binary]
  output, status = Open3.capture2e(*command)
  abort output unless status.success?
  output, status = Open3.capture2e(binary)
  abort "Native shutdown regression failed (#{status}):\n#{output}" unless status.success?
end
puts 'Native context holders survive the registered worker-drain exit order.'
