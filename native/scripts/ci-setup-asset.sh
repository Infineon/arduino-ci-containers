#!/usr/bin/env bash
# Make the Arduino asset (core or library) checked out in the current directory the one arduino-cli builds with.
#
# Usage: ci-setup-asset <fqbn> [link|package] [package-dir]
#
# The mode only applies to cores:
#   link     use the checkout itself, with the toolchains preinstalled in the image
#   package  install the package built by arduino-packager.py from package-dir
set -euo pipefail

usage="Usage: ci-setup-asset <fqbn> [link|package] [package-dir]"
fqbn=${1:?$usage}
mode=${2:-link}
package_dir=${3:-arduino-core-package}

IFS=: read -r vendor arch _ <<< "${fqbn}"
platform_dir="${ARDUINO_DIRECTORIES_DATA}/packages/${vendor}/hardware/${arch}"
asset_type=$(arduino-release.py info asset-type)

if [ "${asset_type}" = "core" ]; then
    case "${mode}" in
        package)
            pckg-install-local.py --pckg-dir "${package_dir}"
            ;;
        link)
            if [ ! -d "${platform_dir}" ]; then
                echo "${vendor}:${arch} is not preinstalled in the image, use the 'package' mode" >&2
                exit 1
            fi
            # The preinstalled release takes precedence over a sketchbook platform, so it has to be removed.
            # Its toolchains are kept.
            rm -rf "${platform_dir}"
            mkdir -p "${ARDUINO_DIRECTORIES_USER}/hardware/${vendor}"
            ln -sfn "${PWD}" "${ARDUINO_DIRECTORIES_USER}/hardware/${vendor}/${arch}"
            ;;
        *)
            echo "${usage}" >&2
            exit 1
            ;;
    esac
    arduino-cli core list
else
    # Preinstalled cores keep the version pinned in the image
    if [ ! -d "${platform_dir}" ]; then
        arduino-cli core update-index
        arduino-ci.py core-install --fqbn "${fqbn}"
        # arduino-ci.py reports success even when the installation fails
        if [ ! -d "${platform_dir}" ]; then
            echo "Failed to install ${vendor}:${arch}" >&2
            exit 1
        fi
    fi
    arduino-cli lib update-index
    arduino-ci.py lib-deps-install

    # Linked last, so it replaces a library of the same name preinstalled or pulled in as a dependency
    name=$(sed -n 's/^name=//p' library.properties | tr -d '\r' | tr -c 'A-Za-z0-9_.\n-' '_')
    library_dir="${ARDUINO_DIRECTORIES_USER}/libraries/${name:?library.properties has no name}"
    rm -rf "${library_dir}"
    ln -s "${PWD}" "${library_dir}"
fi
