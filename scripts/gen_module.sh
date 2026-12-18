#!/bin/bash
OUTPUT_DIR="$ROOT_DIR/module"
mkdir -p "$OUTPUT_DIR"
# The caller runs packaging in a subshell. Clean only this build's staging area.
BASE_DIR=$(mktemp -d "$BUILD_DIR/package.XXXXXXXX")
trap 'rm -rf -- "$BASE_DIR"' EXIT
cd "$BASE_DIR" || exit 1
CHANGELOG="$BASE_DIR/changelog.md"
printf '# Build Changelog\n\n' > "$CHANGELOG"
COMMIT_SUFFIX=""
FFMPEG_V="${FFMPEG_VERSION#ffmpeg-}"
if [ -n "$LATEST_GIT" ]; then
    FFMPEG_COMMIT=$(git -C "$FFMPEG_SOURCE_DIR" rev-parse HEAD)
    COMMIT_SUFFIX="-${FFMPEG_COMMIT:0:7}"
    FFMPEG_V="${FFMPEG_V}-git${COMMIT_SUFFIX}"
    printf '%s\n' "$FFMPEG_COMMIT" > "$BASE_DIR/ffmpeg_commit.txt"
    git -C "$FFMPEG_SOURCE_DIR" log -1 --pretty=format:"**Commit:** %H%n**Author:** %an <%ae>%n**Date:** %ad%n%n%s%n%n%b" >> "$CHANGELOG"
else
    printf 'FFmpeg %s\n\nSource: %s\n' "$FFMPEG_V" "$FFMPEG_URL" >> "$CHANGELOG"
fi
PACKAGE_VERSION="$FFMPEG_VERSION$COMMIT_SUFFIX"
if [ -n "$FFMPEG_NONFREE" ]; then
    FFMPEG_V="$FFMPEG_V-nonfree"
    PACKAGE_VERSION="$PACKAGE_VERSION-nonfree"
fi


if [ -n "$FFMPEG_STATIC" ]; then
	type="Static"
else
	type="Dynamic"
fi

UPDATE_JSON=${ROOT_DIR}/updateJsons/${ARCH}/${type}/updateJson
UPDATE_URL=https://raw.githubusercontent.com/KaluaBilla/ffmpeg-android/main/updateJsons/${ARCH}/${type}/updateJson

current_vcode=$(jq -r '.versionCode' "$UPDATE_JSON")

vcode=$((current_vcode + 1))

cd "${BASE_DIR}"

cat >module.prop <<EOF
id=FFmpeg
name=FFmpeg
version=${FFMPEG_V}
versionCode=${vcode}
author=rhythmcache.t.me
description=FFmpeg for android | ${type}
updateJson=${UPDATE_URL}
EOF

cat >customize.sh <<EOF
FFMPEG_ARCH="${ANDROID_ABI}"
type="${type}"
API="${API_LEVEL}"

[ "\${type}" = "Dynamic" ] && [ "\$(getprop ro.build.version.sdk)" -lt "\${API}" ] && ui_print "- WARNING: API Mismatch, Expected >= \${API}, is \$(getprop ro.build.version.sdk)"


ARCH=\$(getprop ro.product.cpu.abi)

if [ "\${FFMPEG_ARCH}" != "\${ARCH}" ]; then
    ui_print "- Device ABI is '\${ARCH}', Expected '\${FFMPEG_ARCH}'"
	ui_print "- aborting..."
    abort
fi

SYSTEM_DIR="\$MODPATH/system"
mkdir -p "\$SYSTEM_DIR"
cd "\$SYSTEM_DIR" || exit 1

