#!/bin/bash
# Only this companion needs Android's dynamic linker and vendor drivers.
build_runtime_deps() {
    install_opencl_headers
    build_ocl_icd
    install_vulkan_headers
    build_glslang
    build_libplacebo
    build_frei0r
    build_lv2
    build_ladspa
    build_openal
    if [[ "$ARCH" == aarch64 && "$API_LEVEL" -ge 24 ]]; then
        build_vsscript
    fi
}

# Use the target Python SDK, never the build machine's Python headers or ABI.
build_vsscript() (
    cd "$BUILD_DIR/vapoursynth"
    local py="$BUILD_DIR/python/prefix" out="$PREFIX/vsscript"
    mkdir -p "$out/lib" build/cython
    cp -a "$py/lib/python3.14" "$out/lib/"
    cp "$py/lib/"{libpython3.14,libcrypto_python,libssl_python,libsqlite3_python}.so "$out/lib/"
    python3 "$BUILD_DIR/cython/cython.py" -3 -o build/cython/vapoursynth.c src/cython/vapoursynth.pyx
    local flags=(-fPIC -O2 -I. -Iinclude -Ibuild -I"$py/include/python3.14"
        -include VAPOURSYNTH_VERSION -DVS_USE_LATEST_API -DVSSCRIPT_USE_LATEST_API -DVS_GRAPH_API)
    "$CC_ABS" "${flags[@]}" -c build/cython/vapoursynth.c -o build/vapoursynth-python.o
    "$CXX_ABS" -shared build/vapoursynth-python.o -L"$PREFIX/lib" -lvapoursynth -lzimg \
        -L"$py/lib" -lpython3.14 -ldl -lm -o "$out/lib/python3.14/vapoursynth.so"
    "$CXX_ABS" -std=c++17 "${flags[@]}" -shared src/vsscript/vsscript.cpp \
        -L"$py/lib" -lpython3.14 -o "$out/lib/libvapoursynth-script.so"
)

package_runtime() {
    local root="$1" dest="$1/ffmpeg-runtime" tool
    mkdir -p "$root/share/java"
    cp "$PREFIX/share/java/"libbluray-*.jar "$root/share/java/"
    with_runtime || return 0
    mkdir -p "$dest/lib"
    cp -L "$PREFIX/lib/libavisynth.so" "$dest/lib/"
    if [[ "$ARCH" == aarch64 && "$API_LEVEL" -ge 24 ]]; then
        cp -a "$PREFIX/vsscript/lib/." "$dest/lib/"
    fi
    if [[ -n "$FFMPEG_STATIC" ]]; then
        cp -L "$libcpp" "$PREFIX/lib/libOpenCL.so" "$dest/lib/"
        cp -a "$PREFIX/lib/"{frei0r-1,lv2,ladspa} "$dest/lib/"
        # ocl-icd's SONAME can include a version even on Android.
        cp "$dest/lib/libOpenCL.so" "$dest/lib/libOpenCL.so.1"
    fi
    for tool in ffmpeg ffprobe; do
        if [[ -n "$FFMPEG_STATIC" ]]; then
            install -m755 "$PREFIX/bin/$tool-runtime" "$dest/$tool"
        else
            ln -sf "../bin/$tool" "$dest/$tool"
        fi
        install -m755 "$ROOT_DIR/scripts/runtime-launcher.sh" "$root/bin/$tool-runtime"
    done
}
