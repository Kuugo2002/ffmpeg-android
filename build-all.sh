#!/bin/bash
set -e

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"
export ANDROID_NDK_ROOT="${ANDROID_NDK_ROOT:-/home/kuugo/tools/android-ndk-r30}"
export ARCH=aarch64 FFMPEG_NONFREE=1
unset FFMPEG_STATIC LATEST_GIT
source "$ROOT_DIR/scripts/download_sources.sh"

# Keep each build's objects and installed libraries isolated, but reuse downloads.
build_variant() (
    local type="$1"
    shift
    local package missing=""
    for package in "$@"; do
        if [[ ! -s "$package" ]]; then
            missing="$package"
            break
        fi
    done
    if [[ -z $missing ]]; then
        echo "[API $API_LEVEL] 跳过 $type，已有生成包"
        return
    fi

    echo "[API $API_LEVEL] 构建 $type，缺少 $missing 或文件为空"
    if (( dry_run )); then
        return
    fi

    mkdir -p "$ROOT_DIR/build/android"
    FFMPEG_BUILD_DIR=$(mktemp -d "$ROOT_DIR/build/android/batch.XXXXXXXX")
    export FFMPEG_BUILD_DIR
    trap 'rm -rf -- "$FFMPEG_BUILD_DIR"' EXIT
    if [[ $type == Static ]]; then
        export FFMPEG_STATIC=1
    fi
    ./build.sh
)

dry_run=0
case "${1:-}" in
    --dry-run) dry_run=1 ;;
    "") ;;
    *) echo "用法: $0 [--dry-run]" >&2; exit 2 ;;
esac

export API_LEVEL
for API_LEVEL in {29..37}; do
    base="module/${FFMPEG_VERSION}-nonfree-api${API_LEVEL}"
    build_variant Static "${base}-Static-android-arm64-v8a.zip"
    build_variant Dynamic "${base}-Dynamic-android-arm64-v8a.zip" \
        "module/termux-${FFMPEG_VERSION}-nonfree-api${API_LEVEL}-arm64-v8a.deb"
done