ui_print "- Extracting FFmpeg"
tar -xf "../ffmpeg.tar.xz"
chmod 755 bin/*
if [ -d ffmpeg-runtime ]; then
    chmod 755 ffmpeg-runtime/ffmpeg ffmpeg-runtime/ffprobe
fi

if [ "\$type" = "Dynamic" ]; then
    ui_print "- Dynamic libraries detected for \$ARCH"

    if echo "\$ARCH" | grep -q "64"; then
        libdir="lib64"
    else
        libdir="lib"
    fi

    mkdir -p "\$SYSTEM_DIR/\$libdir"

    if [ -f "/system/\$libdir/libOpenCL.so" ]; then
        cp -a "/system/\$libdir/libOpenCL.so" "\$SYSTEM_DIR/\$libdir/"
        ui_print "- Copied libOpenCL.so from /system/\$libdir"
    elif [ -f "/system/vendor/\$libdir/libOpenCL.so" ]; then
        cp -a "/system/vendor/\$libdir/libOpenCL.so" "\$SYSTEM_DIR/\$libdir/"
        ui_print "- Copied libOpenCL.so from /system/vendor/\$libdir"
    else
        ui_print "- libOpenCL.so not found in standard paths, searching /system..."
        found=\$(find -L /system -iname "libOpenCL.so" | grep "\$libdir" | head -n 1)
        if [ -n "\$found" ]; then
            cp -a "\$found" "\$SYSTEM_DIR/\$libdir/"
            ui_print "- Copied libOpenCL.so from \$found"
        else
            ui_print "- WARNING: libOpenCL.so not found for \$libdir!"
        fi
    fi

    set_perm_recursive "\$SYSTEM_DIR" 0 0 0755 0644
    chmod 755 "\$SYSTEM_DIR/bin"/*
    export LD_LIBRARY_PATH="\$SYSTEM_DIR/\$libdir:\$LD_LIBRARY_PATH"


    ui_print "- Testing..."
    for bin in "\$SYSTEM_DIR/bin/ffmpeg" "\$SYSTEM_DIR/bin/ffprobe"; do
        if [ -x "\$bin" ]; then
            "\$bin" -version >/dev/null 2>&1
            if [ \$? -eq 0 ]; then
                ui_print "  \$bin works!"
            else
                ui_print "- WARNING: \$bin failed to run!"
            fi
        else
            ui_print "- WARNING: \$bin not executable!"
            abort "Aborting Installation: Your Device Might Not be Supported"
        fi
    done
fi


rm -f "\${MODPATH}/ffmpeg.tar.xz"
EOF

chmod +x customize.sh

mkdir -p "${BASE_DIR}/META-INF/com/google/android"
cd "${BASE_DIR}/META-INF/com/google/android" || exit 1

cat >update-binary <<'EOF'
#!/sbin/sh
umask 022
ui_print() { echo "$1"; }
require_new_magisk() {
  ui_print "*******************************"
  ui_print " Please install Magisk v20.4+! "
  ui_print "*******************************"
  exit 1
}
OUTFD=$2
ZIPFILE=$3
mount /data 2>/dev/null
[ -f /data/adb/magisk/util_functions.sh ] || require_new_magisk
. /data/adb/magisk/util_functions.sh
[ $MAGISK_VER_CODE -lt 20400 ] && require_new_magisk
install_module
exit 0
EOF

cat >updater-script <<EOF
#MAGISK
EOF

cd "$BASE_DIR" || exit 1
mkdir -p bin

for file in "$PREFIX/bin/ffmpeg" "$PREFIX/bin/ffprobe"; do
	cp "$file" bin/
done

libdir=""
[ "$ARCH" = "armv7" ] && CLANG_TRIPLE=arm-linux-androideabi
libcpp="${ANDROID_NDK_ROOT}/toolchains/llvm/prebuilt/${HOST_OS}-x86_64/sysroot/usr/lib/${CLANG_TRIPLE}/libc++_shared.so"
package_runtime "$BASE_DIR"
if [ -z "$FFMPEG_STATIC" ]; then
    libdir=lib
    [[ "$ARCH" != *64 ]] || libdir=lib64
    mkdir -p "$libdir"
    cp "$libcpp" "$libdir/"
    ffmpeg_libs=(libavdevice.so libavfilter.so libavformat.so libavcodec.so libswresample.so libswscale.so libavutil.so libOpenCL.so)
	for lib in "${ffmpeg_libs[@]}"; do
		src="$PREFIX/lib/$lib"
		if [ -f "$src" ]; then
			cp -a "$src" "$libdir/"
			$STRIP "$libdir"/*
			echo "- Copied $lib"
		else
			echo "- WARNING: $lib not found at $src"
		fi
	done
	cp -a "$PREFIX/lib/frei0r-1" "$PREFIX/lib/lv2" "$PREFIX/lib/ladspa" "$libdir/"
fi

payload=(bin/ffmpeg bin/ffprobe share/java)
if with_runtime; then
    payload+=(bin/ffmpeg-runtime bin/ffprobe-runtime ffmpeg-runtime)
fi
[ -z "$libdir" ] || payload+=("$libdir")
tar -caf ffmpeg.tar.xz "${payload[@]}"

FINAL_ZIP="${PACKAGE_VERSION}-api${API_LEVEL}-${type}-android-${ANDROID_ABI}.zip"

[ -n "$LATEST_GIT" ] && extra=ffmpeg_commit.txt

cp "$FFMPEG_SOURCE_DIR/COPYING.GPLv3" ./LICENSE

if [ -n "$extra" ]; then
    zip -r "${FINAL_ZIP}" META-INF ffmpeg.tar.xz customize.sh module.prop changelog.md LICENSE "$extra"
else
    zip -r "${FINAL_ZIP}" META-INF ffmpeg.tar.xz customize.sh module.prop changelog.md LICENSE
fi

if [ -z "$FFMPEG_STATIC" ]; then
    FINAL_DEB="termux-ffmpeg-${FFMPEG_V}-api${API_LEVEL}-${ANDROID_ABI}.deb"
    (source "$ROOT_DIR/scripts/termux_package.sh")
fi

mv -f "$FINAL_ZIP" "$OUTPUT_DIR/"
printf 'Magisk module: %s/%s\n' "$OUTPUT_DIR" "$FINAL_ZIP"
if [ -z "$FFMPEG_STATIC" ]; then
    mv -f "$FINAL_DEB" "$OUTPUT_DIR/"
    printf 'Termux package: %s/%s\n' "$OUTPUT_DIR" "$FINAL_DEB"
fi
