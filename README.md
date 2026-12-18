# Android 版 FFmpeg 自动构建

本项目通过自动化工作流跟踪 FFmpeg 的 master 分支，为 Android 构建支持多种编解码器的 FFmpeg。工作流每 2 小时检查一次上游提交，发现更新后自动构建并发布新版本。

- **动态构建**支持 MediaCodec、OpenCL 和 Vulkan。实际可用的硬件加速功能取决于设备和驱动程序。
- **静态构建**提供可独立运行的工具，ARM64 版本（API 24 及以上）还附带一套运行时工具。
- **Magisk 模块**（.zip）可安装到系统中，供全系统使用。
- **Termux 软件包**（.deb）可在 Termux 终端中使用。

## 安装方式

### 在 Android 上安装（需要 Root 权限）

通过 Magisk 安装模块：

1. 从[发布页](../../releases)下载与设备架构匹配的 `.zip` 文件。
2. 使用 Magisk Manager 刷入该文件。
3. 重启设备。

### 在 Termux 中安装（无需 Root 权限）

```bash
# 先下载与设备架构匹配的 .deb 文件
dpkg -i --force-overwrite ffmpeg-*-android-*.deb
```

### 查看设备架构

```bash
getprop ro.product.cpu.abi
```

## 支持的架构

### ARM64（aarch64）— `arm64-v8a`
- 提供完整功能，启用全部编解码器
- 启用 NEON SIMD 优化
- 支持硬件加速

### ARMv7（armv7）— `armeabi-v7a`
- 支持较早的 32 位 ARM 设备
- 启用 NEON 优化
- 通过可移植版 libxeve 和 libxevd 实现 EVC 编解码

### x86_64
- 适用于 Intel/AMD 64 位设备和模拟器
- 支持全部编解码器
- 已进行性能优化

### x86
- 适用于 Intel/AMD 32 位设备和模拟器
- 为提高兼容性，动态构建禁用汇编优化
- 支持全部编解码器

### RISC-V（riscv64）
- 对 RISC-V 设备的支持仍处于**实验阶段**
- 仅支持部分编解码器和库，rav1e、librsvg 和 XAVS2 暂不可用

## 编解码器支持

### 视频编解码器

#### 新一代编解码器
- **AV1**（libaom、libdav1d、libsvtav1，ARM 和 x86 平台还支持 rav1e 编码）
- **H.265/HEVC**（libx265、libkvazaar）— libx265 支持 8、10 和 12 位编码以及 Alpha 透明层编码
- **H.264**（libx264、OpenH264）
- **VP8/VP9**（libvpx）— 支持高位深 VP9
- **VVC/H.266** — 使用 `-c:v libvvenc -pix_fmt yuv420p10le` 进行软件编码，使用 FFmpeg 原生解码器（`vvc`）进行软件解码
- **JPEG XL**（libjxl）— 新一代图像和视频格式
- **JPEG XS 和 ASTC** — 分别通过 SVT JPEG XS 和 Arm astcenc 实现软件编解码

#### 地区性标准
- **AVS2/AVS3**（libdavs2、libuavs3d）— 中国视频编码标准
- **XAVS/XAVS2**（libxavs、libxavs2）— 中国 AVS 标准的实现
- **EVC**（libxeve、libxevd）— 基本视频编码

#### 传统编解码器
- **Xvid**（libxvid）— MPEG-4 ASP
- **Theora**（libtheora）— 开源视频编码格式

### 音频编解码器

#### 高质量音频
- **Opus**（libopus）— 低延迟音频编解码器
- **MP3**（libmp3lame）— 兼容性广
- **Vorbis**（libvorbis）— Ogg Vorbis
- **LC3**（liblc3）— 低功耗蓝牙音频（LE Audio）编解码器

#### 语音编解码器
- **AMR-NB/WB**（libopencore、libvo-amrwbenc）— 移动通信语音
- **Speex**（libspeex）— IP 语音通话
- **iLBC**（libilbc）— 网络语音
- **Codec2**（libcodec2）— 低码率语音

#### 广播与专业音频
- **MP2**（libtwolame）— MPEG 音频第 2 层
- **AAC** — 内置高级音频编码支持
- **MPEG-H 3D Audio** — 在启用 nonfree 选项的本地构建中支持软件解码

### 专用库与功能

#### 文本与字幕
- **libass** — 高级字幕渲染，借助 libunibreak 按 Unicode 规则换行
- **libfreetype、libfontconfig、libfribidi** — 字体渲染与文本处理
- **libaribb24、libaribcaption** — 日本广播电视字幕
- **Whisper 语音识别与 OCR 文字识别** — `whisper` 使用本地 whisper.cpp 模型文件，`ocr` 使用所选语言的 Tesseract `traineddata` 文件。模型文件需另行准备。

#### 音频处理
- **libsoxr** — 高质量音频重采样
- **libbs2b** — 双耳音频处理
- **libmysofa** — 三维音频处理
- **FFTW3** — 快速傅里叶变换
- **OpenAL**（运行时工具和动态构建）— 通过 Android OpenSL ES 采集音频

