#!/usr/bin/env bash
#
# Installs the Linux, Android and Qt dependencies for enroute. Qt requires a Qt
# account: use the installer's login prompt or QT_INSTALLER_JWT_TOKEN.
#
set -euo pipefail

if [[ $(uname -s) != Linux || $(uname -m) != x86_64 ]] ||
   ! command -v apt-get >/dev/null 2>&1; then
    echo "This script requires Debian or Ubuntu Linux on x86_64." >&2
    exit 1
fi

if [[ $EUID -eq 0 ]]; then
    sudo=()
else
    sudo=(sudo)
fi

"${sudo[@]}" apt-get update
"${sudo[@]}" apt-get install -y \
    appstream \
    ca-certificates \
    cmake \
    curl \
    extra-cmake-modules \
    git \
    libgl1-mesa-dri \
    libudev-dev \
    libva-drm2 \
    libva2 \
    libxcb-cursor0 \
    libxkbcommon-dev \
    ninja-build \
    openjdk-21-jdk \
    patchelf \
    pkg-config \
    spirv-tools \
    unzip \
    xvfb

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ANDROID_SDK_ROOT=${ANDROID_SDK_ROOT:-"$SCRIPT_DIR/3rdParty/android"}
SDKMANAGER="$ANDROID_SDK_ROOT/cmdline-tools/latest/bin/sdkmanager"
COMMAND_LINE_TOOLS_URL=https://dl.google.com/android/repository/commandlinetools-linux-17093898_latest.zip
COMMAND_LINE_TOOLS_SHA1=004febf4fc1c08a429c3a8bb9811ce5b48c69652

if [[ ! -x $SDKMANAGER ]]; then
    archive=$(mktemp)
    extracted=$(mktemp -d)
    trap 'rm -f "$archive"; rm -rf "$extracted"' EXIT
    curl --fail --location --show-error --output "$archive" "$COMMAND_LINE_TOOLS_URL"
    echo "$COMMAND_LINE_TOOLS_SHA1  $archive" | sha1sum --check
    unzip -q "$archive" -d "$extracted"
    mkdir -p "$ANDROID_SDK_ROOT/cmdline-tools"
    mv "$extracted/cmdline-tools" "$ANDROID_SDK_ROOT/cmdline-tools/latest"
    rm -f "$archive"
    rm -rf "$extracted"
    trap - EXIT
fi

export JAVA_HOME
JAVA_HOME=$(dirname "$(dirname "$(readlink -f "$(command -v java)")")")
(yes || true) | "$SDKMANAGER" --sdk_root="$ANDROID_SDK_ROOT" --licenses >/dev/null
(yes || true) | "$SDKMANAGER" --sdk_root="$ANDROID_SDK_ROOT" \
    "platforms;android-36" \
    "platform-tools" \
    "build-tools;36.0.0" \
    "ndk;30.0.16248370"

QT_DIR="$SCRIPT_DIR/3rdParty/qt"
QT_INSTALL_DIR="$QT_DIR"
QT_INSTALLER_DIR="$SCRIPT_DIR/3rdParty/qt-installer"
QT_INSTALLER="$QT_INSTALLER_DIR/qt-online-installer-linux-x64-online.run"
QT_VERSION=$(<"$SCRIPT_DIR/.github/qt-version")
if [[ ! $QT_VERSION =~ ^6\.[0-9]+\.[0-9]+$ ]]; then
    echo "Invalid Qt version in .github/qt-version: $QT_VERSION" >&2
    exit 1
