#!/usr/bin/env bash
# Development build (Linux), inside the dev container (scripts/podman.sh build).
# The same steps as a user build (scripts/build_native.sh), into build/install,
# plus RobotRaconteurGen and, with RR_TESTING=ON, the core's C++ test programs
# (used by test/interop and test/crosscheck; core build in build/rr).
#   scripts/build.sh [all|ruby]     ruby: reuse the core in build/install
set -euo pipefail
RB_DIR=/work/robotraconteur_ruby
BUILD=${BUILD:-$RB_DIR/build}
export JOBS=${JOBS:-10}
export BUILD_TYPE=${BUILD_TYPE:-RelWithDebInfo}
export RR_SRC=${RR_SRC:-/work/robotraconteur}
export BUILD_DIR=$BUILD CORE_BUILD_DIR=$BUILD/rr
export CMAKE_ARGS="-DCMAKE_C_COMPILER_LAUNCHER=ccache -DCMAKE_CXX_COMPILER_LAUNCHER=ccache"
# RobotRaconteurGen generates the thunks of the C++ test programs
export CORE_CMAKE_ARGS="-DBUILD_GEN=ON -DBUILD_TESTING=${RR_TESTING:-OFF}"
[ "${1:-all}" = ruby ] && export SKIP_CORE=1

"$RB_DIR/scripts/build_native.sh" "$BUILD/install"
