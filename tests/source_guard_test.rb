require 'fileutils'
require 'json'
require 'minitest/autorun'
require 'tmpdir'
require_relative '../scripts/build'

class SourceGuardTest < Minitest::Test
  def with_sources(stale:)
    original_build = PAGBuild::BUILD
    original_sources = PAGBuild::SOURCES
    Dir.mktmpdir('pag-source-guard-') do |directory|
      PAGBuild.send(:remove_const, :BUILD)
      PAGBuild.const_set(:BUILD, directory)
      PAGBuild.send(:remove_const, :SOURCES)
      PAGBuild.const_set(:SOURCES, directory + '/sources')
      FileUtils.mkdir_p(PAGBuild::SOURCES)
      File.write(PAGBuild::SOURCES + '/pinned-source.txt', 'unchanged source bytes')
      config = JSON.parse(JSON.generate(PAGBuild::CONFIG))
      config['source_export'] = 'minimal-v2-no-benchmarks' if stale
      File.write(directory + '/source-config.json', JSON.generate(config))
      File.write(directory + '/source-hashes.json', JSON.generate(PAGBuild.inventory))
      yield
    ensure
      PAGBuild.send(:remove_const, :BUILD)
      PAGBuild.const_set(:BUILD, original_build)
      PAGBuild.send(:remove_const, :SOURCES)
      PAGBuild.const_set(:SOURCES, original_sources)
    end
  end

  def test_current_configuration_and_hashes_are_accepted
    with_sources(stale: false) { assert_nil PAGBuild.assert_sources }
  end

  def test_all_stages_reject_old_configuration_even_with_matching_old_hashes
    with_sources(stale: true) do
      [-> { PAGBuild.assert_sources }, -> { PAGBuild.build('macos') }, -> { PAGBuild.package }, -> { PAGBuild.verify }].each do |operation|
        capture_io do
          error = assert_raises(SystemExit) { operation.call }
          assert_match(/Source configuration changed/, error.message)
        end
      end
    end
  end
end
