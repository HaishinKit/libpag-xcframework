#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
exec /usr/bin/ruby scripts/with_xcode.rb /usr/bin/ruby scripts/build.rb "$@"
