#!/bin/bash

patch_ffmpeg() {
	cd "$FFMPEG_SOURCE_DIR" || exit 1
	if ! grep -q "int ff_dec_init(" fftools/ffmpeg_dec.c; then
		sed -i 's/int dec_init(/int ff_dec_init(/g' fftools/ffmpeg_dec.c
		sed -i 's/int dec_init(/int ff_dec_init(/g' fftools/ffmpeg.h
		sed -i 's/dec_init(/ff_dec_init(/g' fftools/ffmpeg_demux.c
	fi

	LC_FILE="libavfilter/vf_lcevc.c"
	if grep -q "LCEVC_SendDecoderEnhancementData(lcevc->decoder, in->pts, 0, sd->data, sd->size)" "$LC_FILE"; then
		sed -i 's/LCEVC_SendDecoderEnhancementData(lcevc->decoder, in->pts, 0, sd->data, sd->size)/LCEVC_SendDecoderEnhancementData(lcevc->decoder, in->pts, sd->data, sd->size)/' "$LC_FILE"
	fi
	if grep -q "LCEVC_SendDecoderBase(lcevc->decoder, in->pts, 0, picture, -1, in)" "$LC_FILE"; then
		sed -i 's/LCEVC_SendDecoderBase(lcevc->decoder, in->pts, 0, picture, -1, in)/LCEVC_SendDecoderBase(lcevc->decoder, in->pts, picture, 0, in)/' "$LC_FILE"
	fi
	LC_FILE="libavcodec/lcevcdec.c"
	if grep -q "LCEVC_SendDecoderEnhancementData(lcevc->decoder, in->pts, 0, sd->data, sd->size)" "$LC_FILE"; then
		sed -i 's/LCEVC_SendDecoderEnhancementData(lcevc->decoder, in->pts, 0, sd->data, sd->size)/LCEVC_SendDecoderEnhancementData(lcevc->decoder, in->pts, sd->data, sd->size)/' "$LC_FILE"
	fi
	if grep -q "LCEVC_SendDecoderBase(lcevc->decoder, in->pts, 0, picture, -1, NULL)" "$LC_FILE"; then
		sed -i 's/LCEVC_SendDecoderBase(lcevc->decoder, in->pts, 0, picture, -1, NULL)/LCEVC_SendDecoderBase(lcevc->decoder, in->pts, picture, 0, NULL)/' "$LC_FILE"
	fi

	local frei0r_source=libavfilter/vf_frei0r.c
	if [ -z "$FFMPEG_STATIC" ] && ! grep -q '/system/lib64/frei0r-1/' "$frei0r_source"; then
		sed -i '/\/usr\/local\/lib\/frei0r-1\//i\#ifdef __ANDROID__\n        "/data/data/com.termux/files/usr/lib/frei0r-1/",\n#ifdef __LP64__\n        "/system/lib64/frei0r-1/",\n#else\n        "/system/lib/frei0r-1/",\n#endif\n#endif' "$frei0r_source"
	fi

	local ladspa_source=libavfilter/af_ladspa.c
	if [ -z "$FFMPEG_STATIC" ] && ! grep -q '/system/lib64/ladspa' "$ladspa_source"; then
		sed -i '/if (!s->dl_handle)$/N;/try_load("\/usr\/local\/lib\/ladspa"/i\#ifdef __ANDROID__\n        if (!s->dl_handle)\n            s->dl_handle = try_load("/data/data/com.termux/files/usr/lib/ladspa", s->dl_name);\n        if (!s->dl_handle)\n#ifdef __LP64__\n            s->dl_handle = try_load("/system/lib64/ladspa", s->dl_name);\n#else\n            s->dl_handle = try_load("/system/lib/ladspa", s->dl_name);\n#endif\n#endif' "$ladspa_source"
	fi

	# The upstream ASTC probe hardcodes GNU libstdc++; this build supplies the NDK C++ runtime.
	sed -i '/-lastcenc/ s/ -lstdc++//g' configure
	# New astcenc versions read row_stride. Zero also means tightly packed rows.
	sed -i 's/struct astcenc_image img;/struct astcenc_image img = { 0 };/' \
		libavcodec/libastcenc.c libavcodec/libastcdec.c
	if ! grep -q 'require_pkg_config libsmbclient libsmb2' configure; then
		sed -i '/^enabled libsmbclient .*smbc_init/{N;s/.*/enabled libsmbclient      \&\& require_pkg_config libsmbclient libsmb2 "stdint.h smb2\/smb2.h smb2\/libsmb2.h" smb2_init_context/;}' configure
	fi
	if ! cmp -s "$ROOT_DIR/scripts/ffmpeg-smb2.c" libavformat/libsmbclient.c; then
		cp "$ROOT_DIR/scripts/ffmpeg-smb2.c" libavformat/libsmbclient.c
	fi
}

