#!/bin/bash

set -e

ARCH="${1:-$ARCH}"
API_LEVEL="${2:-$API_LEVEL}"
API_LEVEL="${API_LEVEL:-29}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

VALID_ARCHES="aarch64 armv7 x86 x86_64 riscv64"

if [[ -z "$ARCH" || ! " $VALID_ARCHES " =~ $ARCH ]]; then
	echo "Usage: $0 <aarch64|armv7|x86|x86_64|riscv64> [API_LEVEL]"
	echo "Default API_LEVEL: 29"
	exit 1
fi

if [[ "$API_LEVEL" -gt 37 ]]; then
	echo "ERROR: API_LEVEL greater than 37 is not supported (got $API_LEVEL)"
	exit 1
fi

if [[ -z "$ANDROID_NDK_ROOT" ]]; then
	echo "ERROR: ANDROID_NDK_ROOT environment variable is not set"
	exit 1
fi

if [[ ! -d "$ANDROID_NDK_ROOT" ]]; then
	echo "ERROR: ANDROID_NDK_ROOT directory does not exist: $ANDROID_NDK_ROOT"
	exit 1
fi

if [[ "$ARCH" == "riscv64" && "$API_LEVEL" -lt 35 ]]; then
	export API_LEVEL=35
fi

case "$(uname -s)" in
Linux) HOST_OS=linux ;;
Darwin) HOST_OS=darwin ;;
CYGWIN* | MINGW* | MSYS*) HOST_OS=windows ;;
*)
	echo "ERROR: Unsupported host OS: $(uname -s)"
	exit 1
	;;
esac

case "$ARCH" in
aarch64)
	HOST=aarch64-linux-android
	ANDROID_ABI=arm64-v8a
	CLANG_TRIPLE=aarch64-linux-android
	RUST_TARGET=aarch64-linux-android
	;;
armv7)
	HOST=arm-linux-androideabi
	ANDROID_ABI=armeabi-v7a
	CLANG_TRIPLE=armv7a-linux-androideabi
	RUST_TARGET=armv7-linux-androideabi
	;;
x86)
	HOST=i686-linux-android
	ANDROID_ABI=x86
	CLANG_TRIPLE=i686-linux-android
	RUST_TARGET=i686-linux-android
	;;
x86_64)
	HOST=x86_64-linux-android
	ANDROID_ABI=x86_64
	CLANG_TRIPLE=x86_64-linux-android
	RUST_TARGET=x86_64-linux-android
	;;
riscv64)
	HOST=riscv64-linux-android
	ANDROID_ABI=riscv64
	CLANG_TRIPLE=riscv64-linux-android
	RUST_TARGET=riscv64-linux-android
	;;
*)
	echo "Unsupported architecture: $ARCH"
	exit 1
	;;
esac

source "${ROOT_DIR}/scripts/check_cmds.sh"

TOOLCHAIN_ROOT="$ANDROID_NDK_ROOT/toolchains/llvm/prebuilt/$HOST_OS-x86_64"

export CC="${TOOLCHAIN_ROOT}/bin/${CLANG_TRIPLE}${API_LEVEL}-clang"
export CXX="${TOOLCHAIN_ROOT}/bin/${CLANG_TRIPLE}${API_LEVEL}-clang++"
export AR="${TOOLCHAIN_ROOT}/bin/llvm-ar"
export RANLIB="${TOOLCHAIN_ROOT}/bin/llvm-ranlib"
export STRIP="${TOOLCHAIN_ROOT}/bin/llvm-strip"
export NM="${TOOLCHAIN_ROOT}/bin/llvm-nm"
export STRINGS="${TOOLCHAIN_ROOT}/bin/llvm-strings"
export OBJDUMP="${TOOLCHAIN_ROOT}/bin/llvm-objdump"
export OBJCOPY="${TOOLCHAIN_ROOT}/bin/llvm-objcopy"

