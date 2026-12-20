#!/usr/bin/env bash
# Run from any directory with Flutter and a C++17 compiler on PATH.
# The official rule mode asks the native engine for every legal move.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/build/linux-test-engine"
mkdir -p "$out"

# Match the shared-library sources and definitions in engine/CMakeLists.txt.
# Flutter's Linux test runner also works on hosts without desktop CMake tools.
mapfile -d '' -t sources < <(
  find engine/src -name '*.cpp' ! -name main.cpp ! -name test_dll.cpp \
    ! -name ffishjs.cpp ! -name pyffish.cpp -print0
)
flags=(-std=c++17 -pthread -fPIC -shared -Iengine/src -DNDEBUG
       -DUSE_PTHREADS -DNNUE_EMBEDDING_OFF -DLARGEBOARDS -DALLVARS)
if [[ "$(getconf LONG_BIT)" == 64 ]]; then
  flags+=(-DIS_64BIT)
fi
"${CXX:-g++}" "${flags[@]}" "${sources[@]}" -o "$out/libstockfish.so"
export LD_LIBRARY_PATH="$out${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
exec flutter test "$@"