#### 图像处理
- **libwebp** — 现代网页图像格式
- **libopenjpeg** — JPEG 2000
- **libzimg** — 高性能图像缩放
- **liblensfun** — 镜头校正
- **vid.stab** — 视频防抖滤镜
- **drawvg** — 基于 Cairo 绘制矢量图形
- **frei0r**（运行时工具和动态构建）— 视频特效与生成器，附带 `brightness` 等插件
- **LV2**（运行时工具和动态构建）— 通过 Lilv 加载音频插件，附带 `eg-amp` 示例插件
- **LADSPA**（运行时工具和动态构建）— 音频滤镜与生成器，附带 SDK 示例插件

#### 光盘格式
- **DVD-Video** — 通过 libdvdnav、libdvdread 和 libdvdcss 提供支持
- **蓝光（Blu-ray）** — 通过 libbluray 提供支持，集成 FreeType、Fontconfig、XML 元数据支持和 BD-J JAR 文件

#### 网络与流媒体
- **OpenSSL** — 安全连接
- **libcurl** — 支持 HTTP/HTTPS 传输，通过 nghttp2、nghttp3 和 ngtcp2 支持 HTTP/2 和 HTTP/3，并通过 libpsl 内置公共后缀列表
- **SMB 2/3** — 通过 `smb://` 协议打开文件、调整读写位置、写入文件以及列出共享目录的内容
- **libsrt** — 低延迟流媒体传输
- **librist** — 可靠的流媒体传输，支持 Mbed TLS 加密和 SRP
- **librtmp** — Flash 视频流传输
- **libssh** — SSH 连接

动态构建的 Magisk 模块和 Termux 软件包均包含插件目录。可通过 `FREI0R_PATH`、`LV2_PATH` 或 `LADSPA_PATH` 加载为相同 Android ABI 编译的其他插件。

软件包包含 `ffmpeg` 和 `ffprobe` 命令行工具。在 Android 上使用基于 SDL2 的播放器时，需要由 Activity 为 `ffplay` 提供窗口并处理输入。

## 🛠️ 构建特性

### 硬件加速（运行时工具和动态构建）
- **MediaCodec** — Android 原生硬件编解码
- **OpenCL** — GPU 计算加速（取决于设备支持情况）
- **NEON** — ARM 架构的 SIMD 优化

### 构建产物

构建结束时，终端会打印本次生成的安装包路径。安装包保存在 `module/`，文件名中的 `api29` 表示实际构建目标为 Android API 29。不同文件名的包会保留，同名包会被覆盖。

以 FFmpeg 9.1、ARM64、API 29、`FFMPEG_NONFREE=1` 为例：

| 文件 | 用途 |
| --- | --- |
| `ffmpeg-9.1-nonfree-api29-Dynamic-android-arm64-v8a.zip` | 默认动态构建，在 Magisk 中安装 |
| `termux-ffmpeg-9.1-nonfree-api29-arm64-v8a.deb` | 默认动态构建，在 Termux 中安装 |
| `ffmpeg-9.1-nonfree-api29-Static-android-arm64-v8a.zip` | 设置 `FFMPEG_STATIC=1` 时生成的 Magisk 模块 |

如需单独复制静态工具，解开静态版 ZIP 中的 `ffmpeg.tar.xz`，取出 `bin/ffmpeg` 和 `bin/ffprobe`。动态版需要配套的共享库。

### 构建类型

#### 动态构建
- 使用共享库，支持硬件加速
- 单个二进制文件体积较小
- 支持 MediaCodec、OpenCL 和 Vulkan，包括基于 Vulkan 的 `libplacebo` 滤镜
- 需要与系统集成

#### 静态构建与 Android 运行时工具

构建主机需安装 JDK（推荐 17 或 21）、Python 3 和 Jinja2。构建脚本会下载 Ant JAR 文件并验证校验和。构建还集成了 GMP 和 libvmaf，后者内置模型和浮点特征提取器。

设置 `FFMPEG_STATIC=1` 后，只需复制 `bin/ffmpeg` 和 `bin/ffprobe`，即可独立运行这两个工具进行纯软件处理。面向 API 24 及以上版本的 ARM64 软件包还会额外构建一套使用 Android 动态链接器的工具，因此构建时间更长，软件包也更大。手动解压时，请保持 `bin/`、`ffmpeg-runtime/` 和 `share/` 三个目录的相对位置不变。

如需使用 MediaCodec、Vulkan、libplacebo、OpenCL、OpenAL、frei0r、LV2、LADSPA 或 AviSynth+，请运行 `ffmpeg-runtime` 和 `ffprobe-runtime`。启动脚本会设置库和插件的搜索路径。在 API 24 及以上的 ARM64 设备上，启动脚本还会选用随包提供的 Android 版 Python 和 VapourSynth 脚本模块。请仅运行来源可信的脚本。硬件功能是否可用取决于设备、驱动程序访问权限和 Android 权限。使用 BD-J 需另行提供兼容的 JVM。

```sh
ffmpeg-runtime -hwaccels
ffmpeg-runtime -filters
ffprobe-runtime input.vpy
```

## 📋 手动构建的环境变量

