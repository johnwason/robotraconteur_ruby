#!/usr/bin/env bash
# Runs the Ruby tests against the extension built by scripts/build.sh.
#   scripts/test.sh [test files or dirs...]   (default: test/unit test/loopback test/interop test/crosscheck test/examples)
set -euo pipefail
cd "$(dirname "$0")/.."

PREFIX=${RR_RUBY_PREFIX:-build/install}
export RUBYLIB="$PWD/lib:$PWD/$PREFIX/lib/ruby${RUBYLIB:+:$RUBYLIB}"
export RR_TEST_BIN=${RR_TEST_BIN:-$PWD/build/rr/test/out_reldebug/bin}
export RR_SOURCE_DIR=${RR_SOURCE_DIR:-$(cd .. && pwd)/robotraconteur}

targets=("$@")
[ ${#targets[@]} -eq 0 ] && targets=(test/unit test/loopback test/interop test/crosscheck test/examples)

files=()
for t in "${targets[@]}"; do
  if [ -d "$t" ]; then
    while IFS= read -r f; do files+=("$f"); done < <(find "$t" -name 'test_*.rb' | sort)
  elif [ -f "$t" ]; then
    files+=("$t")
  fi
done
[ ${#files[@]} -eq 0 ] && { echo "test.sh: no tests found" >&2; exit 1; }

ruby -e 'require "robotraconteur"; puts "robotraconteur #{RobotRaconteur::VERSION}"'
status=0
for f in "${files[@]}"; do
  echo "== $f"
  # One process per file: each test file sets up its own node.
  ruby -Itest "$f" ${TESTOPTS:-} || status=1
done
exit $status
