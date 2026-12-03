#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RESOURCES_DIR="$SCRIPT_DIR/Resources"

# Pinned Martin Riedl FFmpeg 9.1 release archives: architecture URL SHA-256
SOURCES="\
x86_64 https://ffmpeg.martin-riedl.de/download/macos/amd64/1795212433_9.1/ffmpeg.zip 35b3d82cccc2c1d644d49d15f5e57eb913a08ef68f798042c90eecec62c51f1e
arm64 https://ffmpeg.martin-riedl.de/download/macos/arm64/1795207104_9.1/ffmpeg.zip 1f66e9a690a7f1c9e60b012379f8869c11818d1797f45b21dbb2f2564ba61ae1"

if [ "$#" -gt 1 ]; then
    echo "Usage: $0 [x86_64|arm64|all]" >&2
    exit 1
fi

case "${1:-all}" in
    all) ARCHITECTURES="x86_64 arm64" ;;
    x86_64|arm64) ARCHITECTURES="$1" ;;
    *)
        echo "Usage: $0 [x86_64|arm64|all]" >&2
        exit 1
        ;;
esac

mkdir -p "$RESOURCES_DIR"
TMP_DIR="$(mktemp -d "$RESOURCES_DIR/.ffmpeg_tmp.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

is_binary_valid() {
    local binary_path="$1"
    local expected_arch="$2"
    [ -x "$binary_path" ] || return 1
    file -b "$binary_path" | grep -q "Mach-O.*$expected_arch"
}

for arch in $ARCHITECTURES; do
    source_line="$(awk -v arch="$arch" '$1 == arch { print $0 }' <<< "$SOURCES")"
    if [ -z "$source_line" ]; then
        echo "No pinned FFmpeg source for $arch" >&2
        exit 1
    fi
    read -r source_arch url checksum <<< "$source_line"
    output="$RESOURCES_DIR/ffmpeg-$arch"
    source_tag="$RESOURCES_DIR/.ffmpeg_source_$arch"

    if [ -f "$source_tag" ] \
        && [ "$(cat "$source_tag")" = "$source_line" ] \
        && is_binary_valid "$output" "$arch"
    then
        echo "FFmpeg for $arch already present and up to date. Skipping download."
        continue
    fi

    archive="$TMP_DIR/ffmpeg-$arch.zip"
    extract_dir="$TMP_DIR/$arch"
    mkdir -p "$extract_dir"
    echo "Downloading pinned FFmpeg for $arch from Martin Riedl..."
    curl --fail --location --silent --show-error \
        --retry 3 --retry-max-time 180 --connect-timeout 30 --max-time 300 \
        "$url" -o "$archive"
    printf '%s  %s\n' "$checksum" "$archive" | shasum -a 256 -c -
    unzip -q "$archive" -d "$extract_dir"
    binary="$extract_dir/ffmpeg"
    if [ ! -f "$binary" ]; then
        echo "FFmpeg binary missing from $arch archive" >&2
        exit 1
    fi
    chmod +x "$binary"
    if ! is_binary_valid "$binary" "$arch"; then
        echo "FFmpeg binary has incorrect architecture (expected $arch)" >&2
        exit 1
    fi

    # Validate before replacing an existing binary or recording the new source.
    mv "$binary" "$output"
    printf '%s\n' "$source_line" > "$source_tag"
    echo "FFmpeg for $arch ready: $output"
done
