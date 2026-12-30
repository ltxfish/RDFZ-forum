# 动效 28 · GIF 全屏查看

本次沿用 0.3.12+27 的点帖改动，更新单张 GIF 的全屏查看。功能适用于列表和帖子详情中能确认格式的 GIF，包括识别出 GIF 文件头的本地 .img 附件。静态照片和多图相册保留原来的共享元素动画。

## 动画

参考录屏中约 1.65 秒打开和 4.2 秒退出时的画面，原帖在下层保持原位，前景中的动图、黑底和按钮同步淡入。中心缩放从 1.14 倍回到 1 倍，入场共 210 毫秒，约 164 毫秒时达到完全不透明。正常返回时前景略微放大并在 170 毫秒内淡出。两层图片会在过渡中短暂重叠。比例和时长按录屏估算。

用户中途按返回，当前动画会沿原曲线退回。纵向拖动退出保留手指带来的位移和缩放。系统减少动画时跳过转场。没有新增截图缓存或全局动图缓存。

## 画面与解码

若原图正在播放、按原始像素解码且下一帧已准备好，查看器会接手原解码器、下一帧、循环位置和当前帧余下的展示时间。原帖保留单帧，停止计时。正常退出时，符合条件的原帖从全屏的最后一帧接回播放。退出动画期间保留全屏最后一帧。主动暂停的原帖保持用户选定的画面。

如果还在解码、尺寸不同或原图尚未就绪，会沿用有上限的解码流程。对播放中的 GIF，尽量在淡入期间启动全屏解码。已显示的画面优先作为过渡帧。无过渡帧的首次冷加载、超大动图和长动图仍可能等待或回到开头，具体取决于设备、图片大小和帧位置。转入后台、删除帖子或失去访问权限会清理相应的转场资源。

## 构建与验证

使用 Flutter 3.32.8、JDK 17 和 Android SDK 35。从源码根目录执行以下命令。媒体专项测试需要 FFmpeg。

```bash
bash build_experience_apk.sh
cd v0.3.12
flutter analyze --no-pub lib test tool/quality/plus28_gif_motion_test.dart
flutter test --no-pub -r expanded --concurrency=3 test tool/quality/offline_gif_*actual_test.dart tool/quality/offline_media_photo_motion_actual_test.dart tool/quality/offline0312_native_predictive_card_actual_test.dart tool/quality/offline0312_native_regrasp_actual_test.dart tool/quality/offline_route_video_guard_actual_test.dart
flutter test --no-pub -r expanded tool/quality/plus28_gif_motion_test.dart
RDFZ_GIF_EARLY_REVOKE=1 flutter test --no-pub -r expanded tool/quality/offline_gif_route_actual_test.dart
RDFZ_GIF_INDEX_REVOKE=1 flutter test --no-pub -r expanded tool/quality/offline_gif_frame_index_actual_test.dart
```

专项测试用 Flutter 引擎解码项目自带的竖版动图，按 8,333 微秒的虚拟时钟步长检查画面、阅读位置和动画方向。列表用例在帧已就绪后临时移走测试文件，验证两次交接均可在不重新打开文件的情况下继续播放。详情用例可用 CJK_FONT_DIR 和 RDFZ_ADVANCED_QA_DIR 输出中文画面，字体目录须有 NotoSansSC-Regular.otf 和 NotoSansSC-Bold.otf。设置 RDFZ_CAPTURE_TIMESTAMPS=1 可导出测试时间戳。

安装包为 Android arm64 离线体验包，版本码 28，应用 ID 仍为 campus.rdfz.forum.offline.preview.ux27。包内无签名私钥。未连接实体安卓手机，虚拟时钟和画面序列不能证明真机帧率。可在应用的「页面流畅度」中采样，检查快速开关大 GIF 时的 UI 线程与光栅耗时。
