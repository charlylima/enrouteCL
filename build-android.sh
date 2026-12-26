#!/usr/bin/env bash
set -euo pipefail

# Android build script for enroute
# Requires Qt for Android, Android SDK and Android NDK.

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
QT_VERSION="$(cat "${SCRIPT_DIR}/.github/qt-version")"

# Configuration
ANDROID_SDK_ROOT="${ANDROID_SDK_ROOT:-${SCRIPT_DIR}/3rdParty/android}"
ANDROID_NDK_ROOT="${ANDROID_NDK_ROOT:-${ANDROID_SDK_ROOT}/ndk/30.0.16248370}"
QT_ROOT_DIR="${SCRIPT_DIR}/3rdParty/qt/${QT_VERSION}/android_arm64_v8a"
QT_HOST_PATH="${SCRIPT_DIR}/3rdParty/qt/${QT_VERSION}/gcc_64"
BUILD_DIR="${SCRIPT_DIR}/build/android"

# Check if paths exist
if [ ! -d "$ANDROID_SDK_ROOT" ]; then
    echo "ERROR: Android SDK not found at $ANDROID_SDK_ROOT"
    exit 1
fi

if [ ! -d "$ANDROID_NDK_ROOT" ]; then
    echo "ERROR: Android NDK not found at $ANDROID_NDK_ROOT"
    exit 1
fi

if [ ! -d "$QT_ROOT_DIR" ]; then
    echo "ERROR: Qt for Android not found at $QT_ROOT_DIR"
    echo "Please run install-dependencies.sh for Qt $QT_VERSION."
    exit 1
fi

if [ ! -d "$QT_HOST_PATH" ]; then
    echo "ERROR: Qt host tools not found at $QT_HOST_PATH"
    exit 1
fi

if [[ -f "$BUILD_DIR/CMakeCache.txt" ]]; then
    CACHED_TOOLCHAIN=$(sed -n \
        's/^CMAKE_TOOLCHAIN_FILE:[^=]*=//p' "$BUILD_DIR/CMakeCache.txt")
    if [[ $CACHED_TOOLCHAIN != "$QT_ROOT_DIR"* ]]; then
        echo "Qt location changed; clearing the CMake cache."
        cmake -E remove "$BUILD_DIR/CMakeCache.txt"
        cmake -E rm -rf "$BUILD_DIR/CMakeFiles"
    fi
fi

# Export environment variables
export ANDROID_SDK_ROOT
export ANDROID_NDK_ROOT
export QT_HOST_PATH

echo "=========================================="
echo "Android Build Configuration"
echo "=========================================="
echo "Android SDK: $ANDROID_SDK_ROOT"
echo "Android NDK: $ANDROID_NDK_ROOT"
echo "Qt Android:  $QT_ROOT_DIR"
echo "Qt Host:     $QT_HOST_PATH"
echo "=========================================="

# Check for dependencies directory
if [ ! -d "$SCRIPT_DIR/3rdParty" ]; then
    echo "ERROR: 3rdParty directory not found. Run: git submodule update --init --recursive"
    exit 1
fi

# Build libzip
echo ""
echo "=========================================="
echo "Building libzip..."
echo "=========================================="
rm -rf "$SCRIPT_DIR/build-android-libzip"
$QT_ROOT_DIR/bin/qt-cmake \
    -S "$SCRIPT_DIR/3rdParty/libzip" \
    -B "$SCRIPT_DIR/build-android-libzip" \
    -G Ninja \
    -DBUILD_DOC=OFF \
    -DBUILD_EXAMPLES=OFF \
    -DBUILD_REGRESS=OFF \
    -DBUILD_SHARED_LIBS=OFF \
    -DBUILD_TOOLS=OFF \
    -DENABLE_BZIP2=OFF \
    -DENABLE_LZMA=OFF \
    -DENABLE_ZSTD=OFF \
    -DCMAKE_INSTALL_PREFIX=$QT_ROOT_DIR

cmake --build "$SCRIPT_DIR/build-android-libzip"
cmake --install "$SCRIPT_DIR/build-android-libzip"
rm -rf "$SCRIPT_DIR/build-android-libzip"

echo ""
echo "=========================================="
echo "Building enroute for Android..."
echo "=========================================="
$QT_ROOT_DIR/bin/qt-cmake \
    -S "$SCRIPT_DIR" \
    -B "$BUILD_DIR" \
    -G Ninja \
    -DCMAKE_BUILD_TYPE:STRING=Debug

cmake --build "$BUILD_DIR"
cmake --build "$BUILD_DIR" --target apk
cp "$BUILD_DIR/src/android-build/build/outputs/apk/debug/android-build-debug.apk" \
    "$SCRIPT_DIR/android-build-debug.apk"

echo ""
echo "=========================================="
echo "Build Complete!"
echo "=========================================="
echo "APK location:"
ls -lh "$SCRIPT_DIR/android-build-debug.apk"
echo "=========================================="

# Copy APK to Windows share
WIN_SHARE="/mnt/c/Users/user/win-share"
if [ -d "$WIN_SHARE" ]; then
    cp "$SCRIPT_DIR/android-build-debug.apk" "$WIN_SHARE/"
    echo "APK copied to $WIN_SHARE/android-build-debug.apk"
else
    echo "WARNING: Windows share not found at $WIN_SHARE — skipping copy"
fi

# Copy APK to /share
SHARE_DIR="/share"
if [ -d "$SHARE_DIR" ]; then
    cp "$SCRIPT_DIR/android-build-debug.apk" "$SHARE_DIR/"
    echo "APK copied to $SHARE_DIR/android-build-debug.apk"
else
    echo "WARNING: Share directory not found at $SHARE_DIR — skipping copy"
fi
