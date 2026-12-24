# syntax=docker/dockerfile:1
FROM ubuntu:24.04

# renovate: datasource=github-releases depName=arduino/arduino-cli extractVersion=^v(?<version>.+)$
ARG ARDUINO_CLI_VERSION=1.6.1
# renovate: datasource=github-tags depName=Infineon/arduino-devops
ARG ARDUINO_DEVOPS_REF=0.17.1
# renovate: datasource=pypi depName=ottu
ARG OTTU_VERSION=0.5.2
# renovate: datasource=github-releases depName=Infineon/arduino-ottu-target
ARG OTTU_TARGET_VERSION=0.2.1
# Path (inside the build context) of the YAML file listing the cores to preinstall
ARG CORES_FILE=cores.yml

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        bzip2 ca-certificates curl git jq libusb-1.0-0 python3 python3-venv udev zstd \
    && rm -rf /var/lib/apt/lists/*

RUN set -eux; \
    tarball="arduino-cli_${ARDUINO_CLI_VERSION}_Linux_64bit.tar.gz"; \
    curl -fsSL -o "/tmp/${tarball}" "https://downloads.arduino.cc/arduino-cli/${tarball}"; \
    curl -fsSL -o /tmp/checksums.txt "https://github.com/arduino/arduino-cli/releases/download/v${ARDUINO_CLI_VERSION}/${ARDUINO_CLI_VERSION}-checksums.txt"; \
    (cd /tmp && grep " ${tarball}\$" checksums.txt | sha256sum -c -); \
    tar -xzf "/tmp/${tarball}" -C /usr/local/bin arduino-cli; \
    rm -f "/tmp/${tarball}" /tmp/checksums.txt

# The cores and tools live outside $HOME: GitHub Actions container jobs override HOME.
ENV ARDUINO_DIRECTORIES_DATA=/opt/arduino/data \
    ARDUINO_DIRECTORIES_USER=/opt/arduino/user \
    VIRTUAL_ENV=/opt/venv
ENV PATH="${VIRTUAL_ENV}/bin:${PATH}"

RUN mkdir -p "${ARDUINO_DIRECTORIES_DATA}" "${ARDUINO_DIRECTORIES_USER}/hardware" "${ARDUINO_DIRECTORIES_USER}/libraries" \
    && python3 -m venv "${VIRTUAL_ENV}"

# The arduino-devops scripts are not executable and resolve their config relative
# to their own location, so they are exposed through wrappers instead of symlinks.
RUN set -eux; \
    git clone https://github.com/Infineon/arduino-devops /opt/arduino-devops; \
    git -C /opt/arduino-devops checkout "${ARDUINO_DEVOPS_REF}"; \
    pip install --no-cache-dir -r /opt/arduino-devops/requirements.txt "ottu==${OTTU_VERSION}"; \
    for script in /opt/arduino-devops/*.py; do \
        name="$(basename "${script}")"; \
        [ "${name}" = "arduino-cli-install.py" ] && continue; \
        printf '#!/bin/sh\nexec python %s "$@"\n' "${script}" > "/usr/local/bin/${name}"; \
        chmod +x "/usr/local/bin/${name}"; \
    done

COPY scripts/install-cores.py /opt/ci-scripts/install-cores.py
COPY --chmod=755 scripts/ci-setup-asset.sh /usr/local/bin/ci-setup-asset
COPY ${CORES_FILE} /tmp/cores.yml

# The CI workspace is owned by the runner user while jobs run as root
RUN git config --system --add safe.directory '*'

RUN python /opt/ci-scripts/install-cores.py /tmp/cores.yml /opt/arduino/installed-cores.txt \
    && rm -rf "${ARDUINO_DIRECTORIES_DATA}/staging" /tmp/cores.yml

# On-target testing library (the target side of the ottu host tool), installed in the sketchbook libraries
RUN arduino-cli lib install "ottu-target@${OTTU_TARGET_VERSION}" \
    && rm -rf "${ARDUINO_DIRECTORIES_DATA}/staging"

# Smoke tests: no compilation, just verify the tools resolve and the cores and library are registered.
RUN arduino-cli version \
    && arduino-cli core list \
    && arduino-cli lib list | grep -q ottu-target \
    && ottu --help > /dev/null \
    && arduino-ci.py --help > /dev/null \
    && python --version

CMD ["/bin/bash"]
