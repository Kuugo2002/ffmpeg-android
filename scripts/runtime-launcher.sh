#!/system/bin/sh
base=$(dirname "$(readlink -f "$0")")/../ffmpeg-runtime
tool=${0##*/}
export LD_LIBRARY_PATH="$base/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export PYTHONHOME="$base" PYTHONNOUSERSITE=1 PYTHONDONTWRITEBYTECODE=1
if [ -d "$base/lib/lv2" ]; then
    plugins="$base/lib"
else
    plugins="$base/../lib"
    [ ! -d "$base/../lib64/lv2" ] || plugins="$base/../lib64"
fi
if [ -z "$OCL_ICD_FILENAMES" ]; then
    for driver in /vendor/lib64/libOpenCL.so /system/lib64/libOpenCL.so; do
        if [ -r "$driver" ]; then
            export OCL_ICD_FILENAMES="$driver"
            break
        fi
    done
fi
export FREI0R_PATH="$plugins/frei0r-1${FREI0R_PATH:+:$FREI0R_PATH}"
export LADSPA_PATH="$plugins/ladspa${LADSPA_PATH:+:$LADSPA_PATH}"
export LV2_PATH="$plugins/lv2${LV2_PATH:+:$LV2_PATH}"
export LIBBLURAY_CP="$base/../share/java/"
exec "$base/${tool%-runtime}" "$@"
