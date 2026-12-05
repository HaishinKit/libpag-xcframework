#!/usr/bin/env ruby
# Uses runner-provided Ruby only; validation runs before tool installation.
require_relative 'build'
module PAGRelease
  module_function
  def validate(value)
    PAGBuild.release_tag(value)
  end
  def missing_remote!(endpoint)
    output, status = Open3.capture2e('gh', 'api', endpoint)
    return if !status.success? && output.include?('HTTP 404')
    abort(status.success? ? 'Tag or release already exists; do not overwrite it.' : "Could not check remote state: #{output}")
  end
  def preflight(value)
    tag = validate(value)
    repo = PAGBuild::CONFIG.fetch('repository')
    missing_remote!("repos/#{repo}/git/ref/tags/#{tag}")
    # List includes drafts visible to the workflow token.
    output = PAGBuild.capture('gh', 'api', '--paginate', "repos/#{repo}/releases?per_page=100", '--jq', '.[].tag_name')
    abort 'Release already exists, including a draft.' if output.lines.map(&:strip).include?(tag)
    File.open(ENV.fetch('GITHUB_OUTPUT'), 'a') { |f| f.puts "tag=#{tag}" } if ENV['GITHUB_OUTPUT']
    tag
  end
  def check(value, root: PAGBuild::ROOT)
    tag = validate(value)
    checksum = Digest::SHA256.file(root + '/libpag.xcframework.zip').hexdigest
    abort 'Checksum file mismatch' unless File.read(root + '/libpag.xcframework.zip.sha256').split.first == checksum
    manifest = File.read(root + '/Package.swift')
    abort 'Wrong release manifest' unless manifest.include?("/releases/download/#{tag}/libpag.xcframework.zip") && manifest.include?("checksum: \"#{checksum}\"") && !manifest.include?('path: "libpag.xcframework"')
    sums = JSON.parse(File.read(root + '/dist/licensing/SHA256SUMS.json'))
    sums.each { |path, sha| abort "Artifact checksum mismatch: #{path}" unless Digest::SHA256.file(root + '/' + path).hexdigest == sha }
    tag
  end
  def commit(value)
    tag = check(value)
    PAGBuild.run('git', 'add', 'Package.swift')
    abort 'Unexpected staged files' unless PAGBuild.capture('git', 'diff', '--cached', '--name-only').lines.map(&:strip) == ['Package.swift']
    PAGBuild.run('git', 'commit', '-m', "Release #{tag}")
    PAGBuild.run('git', 'tag', tag)
  end
  def publish(value)
    tag = check(value)
    root = PAGBuild::ROOT
    abort 'Commit changes before publishing' unless PAGBuild.capture('git', 'status', '--porcelain').strip.empty?
    sha = PAGBuild.capture('git', 'rev-parse', 'HEAD').strip
    abort 'Tag must point to HEAD' unless PAGBuild.capture('git', 'rev-parse', "refs/tags/#{tag}^{commit}").strip == sha
    repo = PAGBuild::CONFIG.fetch('repository')
    remote = PAGBuild.capture('git', 'ls-remote', "https://github.com/#{repo}.git", "refs/tags/#{tag}", "refs/tags/#{tag}^{}")
    rows = remote.lines.map(&:split)
    remote_sha = (rows.find { |r| r[1].end_with?('^{}') } || rows.first || [nil]).first
    abort 'Push this exact tag before publishing' unless remote_sha == sha
    preflight_release = PAGBuild.capture('gh', 'api', '--paginate', "repos/#{repo}/releases?per_page=100", '--jq', '.[].tag_name')
    abort 'Release already exists; inspect it and recover saved artifacts.' if preflight_release.lines.map(&:strip).include?(tag)
    assets = [root + '/libpag.xcframework.zip', root + '/libpag.xcframework.zip.sha256', *Dir[root + '/dist/licensing/*']]
    PAGBuild.run('gh', 'release', 'create', tag, '--repo', repo, '--verify-tag', '--title', tag, '--generate-notes', *assets)
  end
end
if $PROGRAM_NAME == __FILE__
  command, version = ARGV
  case command
  when 'preflight' then puts PAGRelease.preflight(version)
  when 'check' then puts PAGRelease.check(version)
  when 'commit' then PAGRelease.commit(version)
  when 'publish' then PAGRelease.publish(version)
  else abort 'Usage: ruby scripts/release.rb preflight|check|commit|publish VERSION'
  end
end