fi
QT_PACKAGE_VERSION=${QT_VERSION//./}
QT_PACKAGE_PREFIX="qt.qt6.$QT_PACKAGE_VERSION"

QT_MODULES=(qtconnectivity qthttpserver qtimageformats qtlocation qtmultimedia
            qtpositioning qtserialport qtshadertools qtspeech qttasktree
            qtwebsockets qtwebview)
# Architecture-specific and add-on packages are AutoDependOn children. Select
# their parents, then verify that the needed children were installed.
QT_PACKAGES=("$QT_PACKAGE_PREFIX.linux_gcc_64" "$QT_PACKAGE_PREFIX.android")
QT_REQUIRED_PACKAGES=("$QT_PACKAGE_PREFIX.linux_gcc_64"
                      "$QT_PACKAGE_PREFIX.android_arm64_v8a")
for module in "${QT_MODULES[@]}"; do
    QT_PACKAGES+=("$QT_PACKAGE_PREFIX.addons.$module")
    QT_REQUIRED_PACKAGES+=("$QT_PACKAGE_PREFIX.addons.$module.linux_gcc_64"
                           "$QT_PACKAGE_PREFIX.addons.$module.android_arm64_v8a")
done
QT_PACKAGES+=("$QT_PACKAGE_PREFIX.addons.qtsensors")
QT_REQUIRED_PACKAGES+=(
    "$QT_PACKAGE_PREFIX.addons.qtsensors.android_arm64_v8a")

QT_OPTIONS=(--no-save-account --no-default-installations
            --show-virtual-components --accept-licenses --accept-obligations
            --accept-messages --confirm-command
            --auto-answer telemetry-question=No)

find_qt_maintenance_tool() {
    if [[ -x "$QT_INSTALL_DIR/MaintenanceTool" ]]; then
        QT_TOOL="$QT_INSTALL_DIR/MaintenanceTool"
    elif [[ -x "$QT_INSTALL_DIR/MaintenanceTool.run" ]]; then
        QT_TOOL="$QT_INSTALL_DIR/MaintenanceTool.run"
    else
        echo "No Qt Maintenance Tool found in $QT_INSTALL_DIR." >&2
        return 1
    fi
}

read_installed_qt_packages() {
    local listing line
    listing=$("$QT_TOOL" --no-save-account list '^qt\.qt6\.[0-9]+\.[a-z]')
    if [[ $listing != *'<localpackages/>'* ]] &&
       [[ $listing != *'<localpackages>'*'</localpackages>'* ]]; then
        echo "Could not read the installed Qt packages." >&2
        return 1
    fi
    QT_INSTALLED_PACKAGES=()
    while IFS= read -r line; do
        if [[ $line == *'<package '* ]]; then
            if [[ $line =~ name=\"(qt\.qt6\.[0-9]+\.[a-zA-Z0-9_.-]+)\" ]]; then
                QT_INSTALLED_PACKAGES+=("${BASH_REMATCH[1]}")
            else
                echo "Unrecognized Qt package: $line" >&2
                return 1
            fi
        fi
    done <<< "$listing"
}

if [[ -e $QT_INSTALL_DIR ]]; then
    find_qt_maintenance_tool
    read_installed_qt_packages
    OLD_QT_BASES=()
    OLD_QT_PACKAGES=()
    for package in "${QT_INSTALLED_PACKAGES[@]}"; do
        if [[ $package != "$QT_PACKAGE_PREFIX."* ]]; then
            if [[ $package =~ ^qt\.qt6\.[0-9]+\.(linux_gcc_64|android_arm64_v8a)$ ]]; then
                OLD_QT_BASES+=("$package")
            else
                OLD_QT_PACKAGES+=("$package")
            fi
        fi
    done
    if ((${#OLD_QT_BASES[@]} + ${#OLD_QT_PACKAGES[@]})); then
        echo "Removing other Qt versions before installing Qt $QT_VERSION."
        "$QT_TOOL" "${QT_OPTIONS[@]}" remove \
            "${OLD_QT_BASES[@]}" "${OLD_QT_PACKAGES[@]}"
        read_installed_qt_packages
        for package in "${QT_INSTALLED_PACKAGES[@]}"; do
            if [[ $package != "$QT_PACKAGE_PREFIX."* ]]; then
                echo "Old Qt package was not removed: $package" >&2
                exit 1
            fi
        done
    fi

    MISSING_QT_PACKAGES=()
    for package in "${QT_PACKAGES[@]}"; do
        if [[ " ${QT_INSTALLED_PACKAGES[*]} " != *" $package "* ]]; then
            MISSING_QT_PACKAGES+=("$package")
        fi
    done
    QT_PACKAGES=("${MISSING_QT_PACKAGES[@]}")
else
    mkdir -p "$QT_DIR" "$QT_INSTALLER_DIR"
    if [[ ! -f $QT_INSTALLER ]]; then
        download=$(mktemp "$QT_INSTALLER_DIR/.qt-online-installer.XXXXXXXX")
        trap 'rm -f "$download"' EXIT
        curl --fail --location --show-error --output "$download" \
            https://download.qt.io/official_releases/online_installers/qt-online-installer-linux-x64-online.run
        chmod +x "$download"
        mv "$download" "$QT_INSTALLER"
        trap - EXIT
    fi
    if [[ ! -x $QT_INSTALLER ]]; then
        echo "Qt installer is not executable: $QT_INSTALLER" >&2
        exit 1
    fi
    QT_TOOL="$QT_INSTALLER"
    QT_OPTIONS+=(--root "$QT_INSTALL_DIR")
fi

if ((${#QT_PACKAGES[@]})); then
    echo "Installing Qt $QT_VERSION into $QT_INSTALL_DIR."
    "$QT_TOOL" "${QT_OPTIONS[@]}" install "${QT_PACKAGES[@]}"
    find_qt_maintenance_tool
    read_installed_qt_packages
fi

for package in "${QT_REQUIRED_PACKAGES[@]}"; do
    if [[ " ${QT_INSTALLED_PACKAGES[*]} " != *" $package "* ]]; then
        echo "Required Qt package is missing: $package" >&2
        exit 1
    fi
done

echo
echo "Dependencies installed."
echo "Qt $QT_VERSION is installed in $QT_INSTALL_DIR."
echo "Set these variables before building for Android:"
echo "export JAVA_HOME=\"$JAVA_HOME\""
echo "export ANDROID_SDK_ROOT=\"$ANDROID_SDK_ROOT\""
echo "export ANDROID_NDK_ROOT=\"$ANDROID_SDK_ROOT/ndk/30.0.16248370\""
