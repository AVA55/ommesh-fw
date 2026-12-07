# syntax=docker/dockerfile:1
FROM ubuntu:24.04

LABEL org.opencontainers.image.source="https://github.com/cm4ker/ommesh-fw"
LABEL org.opencontainers.image.description="Pre-built CI & Release toolchain for ommesh-fw (LLVM 22, Xtensa ESP-ELF 15.2, QEMU user-static, esptool, zopfli, gh)"
LABEL org.opencontainers.image.licenses="MIT"

ARG DEBIAN_FRONTEND=noninteractive
ARG XTENSA_RELEASE=esp-15.2.0_20250920
ARG XTENSA_ARCHIVE=xtensa-esp-elf-15.2.0_20250920-x86_64-linux-gnu.tar.xz
ARG XTENSA_SHA256=e3d77ad14544814527bbe7a2d0f79ec4592a4e23392c51c7388c0e686b6a6977
ARG ESPTOOL_VERSION=4.8.1

# 1. Base tools + LLVM 22 + GitHub CLI (gh) + QEMU user-static + Python
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates \
      curl \
      git \
      gnupg \
      python3 \
      python3-venv \
      qemu-user-static \
      tar \
      xz-utils \
    && mkdir -p /usr/share/keyrings \
    && curl -fsSL https://apt.llvm.org/llvm-snapshot.gpg.key \
         | gpg --dearmor -o /usr/share/keyrings/llvm-archive-keyring.gpg \
    && echo "deb [signed-by=/usr/share/keyrings/llvm-archive-keyring.gpg] https://apt.llvm.org/noble/ llvm-toolchain-noble-22 main" \
         > /etc/apt/sources.list.d/llvm-22.list \
    && curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
         -o /usr/share/keyrings/githubcli-archive-keyring.gpg \
    && chmod go+r /usr/share/keyrings/githubcli-archive-keyring.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
         > /etc/apt/sources.list.d/github-cli.list \
    && apt-get update && apt-get install -y --no-install-recommends \
      clang-22 \
      lld-22 \
      llvm-22 \
      gh \
    && rm -rf /var/lib/apt/lists/*

# 2. Pinned Xtensa ESP-ELF toolchain (SHA-256 verified)
RUN mkdir -p /opt \
    && curl -fsSL --retry 4 \
         "https://github.com/espressif/crosstool-NG/releases/download/${XTENSA_RELEASE}/${XTENSA_ARCHIVE}" \
         -o "/tmp/${XTENSA_ARCHIVE}" \
    && echo "${XTENSA_SHA256}  /tmp/${XTENSA_ARCHIVE}" | sha256sum -c - \
    && tar -xJf "/tmp/${XTENSA_ARCHIVE}" -C /opt \
    && rm -f "/tmp/${XTENSA_ARCHIVE}" \
    && test -x /opt/xtensa-esp-elf/bin/xtensa-esp32s3-elf-gcc \
    && test -x /opt/xtensa-esp-elf/bin/xtensa-esp32-elf-gcc

# 3. Python tooling venv (esptool + cryptography + zopfli)
RUN python3 -m venv /opt/venv-ci \
    && /opt/venv-ci/bin/pip install --no-cache-dir \
         "esptool==${ESPTOOL_VERSION}" \
         "cryptography>=43,<45" \
         "zopfli>=0.2.3"

# Allow git inside GitHub Actions mounted workspace
RUN git config --system --add safe.directory '*'

ENV LLVM_BIN=/usr/lib/llvm-22/bin
ENV XTENSA_BIN=/opt/xtensa-esp-elf/bin
ENV PATH="/opt/venv-ci/bin:/opt/xtensa-esp-elf/bin:/usr/lib/llvm-22/bin:${PATH}"

# Smoke-check all required tools at image build time
RUN clang --version | head -n 1 \
    && ld.lld --version | head -n 1 \
    && xtensa-esp32s3-elf-gcc --version | head -n 1 \
    && (esptool version || esptool.py version) \
    && qemu-arm-static --version | head -n 1 \
    && qemu-riscv32-static --version | head -n 1 \
    && qemu-xtensa-static --version | head -n 1 \
    && gh --version | head -n 1 \
    && python3 -c "import cryptography, zopfli; print('python deps OK')"
