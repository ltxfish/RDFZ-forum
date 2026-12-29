# 离线测试记录 · 0.3.4+10

2026 年 12 月 27 日，Android arm64，Flutter 3.32.8、Dart 3.8.1、JDK 17、Gradle 8.12、AGP 8.7.3。

| 检查 | 结果 |
| --- | --- |
| 锁定依赖 | flutter pub get --offline --enforce-lockfile 通过 |
| 静态分析 | flutter analyze --no-pub lib test 未发现问题 |
| Flutter 自动化测试 | flutter test --no-pub --concurrency=4 共 299 项通过，含 6 项新增离线测试 |
| Release 编译 | 已用本地 Gradle 8.12 和缓存依赖编译 assembleRelease，目标 android-arm64 |
| APK | campus.rdfz.forum.offline，版本 0.3.4+10，最低 API 23，target 35，arm64-v8a |
| 权限 | aapt dump permissions 确认 release 不含 android.permission.INTERNET |
| 验签与对齐 | apksigner verify 验签通过，v1、v2 有效。zipalign -c -P 16 4 通过 |
| 预览视频 | 同源 Flutter Widget 渲染，792 × 1680，769 帧，60 帧/秒，无音轨，完整解码通过 |

新增测试覆盖原生存储通道的模拟读写、首次启动、发帖与回复持久化、收藏筛选和撤销、拖动松手、切换中断、编辑器展开与收起、外观设置。原有测试包含模拟服务及本地回环测试，运行安装包不依赖这些服务。

## 测试边界

没有使用 Android 真机测试。Flutter 模拟手势和虚拟时钟不能证明硬件帧率。媒体生命周期由测试驱动验证，Android 原生解码器、硬件键盘、系统选取文件与不同厂商的系统返回手势仍需设备实测。历史截图采集工具未纳入本轮测试。没有运行远端 GitHub Actions。

## 配套文件 SHA-256

```text
758e614422c8ce54e7f7e0fa0c3d3aa0143811eb26d5da7ede0a9d456c1559e6  RDFZ-Forum-0.3.4-Offline-arm64.apk
0cead6a641059673a80e3fa4f8d6daf3f426fe2f8dfcccacbe988a63f94f15ae  RDFZ-Forum-0.3.4-Motion.mp4
```
