# Development

Use a dedicated worktree and a `codex/` branch for changes. Preserve existing work.
Use Ruby and its standard library for build/release helpers; shell is for simple commands.
Run Apple tools through `ruby scripts/with_xcode.rb COMMAND`; `.xcode-version` is shared with CI.
Keep iOS/macOS arm64 as the scope unless explicitly asked to expand it.
Do not enable GPL/LGPL dependencies. Pin and audit every bundled dependency before updating sources.
Keep local and release SwiftPM manifests separate. Never overwrite an existing release or move its tag.
