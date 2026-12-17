# 构建更新日志

**提交哈希**：ee2eb6ced80f6799f348f56803e939b0f1e0f3b8<br>
**作者**：Zhao Zhili <zhilizhao@tencent.com><br>
**提交时间**：2025 年 12 月 29 日（星期一）07:25:49 +0000

## fftools/ffmpeg_filter：修复对 libavcodec 私有 API 的不当调用

首先，`mathops.h` 是 libavcodec 的私有头文件，fftools 不应使用它。该头文件可能引用 libavcodec 的内部符号，导致链接动态库时报错，例如：

```text
fftools/ffmpeg_filter.c:2687: undefined reference to `ff_rv_zbb_supported'
```

其次，`mid_pred` 处理的是 `int` 类型的数据，而此处使用的是 `int64_t` 类型。
