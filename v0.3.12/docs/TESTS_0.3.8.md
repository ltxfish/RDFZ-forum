# 0.3.8+14 离线版验证记录

使用 Flutter 3.32.8、Dart 3.8.1、JDK 17 和 Android API 35。所有示例记录均为本地测试数据。版本历史记录保留在 v0.3.8/docs 下，旧文档中对 APK、服务器或真机的说明仅用于追溯。

## Flutter 验证

| 范围 | 结果 |
| --- | --- |
| 静态分析 | lib、test 和本轮录制脚本未发现问题 |
| 原有回归 | 315 项通过 |
| 新增页面测试 | 6 项通过，覆盖公开搜索、联合匹配、收藏筛选排序、私聊内容保护、社群加入和窄屏布局 |
| 新增帧采样测试 | 3 项通过，覆盖采样起止、批量数据时间边界、切后台取消、手动清除和设置页入口 |
| 独立交互检查 | 5 项通过，含深浅色与 320 dp 双倍字号社群、存储失败回滚、私聊草稿、屏蔽、举报和切换本机身份 |
| 原生附件复制 | JDK 17 编译执行 AttachmentCopyHostTest，12 个检查点通过 |

前 315 项与新增 9 项分批执行，合计 324 个 test 目录测试用例。最后一轮对涉及的设置页、搜索、收藏和帧采样等场景做了额外复跑。重复执行不重复计数。5 项独立交互检查在 tool/quality 中，不计入 324 项。

```bash
cd v0.3.8
flutter pub get --enforce-lockfile
flutter analyze --no-pub lib test tool/quality/offline_motion_test.dart
flutter test --no-pub --concurrency=4 test
flutter test --no-pub tool/quality/community_entry_test.dart tool/quality/direct_messages_ui_test.dart
```

## 复现动效预览

预览由 Flutter 测试引擎按照脚本操作实际组件生成。使用示例账号和帖子，录制时只模拟本地存储。静止画面保留对应帧数，画面不含手机系统状态栏、真实键盘和音频。视频编码为 792 × 1720、30 fps、360 帧、12 秒。使用本机字体目录中的 NotoSansSC-Regular.otf 与 NotoSansSC-Bold.otf 渲染中文，源码不包含系统字体或工具链。

```bash
# 在 v0.3.8 目录运行，预先设置 CJK_FONT_DIR 与 FLUTTER_ROOT
export MOTION_DIR="$PWD/build/motion-038"
mkdir -p "$MOTION_DIR"
flutter test --no-pub tool/quality/offline_motion_test.dart
ffmpeg -framerate 30 -i "$MOTION_DIR/%03d.png" -pix_fmt yuv420p -c:v libx264 -preset fast -crf 16 -movflags faststart RDFZ-Forum-0.3.8-Motion.mp4
```

## 检查边界

测试内的虚拟时钟及模拟帧耗时用于验证计算和界面逻辑。未连接小米 15 Ultra，没有真机帧率、动态刷新率、现场输入法、相册、视频硬件解码或真机安装结果。真实账号、私信投递、审核以及跨设备同步仍未启用。没有进行同签名覆盖升级或旧数据迁移。独立安装的预览包无法访问旧包的数据。

## 本轮发布包

最终构建使用上述 Flutter SDK 生成 Android arm64 release AOT 和资源，再由 Gradle 8.12 执行 `:app:assembleRelease`，启用 parallelInstall。Android 构建成功，原有媒体播放代码有使用过时 API 的提示。最终复跑了 31 项涉及设置、搜索、收藏、社群、私聊及采样的测试，全部通过。

- 用 aapt 读取最终 APK，包名为 `campus.rdfz.forum.offline.preview`，版本名 0.3.8，版本号 14，最低 Android API 23，目标 API 35。启动 Activity 为 `campus.rdfz.forum.MainActivity`。未声明 INTERNET 权限。
- apksigner 验证 v1、v2 签名通过，使用本机 Android 测试证书。v1 的 META-INF 元数据提示不影响本次 v2 验签。没有打包测试私钥。此证书不能用于判断旧版签名是否匹配。
- zipalign 的 16 KiB 页对齐检查与 APK 压缩包校验均通过。原生库为 arm64-v8a，libapp.so 为 AArch64。已检查应用代码中包含帧耗时入口与更新后的四个页面，校园图与源码原图逐字节一致。