| 变量 | 说明 | 必填 | 默认值 | 备注 |
|------|------|------|--------|------|
| `ANDROID_NDK_ROOT` | Android NDK 路径 | 是 | - | 推荐使用 NDK r29 或更高版本 |
| `ARCH` | 目标架构 | 是 | - | aarch64、armv7、x86、x86_64、riscv64 |
| `API_LEVEL` | Android API 级别 | 否 | 29 | 最低为 29 |
| `FFMPEG_RUNTIME` | 在 ARM64 静态构建中附带运行时工具（API 24 及以上） | 否 | 1 | 设为 0 时仅构建独立工具 |
| `FFMPEG_STATIC` | 静态构建 FFmpeg | 否 | 未设置 | 设为任意值即可启用静态构建 |
| `FFMPEG_NONFREE` | 启用 FDK AAC、FDK xHE-AAC 和 MPEG-H 3D Audio 解码 | 否 | 未设置 | FFmpeg 将此构建标记为不可再分发，仅限本地构建使用。 |
| `LATEST_GIT` | 从 Git 仓库构建 FFmpeg | 否 | 未设置 | 默认校验并使用 FFmpeg 9.1 官方源码包。Git 模式会优先使用已检出的源码或已有的锁定记录。 |

## 手动构建

如需在本地自行构建，可运行以下命令：

```bash
# 先安装 Android NDK、构建工具和依赖项
export ANDROID_NDK_ROOT=/path/to/android_ndk
export ARCH=aarch64
export FFMPEG_STATIC=1  # 可选，启用静态构建
./build.sh
```

### 批量构建 ARM64 Nonfree 版

```bash
./build-all.sh --dry-run  # 预览待构建项
./build-all.sh            # 依次构建 API 29 至 37，每级先静态后动态
```

默认使用 `/home/kuugo/tools/android-ndk-r30`，可通过 `ANDROID_NDK_ROOT` 指定其他支持 API 37 的 NDK。
脚本检查 `module/` 下当前发行版本的非空文件。静态版需要 ZIP，动态版需要 ZIP 和 DEB。构建失败时脚本停止，重新运行会跳过已完成的组合。每次构建使用独立临时目录，退出时清理，下载缓存保留。

### 构建要求
- **Android NDK**
- **Linux** 构建环境
- **构建工具**：make、CMake 3.22.1 或更高版本、ninja、autotools
- **编程语言与工具链**：C/C++ 工具链、Rust（部分编解码器需要）
- **Python 工具**：meson、pipx
- **存储空间**：构建期间约需 10 GB 可用空间

## 版本发布

每次自动发布均包含以下内容：

- 所有架构的**构建产物**（静态版和动态版）
- 用于系统安装的 **Magisk 模块**（.zip 文件）
- 用于终端的 **Termux 软件包**（.deb 文件）
- **构建元数据**（上游版本、构建日期和配置）
- 记录近期改动和新增功能的**更新日志**

### 更新机制
- 自动更新 JSON 文件，供 Magisk 检查模块更新
- 将更新通知发送到 Telegram 频道 [@ffmpegandroid](https://ffmpegandroid.t.me)
- 在发行说明中列出 FFmpeg 的提交信息

## 使用说明

### 兼容性
- **Magisk 模块**：需要通过 Magisk 获取 Root 权限
- **Termux 软件包**：可在 Termux 终端环境中使用
- **API 兼容性**：面向 Android API 29 及以上版本（Android 10 及以上）构建

### 性能
- 现代设备推荐使用 **ARM64** 版本以获得最佳性能
- **硬件加速**可通过动态构建或 ARM64 静态包附带的运行时工具使用
- **静态构建**兼容性最佳，但文件体积较大

### 选择架构
根据设备类型选择对应的架构：

- **大多数 Android 手机（2015 年及以后）**：arm64-v8a（aarch64）
- **较早的 Android 手机**：armeabi-v7a（armv7）
- **Android-x86 设备或模拟器**：x86_64 或 x86
- **实验性设备**：riscv64

## 故障排查

### 常见问题
- **架构不匹配**：运行 `getprop ro.product.cpu.abi` 确认设备架构
- **Magisk 安装失败**：确认 Magisk 已更新至最新版本
- **Termux 安装失败**：运行 dpkg 时添加 `--force-overwrite` 参数
- **硬件加速不可用**：检查设备是否支持 MediaCodec

### 获取帮助
- 前往[发布页](../../releases)查找可用的构建版本

## 许可证

由于启用了采用 GPL 许可证的库，本项目构建的 FFmpeg 采用 **GPL v3** 许可证。将部分编解码器用于商业用途时，可能需要满足额外的专利或许可要求。

## 相关链接

- **FFmpeg 项目**：https://ffmpeg.org/
- **Android NDK**：https://developer.android.com/ndk
- **Magisk**：https://github.com/topjohnwu/Magisk
- **Termux**：https://termux.dev/

## 参与贡献

本项目已实现自动化构建，欢迎参与以下工作：

- 改进构建脚本
- 集成新的编解码器
- 更新文档
- 增加对其他架构的支持
