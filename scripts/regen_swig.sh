#!/usr/bin/env bash
# Regenerates the committed SWIG and header-derived sources (maintainers only;
# users build from the committed files and need neither SWIG nor Python).
# Run after changing swig/*, cmake/gen_ruby_errors.py or the core version:
#   scripts/podman.sh regen      (RR_SRC_DIR selects the core checkout)
#
# Writes:
#   native/gen/RobotRaconteurRuby_wrap.cxx, .h   C++ side of the extension
#   lib/robotraconteur/errors_gen.rb             error classes from the core headers
# CI runs this and fails if the result differs from what is committed.
set -euo pipefail
RB_DIR=${RB_DIR:-/work/robotraconteur_ruby}
RR_SRC=${RR_SRC:-/work/robotraconteur}
cd "$RB_DIR"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir -p native/gen

swig -ruby -c++ -initname robotraconteur_native -DSWIGWORDSIZE64 \
  -Iswig -I"$RR_SRC/SWIG" -I"$RR_SRC/RobotRaconteurCore/include" \
  -outdir "$T" -o "$T/RobotRaconteurRuby_wrap.cxx" \
  swig/RobotRaconteurRuby.i > "$T/swig.log" 2>&1 || { cat "$T/swig.log"; exit 1; }
python3 swig/postprocess_ruby.py "$T/RobotRaconteurRuby_wrap.cxx"
cp "$T/RobotRaconteurRuby_wrap.cxx" "$T/RobotRaconteurRuby_wrap.h" native/gen/

if [ -f cmake/gen_ruby_errors.py ]; then
  python3 cmake/gen_ruby_errors.py "$RR_SRC/RobotRaconteurCore/include/RobotRaconteur" lib/robotraconteur/errors_gen.rb
fi
echo "regen_swig: sources regenerated from $(git -C "$RR_SRC" describe --tags --always 2>/dev/null || echo "$RR_SRC")"
