#!/bin/bash
# Build Enroute for Linux with the repository's Qt installation.

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
QT_VERSION="$(cat "${SCRIPT_DIR}/.github/qt-version")"
QT_PATH="${SCRIPT_DIR}/3rdParty/qt/${QT_VERSION}/gcc_64"
QT_CMAKE="${QT_PATH}/bin/qt-cmake"
BUILD_DIR="${SCRIPT_DIR}/build/linux"

if [[ ! -x "${QT_CMAKE}" ]]; then
    echo "Qt CMake wrapper not found: ${QT_CMAKE}" >&2
    exit 1
fi

if [[ -f "${BUILD_DIR}/CMakeCache.txt" ]]; then
    CACHED_TOOLCHAIN=$(sed -n \
        's/^CMAKE_TOOLCHAIN_FILE:[^=]*=//p' "${BUILD_DIR}/CMakeCache.txt")
    if [[ $CACHED_TOOLCHAIN != "${QT_PATH}"* ]]; then
        echo "Qt location changed; clearing the CMake cache."
        cmake -E remove "${BUILD_DIR}/CMakeCache.txt"
        cmake -E rm -rf "${BUILD_DIR}/CMakeFiles"
    fi
fi

echo "Configuring project with qt-cmake..."
"${QT_CMAKE}" \
    -S "${SCRIPT_DIR}" \
    -B "${BUILD_DIR}" \
    -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_EXPORT_COMPILE_COMMANDS=ON \
    -DCMAKE_PREFIX_PATH="${QT_PATH}"

echo "Building project with ninja..."
cmake --build "${BUILD_DIR}"

echo "Build completed successfully!"
echo "Run ${BUILD_DIR}/src/enroute to execute the built application."