build_ffmpeg() {
	echo "Building FFmpeg for $ARCH..."
	cd "$FFMPEG_SOURCE_DIR" || exit 1

	# Large configure link tests can exhaust a tmpfs-backed /tmp.
	local -x TMPDIR="${TMPDIR:-$BUILD_DIR/ffmpeg-tmp}"
	mkdir -p "$TMPDIR" || return 1

	FLAGS=()
	[ "$ARCH" != "riscv64" ] && FLAGS=(
		--enable-librav1e
		--enable-librsvg
		--enable-libxavs2)
	FLAGS+=(--enable-libxeve --enable-libxevd)
	if [ -n "$FFMPEG_NONFREE" ]; then
		FLAGS+=(--enable-nonfree --enable-libfdk-aac --enable-libfdk-xhe-aac --enable-libmpeghdec)
	fi

	NEON=()
	[[ "$ARCH" == "aarch64" || "$ARCH" == "armv7" ]] && NEON=(--enable-neon)

	ASM_FLAG=()
	[ "$ARCH" = "x86" ] && [ -z "$FFMPEG_STATIC" ] && ASM_FLAG=(--disable-asm)

	if [ -n "$FFMPEG_STATIC" ]; then
		type=${ARCH}-static
		STATIC_FLAG=(-static)
		CXX_RUNTIME="-lc++_static -lc++abi"
		OTHER_FLAGS=(--disable-shared --disable-vulkan)
	else
		type=${ARCH}-dynamic
		STATIC_FLAG=()
		CXX_RUNTIME="-lc++"
		OTHER_FLAGS=(--enable-opencl
			--enable-frei0r
			--enable-lv2
			--enable-ladspa
			--enable-openal
			--enable-vulkan
			--enable-libplacebo
			--glslc="$BUILD_DIR/glslang/host-build/StandAlone/glslang"
			--enable-mediacodec
			--enable-jni)
        if [[ -n "$COMPANION" ]]; then
            OTHER_FLAGS+=(--disable-shared --enable-static)
        else
            OTHER_FLAGS+=(--enable-shared)
        fi
	fi
	(make clean && make distclean) || true

	EXTRA_VERSION="android-$type-[gh/tg]/rhythmcache"
	# FFmpeg forces LC_ALL=C, which makes pkgconf escape UTF-8 path bytes.
	CONFIGURE_FLAGS=(
		--enable-cross-compile
		--prefix="$PREFIX"
		--host-cc="${HOST_CC}"
		--cc="$CC_ABS"
		--cxx="$CXX_ABS"
		--ar="$AR_ABS"
		--nm="$NM_ABS"
		--ranlib="$RANLIB_ABS"
		--strip="$STRIP_ABS"
		--arch="$ARCH"
		--target-os=android
		--pkg-config="env LC_ALL=C.UTF-8 pkg-config"
		--pkg-config-flags=--static
		--extra-cflags="${CFLAGS} -I$PREFIX/include/cairo"
		--extra-ldflags="$LDFLAGS ${STATIC_FLAG[*]}"
		--extra-libs="-lm -lncursesw -lbrotlidec -lbrotlienc -lbrotlicommon -liconv -lcrypto -lz -lfftw3 -ldl -llzma -lunwind $CXX_RUNTIME"
		--extra-version=$EXTRA_VERSION
		--disable-debug
		--enable-pic
		--disable-doc
		--disable-ffplay
		--enable-gpl
		--enable-version3
		--enable-libx264
		--enable-libx265
		--enable-libvpx
		--enable-libaom
		--enable-libdav1d
		--enable-libharfbuzz
		--enable-libbs2b
		--enable-libgsm
		--enable-libtheora
		--enable-cairo
		--enable-libopenjpeg
		--enable-libastcenc
		--enable-libsvtjpegxs
		--enable-libwebp
		--enable-libxvid
		--enable-libkvazaar
		--enable-libxavs
		--enable-libdavs2
		--enable-libmp3lame
		--enable-libvorbis
		--enable-libopus
		--enable-libtwolame
		--enable-libsoxr
		--enable-libvo-amrwbenc
		--enable-libopencore-amrnb
		--enable-libopencore-amrwb
		--enable-libvvenc
		--enable-decoder=vvc
		--enable-libilbc
		--enable-libcodec2
		--enable-libmysofa
		--enable-libopenmpt
		--enable-libfreetype
		--enable-libfontconfig
		--enable-libfribidi
		--enable-libass
		--enable-libxml2
		--enable-openssl
		--enable-gmp
		--enable-iconv
		--enable-zlib
		--enable-bzlib
        --enable-libsnappy
		--enable-libsrt
		--enable-libzmq
		--enable-librist
		--enable-libaribb24
		--enable-libaribcaption
		--enable-libcurl
		--enable-libsmbclient
		--enable-libdvdread
		--enable-libdvdnav
		--enable-libopenh264
		--enable-libvidstab
		--enable-lzma
		--enable-libvmaf
		--enable-libzimg
		--enable-liblensfun
		--enable-libflite
		--enable-whisper
		--enable-libtesseract
		--enable-libssh
		--enable-libsvtav1
		--enable-libuavs3d
		--enable-librtmp
		--enable-libgme
		--enable-libjxl
		--enable-vapoursynth
		--enable-libqrencode
		--enable-libquirc
		--enable-libcaca
		--enable-chromaprint
		--enable-libspeex
		--enable-libbluray
		--enable-lcms2
		--enable-avisynth
		--enable-liblc3
		--enable-liblcevc-dec
		--enable-libmodplug
		--enable-librubberband
		--enable-libshine
		--enable-libklvanc
		--enable-liboapv 
		"${FLAGS[@]}"
		"${NEON[@]}"
		"${ASM_FLAG[@]}"
		"${OTHER_FLAGS[@]}"
	)

	[ "$ARCH" != "x86" ] && CONFIGURE_FLAGS+=(--enable-libzvbi)

	./configure "${CONFIGURE_FLAGS[@]}" || {
		cat ffbuild/config.log
		return 1
	}
	local required_components=(
		LIBCURL_PROTOCOL LIBSMBCLIENT_PROTOCOL LIBRIST_PROTOCOL BLURAY_PROTOCOL SUBTITLES_FILTER LIBVMAF_FILTER
		LIBASTCENC_ENCODER LIBASTCENC_DECODER LIBSVTJPEGXS_ENCODER LIBSVTJPEGXS_DECODER
		LIBVVENC_ENCODER VVC_DECODER LIBXEVE_ENCODER LIBXEVD_DECODER LIBX265_ENCODER LIBVPX_VP9_ENCODER
		WHISPER_FILTER OCR_FILTER DRAWVG_FILTER
	)
	[ -z "$FFMPEG_NONFREE" ] || required_components+=(LIBMPEGHDEC_DECODER)
	[ -n "$FFMPEG_STATIC" ] || required_components+=(SCALE_VULKAN_FILTER LADSPA_FILTER OPENAL_INDEV
        LIBPLACEBO_FILTER AVGBLUR_OPENCL_FILTER LV2_FILTER FREI0R_FILTER
        H264_MEDIACODEC_ENCODER H264_MEDIACODEC_DECODER AVISYNTH_DEMUXER VAPOURSYNTH_DEMUXER)
	local component
	for component in "${required_components[@]}"; do
		if ! grep -q "^#define CONFIG_${component} 1$" config_components.h; then
			echo "ERROR: FFmpeg did not enable ${component}" >&2
			return 1
		fi
	done
	if [ -z "$FFMPEG_STATIC" ]; then
		# The shared-library rules expand their flags once more through make's eval.
		printf '%s\n' \
			'LDEXEFLAGS += -Wl,-rpath,\$$ORIGIN/../lib:\$$ORIGIN/../lib64' \
			'LDSOFLAGS += -Wl,-rpath,\$$$$ORIGIN' >> ffbuild/config.mak
	fi

	# strip out the messy toolchain/build flags from banner, keep only the library stuff
	sed -i "/#define FFMPEG_CONFIGURATION/c\\#define FFMPEG_CONFIGURATION \"$(echo "${CONFIGURE_FLAGS[@]}" | tr ' ' '\n' | grep -E '^--(enable|disable)-' | tr '\n' ' ' | sed 's/ *$//')\"" config.h

	make -j"$(nproc)"
	if [[ -n "$COMPANION" ]]; then
        install -m755 ffmpeg "$PREFIX/bin/ffmpeg-runtime"
        install -m755 ffprobe "$PREFIX/bin/ffprobe-runtime"
    else
        make install
    fi

	echo "[+] FFmpeg built successfully "
}