case "$ARCH" in
x86 | x86_64)
	if command -v nasm >/dev/null 2>&1; then
		export AS=nasm
	else
		export AS="$CC"
	fi
	;;
aarch64 | armv7)
	export AS="$CC"
	;;
*)
	echo "Warning: Unknown architecture for assembler setup: $ARCH"
	export AS="$CC"
	;;
esac

resolve_absolute_path() {
	local tool_name="$1"
	local abs_path

	if [[ "$tool_name" = /* ]]; then
		abs_path="$tool_name"
	else
		abs_path=$(which "$tool_name" 2>/dev/null)
	fi

	if [ -z "$abs_path" ] || [ ! -f "$abs_path" ]; then
		echo "ERROR: Tool '$tool_name' not found" >&2
		exit 1
	fi
	echo "$abs_path"
}

CC_ABS=$(resolve_absolute_path "$CC")
CXX_ABS=$(resolve_absolute_path "$CXX")
AR_ABS=$(resolve_absolute_path "$AR")
RANLIB_ABS=$(resolve_absolute_path "$RANLIB")
STRIP_ABS=$(resolve_absolute_path "$STRIP")
NM_ABS=$(resolve_absolute_path "$NM")

BUILD_DIR="${FFMPEG_BUILD_DIR:-$ROOT_DIR/build/android/$ARCH}"
PREFIX="$BUILD_DIR/prefix"

mkdir -p "$BUILD_DIR" "$PREFIX"
mkdir -p "$PREFIX/lib/pkgconfig"
mkdir -p "$PREFIX/lib64/pkgconfig"

export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig:$PREFIX/lib64/pkgconfig:$PREFIX/share/pkgconfig"
export PKG_CONFIG_LIBDIR="$PKG_CONFIG_PATH"
export PKG_CONFIG_ALLOW_CROSS=1

export PATH=$ANDROID_NDK_ROOT/toolchains/llvm/prebuilt/linux-x86_64/bin:$PATH

SIZE_CFLAGS="-O3 -ffunction-sections -fdata-sections"
SIZE_CXXFLAGS="-O3 -ffunction-sections -fdata-sections"
SIZE_LDFLAGS="-Wl,--gc-sections"

MATH_FLAGS="-fno-math-errno -fno-trapping-math -fassociative-math"
PERF_FLAGS="$MATH_FLAGS -funroll-loops -fomit-frame-pointer"

ANDROID_FLAGS="-fvisibility=default -fPIC"

export CFLAGS="-I${PREFIX}/include $SIZE_CFLAGS $PERF_FLAGS $ANDROID_FLAGS -DNDEBUG"
export CXXFLAGS="-I${PREFIX}/include $SIZE_CXXFLAGS $PERF_FLAGS $ANDROID_FLAGS -DNDEBUG"
export CPPFLAGS="-I${PREFIX}/include -DNDEBUG -fPIC"
export LDFLAGS="-L${PREFIX}/lib -L${PREFIX}/lib64 $SIZE_LDFLAGS -fPIC"

export SYSROOT="$TOOLCHAIN_ROOT/sysroot"



COMMON_AUTOTOOLS_FLAGS=(
	"--prefix=$PREFIX"
	"--host=$HOST"
	"--enable-static"
	"--disable-shared"
)


set_autotools_env() {
	export CC="$CC_ABS"
	export CXX="$CXX_ABS"
	export AR="$AR_ABS"
	export RANLIB="$RANLIB_ABS"
	export STRIP="$STRIP_ABS"
	export CFLAGS="$CFLAGS"
	export CXXFLAGS="$CXXFLAGS"
	export LDFLAGS="$LDFLAGS"
	export CPPFLAGS="-I$PREFIX/include"
	export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
}


autotools_build() {
	local project_name="$1"
	local build_dir="$2"
	shift 2
	
	echo "[+] Building $project_name for $ARCH..."
	cd "$build_dir" || exit 1
	
	(make clean && make distclean) || true
	
	set_autotools_env
	
	./configure "${COMMON_AUTOTOOLS_FLAGS[@]}" "$@"
	make -j"$(nproc)"
	make install
	
	echo "✔ $project_name built successfully"
}


autotools_build_autoreconf() {
	local project_name="$1"
	local build_dir="$2"
	shift 2
	
	echo "[+] Building $project_name for $ARCH..."
	cd "$build_dir" || exit 1
	
	(make clean && make distclean) || true
	autoreconf -fi
	
	set_autotools_env
	
	./configure "${COMMON_AUTOTOOLS_FLAGS[@]}" "$@"
	make -j"$(nproc)"
	make install
	
	echo "✔ $project_name built successfully"
}


make_build() {
	local project_name="$1"
	local build_dir="$2"
	local make_target="${3:-all}"
	local install_target="${4:-install}"
	shift 4
	
	echo "[+] Building $project_name for $ARCH..."
	cd "$build_dir" || exit 1
	
	make clean || true
	
	make -j"$(nproc)" "$make_target" \
		CC="$CC_ABS" \
		AR="$AR_ABS" \
		RANLIB="$RANLIB_ABS" \
		STRIP="$STRIP_ABS" \
		CFLAGS="$CFLAGS" \
		LDFLAGS="$LDFLAGS" \
		PREFIX="$PREFIX" \
		"$@"
	
	make "$install_target" PREFIX="$PREFIX"
	
	echo "✔ $project_name built successfully"
}

generate_pkgconfig() {
	local name="$1"
	local description="$2"
	local version="$3"
	local libs="$4"
	local cflags="${5:--I\${includedir}}"
	local requires="${6:-}"
	local libs_private="${7:-}"
	
	local pc_dir="$PREFIX/lib/pkgconfig"
	local pc_file="$pc_dir/${name}.pc"
	
	[ -f "$pc_file" ] && return 0
	
	mkdir -p "$pc_dir"
	cat >"$pc_file" <<EOF
prefix=$PREFIX
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: $name
Description: $description
Version: $version
${requires:+Requires: $requires}
Libs: -L\${libdir} $libs
${libs_private:+Libs.private: $libs_private}
Cflags: $cflags
EOF
}


get_asm_flags() {
	case "$ARCH" in
		x86|riscv64) echo "--disable-asm" ;;
		*) echo "" ;;
	esac
}

get_host_override() {
	case "$ARCH" in
		riscv64) echo "riscv64-unknown-linux-gnu" ;;
		*) echo "$HOST" ;;
	esac
}

COMMON_CMAKE_FLAGS=(
	"-DCMAKE_TOOLCHAIN_FILE=$ANDROID_NDK_ROOT/build/cmake/android.toolchain.cmake"
	"-DANDROID_ABI=$ANDROID_ABI"
	"-DANDROID_PLATFORM=android-$API_LEVEL"
	"-DANDROID_NDK=$ANDROID_NDK_ROOT"
	"-DCMAKE_BUILD_TYPE=Release"
	"-DCMAKE_INSTALL_PREFIX=$PREFIX"
	"-DCMAKE_C_COMPILER=$CC_ABS"
	"-DCMAKE_CXX_COMPILER=$CXX_ABS"
	"-DCMAKE_C_FLAGS=$CFLAGS -I$PREFIX/include"
	"-DCMAKE_CXX_FLAGS=$CXXFLAGS -I$PREFIX/include"
	"-DCMAKE_EXE_LINKER_FLAGS=$LDFLAGS -L$PREFIX/lib"
	"-DCMAKE_AR=$AR_ABS"
	"-DCMAKE_RANLIB=$RANLIB_ABS"
	"-DCMAKE_STRIP=$STRIP_ABS"
	"-DCMAKE_FIND_ROOT_PATH=$SYSROOT;$PREFIX"
	"-DCMAKE_SYSROOT=$SYSROOT"
	"-DCMAKE_POSITION_INDEPENDENT_CODE=ON"
)

MINIMAL_CMAKE_FLAGS=(
	"-DCMAKE_BUILD_TYPE=Release"
	"-DCMAKE_INSTALL_PREFIX=$PREFIX"
	"-DCMAKE_C_COMPILER=$CC_ABS"
	"-DCMAKE_CXX_COMPILER=$CXX_ABS"
	"-DCMAKE_AR=$AR_ABS"
	"-DCMAKE_RANLIB=$RANLIB_ABS"
	"-DCMAKE_STRIP=$STRIP_ABS"
	"-DCMAKE_C_FLAGS=$CFLAGS"
	"-DCMAKE_CXX_FLAGS=$CXXFLAGS"
	"-DCMAKE_EXE_LINKER_FLAGS=$LDFLAGS"
)


cmake_build() {
	local project_name="$1"
	local build_dir="$2"
	local use_common_flags="${3:-true}"  # default to common flags
	shift 3
	
	echo "[+] Building $project_name for $ARCH..."
	cd "$build_dir" || exit 1
	
	rm -rf build && mkdir build && cd build
	
	local cmake_flags=()
	if [ "$use_common_flags" = "true" ]; then
		cmake_flags=("${COMMON_CMAKE_FLAGS[@]}")
	else
		cmake_flags=("${MINIMAL_CMAKE_FLAGS[@]}")
	fi
	
	cmake .. -G Ninja "${cmake_flags[@]}" "$@"
	ninja -j"$(nproc)"
	ninja install
	
	echo "✓ $project_name built successfully"
}

cmake_ninja_build() {
	cmake_build "$@"
}

get_simd_flags() {
	case "$ARCH" in
		x86|x86_64|i686)
			echo "-DENABLE_SIMD=ON"
			;;
		*)
			echo "-DENABLE_SIMD=OFF"
			;;
	esac
}

CROSS_FILE_TEMPLATE="$BUILD_DIR/.meson-cross-template"
DOWNLOADER_SCRIPT="${ROOT_DIR}/scripts/download_sources.sh"
BUILD_FUNCTIONS="${ROOT_DIR}/scripts/build_functions.sh"
FFMPEG_BUILDER="${ROOT_DIR}/scripts/ffmpeg.sh"

for script in "$DOWNLOADER_SCRIPT" "$BUILD_FUNCTIONS" "$FFMPEG_BUILDER"; do
	if [ -f "$script" ]; then
		source "$script"
	else
		echo "Warning: Script not found: $script (skipping)"
	fi
done

sanitize_flags() {
    local flags="$1"
    echo "$flags" | xargs -n1 | sed "/^$/d; s/.*/'&'/" | paste -sd, -
}

create_meson_cross_file() {
    local output_file="$1"
    local system="${2:-android}"  # default to android
    
    local S_CFLAGS=$(sanitize_flags "$CFLAGS")
    local S_CXXFLAGS=$(sanitize_flags "$CXXFLAGS") 
    local S_LDFLAGS=$(sanitize_flags "$LDFLAGS")
    
    cat >"$output_file" <<EOF
[binaries]
java = 'javac'
c = '$CC_ABS'
cpp = '$CXX_ABS'
ar = '$AR_ABS'
nm = '$NM_ABS'
strip = '$STRIP_ABS'
pkg-config = 'pkg-config'
ranlib = '$RANLIB_ABS'

[built-in options]
c_args = [${S_CFLAGS}]
cpp_args = [${S_CXXFLAGS}]
c_link_args = [${S_LDFLAGS}]
cpp_link_args = [${S_LDFLAGS}]

[host_machine]
system = '${system}'
cpu_family = '${ARCH}'
cpu = '${ARCH}'
endian = 'little'
EOF
}

meson_build() {
    local project_name="$1"
    local build_dir="$2"
    local cross_file="$3"
    shift 3  # remove first 3 args rest are meson options
    
    echo "[+] Building $project_name for $ARCH..."
    cd "$build_dir" || exit 1
    
    rm -rf build && mkdir build
    
    meson setup build . \
        --cross-file="$cross_file" \
        --prefix="$PREFIX" \
        --buildtype=release \
        --default-library=static \
        "$@"
        
    ninja -C build -j"$(nproc)"
    ninja -C build install
    
    echo "✔ $project_name built successfully"
}

init_cross_files() {
    create_meson_cross_file "$CROSS_FILE_TEMPLATE" "android"
    create_meson_cross_file "$CROSS_FILE_TEMPLATE.linux" "linux"
}

cleanup_pcfiles() {
	find "$PREFIX" -iname "*.pc" -exec sed -i 's/\s*-lpthread\s*/ /g' {} +
	find "$PREFIX" -iname "*.pc" -exec sed -i 's/\s*-l-pthread\b\s*/ /g' {} +
	find "$PREFIX" -iname "*.pc" -exec sed -i 's/\s*-lrt\b\s*/ /g' {} +
	find "$PREFIX" -iname "*.pc" -exec sed -i 's/\s*-llog\b\s*/ /g' {} +
	f="$PREFIX/lib/pkgconfig/x265.pc"
	grep -q -- '-l-l:libunwind.a' "$f" && sed -i.bak 's/-l-l:libunwind.a/-lunwind/g' "$f"
	find "$PREFIX" -iname "*.so" -delete
}

download_sources
prepare_sources
apply_extra_setup
init_cross_files

### Compression / crypto
build_zlib
build_lzo
build_lz4
build_snappy
build_bzip2
build_liblzma
build_zstd
build_brotli
build_libklvanc
build_openssl
cmake_build nghttp2 "$BUILD_DIR/nghttp2" true \
    -DENABLE_LIB_ONLY=ON -DBUILD_SHARED_LIBS=OFF -DBUILD_STATIC_LIBS=ON -DBUILD_TESTING=OFF
build_quic
autotools_build GMP "$BUILD_DIR/gmp" --with-pic --disable-assembly CC_FOR_BUILD="$HOST_CC"
meson_build libpsl "$BUILD_DIR/libpsl" "$CROSS_FILE_TEMPLATE" \
    -Druntime=no -Dbuiltin=true -Dtests=false -Ddocs=false \
    -Dpsl_file="$BUILD_DIR/list/public_suffix_list.dat"
build_libcurl
cmake_build libsmb2 "$BUILD_DIR/libsmb2" true \
    -DBUILD_SHARED_LIBS=OFF -DENABLE_UTILS=OFF -DENABLE_LIBKRB5=OFF -DENABLE_GSSAPI=OFF \
    -DENABLE_LIBDCERPC=OFF -DENABLE_LIBQUIC=OFF -DENABLE_RDMA=OFF

### Terminal / text
build_ncurses
build_libcaca

### Parsing / XML
build_libxml2
build_libexpat
build_pcre2

### Subtitles / text rendering
build_iconv
build_fribidi

### Graphics stack
build_libffi
build_libpng
build_freetype
build_harfbuzz
build_fontconfig
build_glib
build_dav1d
(cd "$BUILD_DIR/libunibreak" && bash ./bootstrap)
autotools_build libunibreak "$BUILD_DIR/libunibreak" --with-pic
build_libass
build_aribb24
build_libaribcaption
build_pixman
build_cairo

if [ "$ARCH" != "riscv64" ]; then
    build_pango
    build_librsvg_c
	build_xavs2

fi
### Audio codecs
build_libgsm
build_lame
build_twolame
build_opus
build_shine
build_ogg
build_vorbis
build_speex
build_libvo_amrwbenc
build_opencore_amr
build_libilbc
build_libcodec2_native
build_libcodec2
build_libbs2b
build_libgme
build_flite
build_libmodplug
build_liblc3

### Video codecs
if [ "$ARCH" != riscv64 ]; then
    build_rav1e
    if [ -n "$FFMPEG_STATIC" ]; then
        # NDK r30 libc.a also defines the Rust exception personality.
        for archive in "$PREFIX/lib/librav1e.a" "$PREFIX/lib/librsvg_2.a"; do
            "$OBJCOPY" --weaken-symbol=rust_eh_personality "$archive"
        done
    fi
fi
build_x264
meson_build OpenH264 "$BUILD_DIR/openh264" "$CROSS_FILE_TEMPLATE" -Dtests=disabled
build_libvpx
build_xavs
build_davs2
build_libsrt
build_openjpeg
build_x265
build_aom
build_svtav1
build_uavs3d
build_xvidcore
build_kvazaar
build_vvenc
if [ "$ARCH" = armv7 ]; then
    # The upstream NEON files require AArch64 intrinsics. Use the portable MAIN profile.
    sed -i 's/SYSTEM_PROCESSOR MATCHES "\^(arm|aarch)"/SYSTEM_PROCESSOR MATCHES "^(arm64|aarch64)"/' \
        "$BUILD_DIR/xeve/CMakeLists.txt" "$BUILD_DIR/xevd/CMakeLists.txt"
fi
build_xeve
build_xevd

### Media formats / misc video
build_udfread
build_bluray
meson_build libdvdcss "$BUILD_DIR/libdvdcss" "$CROSS_FILE_TEMPLATE" -Denable_docs=false -Denable_examples=false
meson_build libdvdread "$BUILD_DIR/libdvdread" "$CROSS_FILE_TEMPLATE" -Denable_docs=false -Dlibdvdcss=enabled
meson_build libdvdnav "$BUILD_DIR/libdvdnav" "$CROSS_FILE_TEMPLATE" -Denable_docs=false -Denable_examples=false
build_rtmp
build_libtheora
build_vmaf
build_libzimg
build_libmysofa
build_vidstab
build_soxr
build_fftw
build_rubberband
[ "$ARCH" != "x86" ] && build_zvbi
build_openmpt
build_libzmq
build_librist
build_vapoursynth

### Image / color management
build_lcms
build_libwebp
build_astcenc
cmake_build "SVT JPEG XS" "$BUILD_DIR/svt-jpeg-xs" true \
    -DBUILD_SHARED_LIBS=OFF -DBUILD_APPS=OFF -DJPEGXS_LTO=OFF
sed -i '/^Libs.private:/ s/ -lpthread\b//g' "$PREFIX/lib/pkgconfig/SvtJpegxs.pc"

### Utilities & extras
build_lensfun
build_highway
build_libjxl
build_libssh
build_libqrencode
build_quirc
build_chromaprint
build_lcevcdec
build_openapv
build_whisper
build_tesseract
if [ -n "$FFMPEG_NONFREE" ]; then
    cmake_build fdk-aac "$BUILD_DIR/fdk-aac" true -DBUILD_SHARED_LIBS=OFF -DBUILD_PROGRAMS=OFF
    sed -i '/^Libs.private:/ s/$/ -lm/' "$PREFIX/lib/pkgconfig/fdk-xhe-aac.pc"
    cmake_build mpeghdec "$BUILD_DIR/mpeghdec" true \
        -DBUILD_SHARED_LIBS=OFF -Dmpeghdec_BUILD_BINARIES=OFF \
        -Dmpeghdec_BUILD_UIMANAGER=OFF -Dmpeghdec_SYMBOL_PREFIX=ON
fi

### Final cleanup + FFmpeg
cleanup_pcfiles || true

source "$ROOT_DIR/scripts/runtime.sh"
# Both FFmpeg builds use the AviSynth headers. Only the runtime loads its library.
COMPANION=
build_avisynth
if [ -n "$FFMPEG_STATIC" ]; then
    patch_ffmpeg
    build_ffmpeg
fi

if with_runtime; then
    (
        COMPANION="$FFMPEG_STATIC"
        unset FFMPEG_STATIC
        build_runtime_deps
        patch_ffmpeg
        build_ffmpeg
    )
fi

(source "$ROOT_DIR/scripts/gen_module.sh")
echo "Build completed successfully"

