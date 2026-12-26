#!/usr/bin/env bash
#
# On Linux x86_64, install Qt libraries for Linux and Android arm64 under qt/Qt.
# A Qt account is required: use the installer's login prompt or its
# QT_INSTALLER_JWT_TOKEN environment variable. The installer asks for license
# acceptance and confirmation and may select additional dependencies such as
# Qt Creator. Qt also uses a user-level metadata cache and can use existing
# account settings. Existing Qt versions are removed before the requested version
# is installed. Android builds additionally require a JDK, Android SDK and NDK,
# which this script does not install.

set -euo pipefail

if [[ $(uname -s) != Linux || $(uname -m) != x86_64 ]]; then
    echo "This script requires Linux on x86_64." >&2
    exit 1
fi

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
qt_dir="$script_dir/qt"
install_dir="$qt_dir/Qt"
installer="$qt_dir/qt-online-installer-linux-x64-online.run"
version=$(<"$script_dir/.github/qt-version")
if [[ ! $version =~ ^6\.[0-9]+\.[0-9]+$ ]]; then
    echo "Invalid Qt version in .github/qt-version: $version" >&2
    exit 1
fi
package_version=${version//./}
package_prefix="qt.qt6.$package_version"

modules=(qtconnectivity qthttpserver qtimageformats qtlocation qtmultimedia
         qtpositioning qtserialport qtshadertools qtspeech qttasktree
         qtwebsockets qtwebview)
# The architecture-specific and add-on packages are AutoDependOn children and
# cannot be selected directly; select their parents and verify the children.
packages=("$package_prefix.linux_gcc_64" "$package_prefix.android")
required_packages=("$package_prefix.linux_gcc_64"
                   "$package_prefix.android_arm64_v8a")
for module in "${modules[@]}"; do
    packages+=("$package_prefix.addons.$module")
    required_packages+=("$package_prefix.addons.$module.linux_gcc_64"
                        "$package_prefix.addons.$module.android_arm64_v8a")
done
packages+=("$package_prefix.addons.qtsensors")
required_packages+=("$package_prefix.addons.qtsensors.android_arm64_v8a")

options=(--no-save-account --no-default-installations --show-virtual-components
         --accept-licenses --accept-obligations --accept-messages --confirm-command
         --auto-answer telemetry-question=No)
find_maintenance_tool() {
    if [[ -x "$install_dir/MaintenanceTool" ]]; then
        tool="$install_dir/MaintenanceTool"
    elif [[ -x "$install_dir/MaintenanceTool.run" ]]; then
        tool="$install_dir/MaintenanceTool.run"
    else
        echo "No Qt Maintenance Tool found in $install_dir." >&2
        return 1
    fi
}

read_installed_packages() {
    local listing line
    listing=$("$tool" --no-save-account list '^qt\.qt6\.[0-9]+\.')
    if [[ $listing != *'<localpackages/>'* ]] &&
       [[ $listing != *'<localpackages>'*'</localpackages>'* ]]; then
        echo "Could not read the installed Qt packages." >&2
        return 1
    fi
    installed=()
    while IFS= read -r line; do
        if [[ $line == *'<package '* ]]; then
            if [[ $line =~ name=\"(qt\.qt6\.[0-9]+\.[a-zA-Z0-9_.-]+)\" ]]; then
                installed+=("${BASH_REMATCH[1]}")
            else
                echo "Unrecognized package in Qt Maintenance Tool output: $line" >&2
                return 1
            fi
        fi
    done <<< "$listing"
}

if [[ -e "$install_dir" ]]; then
    find_maintenance_tool
    read_installed_packages
    old_bases=()
    old_packages=()
    for package in "${installed[@]}"; do
        if [[ $package != "$package_prefix."* ]]; then
            if [[ $package =~ ^qt\.qt6\.[0-9]+\.(linux_gcc_64|android_arm64_v8a)$ ]]; then
                old_bases+=("$package")
            else
                old_packages+=("$package")
            fi
        fi
    done
    if ((${#old_bases[@]} + ${#old_packages[@]})); then
        echo "Removing other Qt versions before installing Qt $version."
        "$tool" "${options[@]}" remove "${old_bases[@]}" "${old_packages[@]}"
        read_installed_packages
        for package in "${installed[@]}"; do
            if [[ $package != "$package_prefix."* ]]; then
                echo "Old Qt package was not removed: $package" >&2
                exit 1
            fi
        done
    fi

    missing=()
    for package in "${packages[@]}"; do
        if [[ " ${installed[*]} " != *" $package "* ]]; then
            missing+=("$package")
        fi
    done
    if ((${#missing[@]})); then
        packages=("${missing[@]}")
    else
        packages=()
    fi
else
    mkdir -p "$qt_dir"
    if [[ ! -f "$installer" ]]; then
        download=$(mktemp "$qt_dir/.qt-online-installer.XXXXXXXX")
        trap 'rm -f -- "$download"' EXIT
        curl --fail --location --show-error --output "$download" \
            https://download.qt.io/official_releases/online_installers/qt-online-installer-linux-x64-online.run
        chmod +x "$download"
        mv -- "$download" "$installer"
        trap - EXIT
    fi
    if [[ ! -x "$installer" ]]; then
        echo "Qt installer is not executable: $installer" >&2
        exit 1
    fi
    tool="$installer"
    options+=(--root "$install_dir")
fi

if ((${#packages[@]})); then
    echo "Installing Qt $version for Linux x86_64 and Android arm64 into $install_dir."
    echo "Qt may select additional dependencies, including Qt Creator."
    echo "Qt account login and acceptance of licenses may be required."
    "$tool" "${options[@]}" install "${packages[@]}"
    find_maintenance_tool
    read_installed_packages
fi

for package in "${required_packages[@]}"; do
    if [[ " ${installed[*]} " != *" $package "* ]]; then
        echo "Required Qt package is missing: $package" >&2
        exit 1
    fi
done
echo "Qt $version is installed."
