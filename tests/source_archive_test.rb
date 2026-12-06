require 'minitest/autorun'
require_relative '../scripts/build'

class SourceArchiveTest < Minitest::Test
  def test_build_outputs_do_not_change_exported_sources
    original_build, original_sources = PAGBuild::BUILD, PAGBuild::SOURCES
    Dir.mktmpdir('pag-source-archive-') do |directory|
      PAGBuild.send(:remove_const, :BUILD)
      PAGBuild.const_set(:BUILD, directory)
      PAGBuild.send(:remove_const, :SOURCES)
      PAGBuild.const_set(:SOURCES, directory + '/sources')
      files = {
        'libpag/LICENSE.txt' => 'Apache notice',
        'tgfx/third_party/pathkit/LICENSE' => 'BSD notice',
        'libpag/src/decoder.cpp' => 'modified source',
        'libpag/.source-config' => 'hidden source file',
        'libpag/build-tool.sh' => "#!/bin/sh\nexit 0\n"
      }
      files.each do |relative, content|
        path = PAGBuild::SOURCES + '/' + relative
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, content)
      end
      File.chmod(0755, PAGBuild::SOURCES + '/libpag/build-tool.sh')
      PAGBuild.write_json(directory + '/source-config.json', PAGBuild::CONFIG)
      expected = PAGBuild.inventory
      PAGBuild.write_json(directory + '/source-hashes.json', expected)
      archive = directory + '/libpag-sources.zip'
      capture_io { PAGBuild.source_archive(archive) }
      before = extract_inventory(archive, directory + '/before')

      %w[tgfx/third_party/out/macos/libpathkit.a tgfx/third_party/out/macos/libpathkit.md5 libpag/out/cache.o].each do |relative|
        path = PAGBuild::SOURCES + '/' + relative
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, 'generated after build')
      end
      capture_io { PAGBuild.source_archive(archive) }
      after = extract_inventory(archive, directory + '/after')
      assert_equal expected, before
      assert_equal expected, after
      assert_equal before, after
      assert File.executable?(directory + '/after/sources/libpag/build-tool.sh')
      assert File.exist?(PAGBuild::SOURCES + '/tgfx/third_party/out/macos/libpathkit.a'), 'Export must not delete the build cache'
      assert_empty Dir[directory + '/source-export-*'], 'Staging directories must be cleaned'
    end
  ensure
    PAGBuild.send(:remove_const, :BUILD)
    PAGBuild.const_set(:BUILD, original_build)
    PAGBuild.send(:remove_const, :SOURCES)
    PAGBuild.const_set(:SOURCES, original_sources)
  end

  def extract_inventory(archive, destination)
    # ditto extraction restores AppleDouble sidecars to xattrs, hiding extra ZIP files.
    # Check the raw entry names, then extract as an ordinary ZIP consumer would.
    entries = PAGBuild.capture('/usr/bin/unzip', '-Z1', archive).lines.map(&:chomp).reject { |path| path.end_with?('/') }
    expected = JSON.parse(File.read(PAGBuild::BUILD + '/source-hashes.json')).keys.map { |path| 'sources/' + path }.sort
    assert_equal expected, entries.sort
    PAGBuild.capture('/usr/bin/unzip', '-q', archive, '-d', destination)
    root = destination + '/sources/'
    Dir.glob(root + '**/*', File::FNM_DOTMATCH).select { |path| File.file?(path) }.sort.to_h do |path|
      [path.delete_prefix(root), Digest::SHA256.file(path).hexdigest]
    end
  end
end
