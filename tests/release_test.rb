require 'minitest/autorun'
require_relative '../scripts/release'
class ReleaseSafetyTest < Minitest::Test
  def test_stable_versions_are_normalized
    assert_equal 'v4.5.106', PAGRelease.validate('4.5.106')
    assert_equal 'v4.5.106', PAGRelease.validate('v4.5.106')
  end
  def test_invalid_or_injectable_versions_are_rejected
    [nil, '', '../main', '4.5', '4.5.106-beta', '4.5.106;touch /tmp/no', "4.5.106\n"].each do |value|
      _out, _err = capture_io { assert_raises(SystemExit) { PAGRelease.validate(value) } }
    end
  end
end
require 'tmpdir'
class ArtifactIntegrityTest < Minitest::Test
  def test_modified_release_payload_is_rejected
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(root + '/dist/licensing')
      zip = root + '/libpag.xcframework.zip'
      File.binwrite(zip, 'test binary artifact')
      sha = Digest::SHA256.file(zip).hexdigest
      File.write(zip + '.sha256', sha + "  libpag.xcframework.zip\n")
      File.write(root + '/Package.swift', "url: \"https://github.com/HaishinKit/libpag-xcframework/releases/download/v4.5.106/libpag.xcframework.zip\", checksum: \"#{sha}\"")
      File.write(root + '/dist/licensing/SHA256SUMS.json', JSON.generate({'libpag.xcframework.zip'=>sha}))
      assert_equal 'v4.5.106', PAGRelease.check('4.5.106', root: root)
      File.binwrite(zip, 'modified binary artifact')
      capture_io { assert_raises(SystemExit) { PAGRelease.check('4.5.106', root: root) } }
    end
  end
end
