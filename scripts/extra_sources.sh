#!/bin/bash
# The static tools remain standalone. The companion uses Android's linker.
with_runtime() {
    [[ -z "$FFMPEG_STATIC" || ( "$ARCH" == aarch64 && "$API_LEVEL" -ge 24 && "${FFMPEG_RUNTIME:-1}" != 0 ) ]]
}

extra_source() {
    local name="$1" url="$2" hash="$3" file="$DOWNLOAD_DIR/$1"
    if [[ "$mode" == download ]]; then
        if ! printf '%s  %s\n' "$hash" "$file" | sha256sum -c --status 2>/dev/null; then
            local tmp
            tmp=$(mktemp "$file.XXXXXX")
            if ! curl -fsSL --retry 3 "$url" -o "$tmp" ||
               ! printf '%s  %s\n' "$hash" "$tmp" | sha256sum -c -; then
                rm -f "$tmp"
                return 1
            fi
            mv "$tmp" "$file"
        fi
    elif [[ "$name" != *.jar ]]; then
        local dir="$BUILD_DIR/${name%%.*}"
        if [[ ! -f "$dir/.source-$hash" ]]; then
            mkdir -p "$dir"
            tar -xf "$file" --strip-components="${4:-1}" -C "$dir"
            touch "$dir/.source-$hash"
        fi
    fi
}

extra_sources() {
    local mode="$1" github=https://codeload.github.com maven=https://repo.maven.apache.org/maven2/org/apache/ant
    extra_source gmp.tar.xz https://ftp.gnu.org/gnu/gmp/gmp-6.3.0.tar.xz a3c2b80201b89e68616f4ad30bc66aee4927c3ce50e33929ca819d5c43538898
    extra_source libunibreak.tar.gz "$github/adah1972/libunibreak/tar.gz/ff24f284a567a006c183b3507b6c650d6ec68b94" af0578a41869495401fa65d7071216af969cc40005f8c599ef97ed8c9828b578
    extra_source libpsl.tar.gz "$github/rockdaboot/libpsl/tar.gz/88331dae18f1824ab033f7e77880cf65814fc21a" 2fdf8b855976c24aa476a7ee75134824a2b0a9a968b284dc266d5b6a482eb5e9
    extra_source list.tar.gz "$github/publicsuffix/list/tar.gz/ee4f2faaca9387a7cf3d433e68484b82c9542543" 814f0f128f1fd85fba75a77861114a0971e3a761ca1db4cc979eb0932a4cf8cb
    extra_source ant.jar "$maven/ant/1.10.15/ant-1.10.15.jar" 763acda4a69588c9ea8817a952851ff0c2fc4bffa1d081c2565dc407f29d5794
    extra_source ant-launcher.jar "$maven/ant-launcher/1.10.15/ant-launcher-1.10.15.jar" 5c8551990307a032336d98ddaed549a39a689f07d4d4c6b950601bf22b3d6a1b
    if with_runtime && [[ "$ARCH" == aarch64 && "$API_LEVEL" -ge 24 ]]; then
        extra_source python.tar.gz https://www.python.org/ftp/python/3.14.4/python-3.14.4-aarch64-linux-android.tar.gz 410fff96f47d818136f91f79c8f83202e1364aeaab2022d00fa70e53007ebde1 0
        extra_source cython.tar.gz https://files.pythonhosted.org/packages/source/c/cython/cython-3.2.4.tar.gz 84226ecd313b233da27dc2eb3601b4f222b8209c3a7216d8733b031da1dc64e6
    fi
}
