# 附中论坛 Plus27 点帖入场复测

这份候选源码以原版离线测试包 0.3.12+27 为基础。解压即可使用，无需再应用 Plus26 的补丁。原始交接单保留在 `MOTION-PLUS27.md`。应用 ID、版本号和安装方式均沿用原版。两者没有独立的安装标识。

## 结论

首页和「浏览分区」进同一篇帖子时，列表都留在原位。首帧能看到原列表。原版在 83 毫秒左右仍能清楚看到两套文字，回复框的底边也超出了画面。候选版缩短了两层文字同时可见的时间，回复框更早完整进入画面。约 50 毫秒时仍能看到两层文字。

候选版只调整 `v0.3.12/lib/widgets/motion/page_return.dart` 的 `threadEntrance` 分支。保留中心锚点、1.15 倍起始缩放和现有路由时长。淡入窗口由路由时长的 82% 改成 48%，因而普通 210 毫秒入场的淡入时间由 172.2 毫秒缩短到 100.8 毫秒。缩放余量由平滑曲线改为剩余进度的三次方。按返回时可沿同一曲线逆行。完成入场后，返回和预测性侧滑继续使用原逻辑。没有修改视频控制器、图片共享元素动画、分区横向切换或底栏布局。

## 画面与数据

Flutter 3.32.8，Dart 3.8.1，逻辑视口 396 × 880，DPR 2，虚拟步长 8,333 微秒。浅色下分别从首页和浏览分区进入文字帖 s2 和图片帖 s1。两个入口的页面宽度曲线一致。

| 普通入场的采样值 | 原版 | 候选版 |
| --- | ---: | ---: |
| 约 50 ms 的详情不透明度 | 20.4% | 49.4% |
| 约 83 ms 的详情不透明度 | 47.5% | 92.2% |
| 约 83 ms 的页面缩放 | 1.098 倍 | 1.033 倍 |
| 约 100 ms 的详情不透明度 | 62.0% | 100% |
| 约 100 ms 的回复框底边纵坐标 | 889.43 dp | 864.97 dp |
| 回复框完整进入屏幕的首个可见采样点 | 125.0 ms | 58.3 ms |

不透明度按 8 位图层值取整。首帧 Flutter 会在屏幕外为共享元素测量布局，日志中零时刻的几何值不能视为已显示的详情页。回复框指 `discussion-input-outline` 的边框，以屏幕下沿 880 dp 为界，不含底部安全区要求。分区图片帖的共享图片从原来的位置飞到详情，约 50 至 83 毫秒会短暂遮住部分操作图标。对照帧中没有看到第二张相同图片。此现象在原版中也存在。

## 测试记录

| 检查项 | 原版 | 候选版 |
| --- | ---: | ---: |
| Flutter 静态检查 | 通过 | 通过 |
| 默认 test 目录 | 375 项通过 | 376 项通过 |
| Plus27 个人页与侧滑采样 | 4 项通过 | 4 项通过 |
| 额外 400 帖和 400 回复 | 通过 | 通过 |
| 预测性返回、取消重新接手、视频详情与全屏 | 7 项通过 | 7 项通过 |
| 图片、GIF、输入框和键盘专项 | 10 项通过 | 10 项通过 |
| 进帖场景与中断专项 | 12 项通过 | 12 项通过 |

候选版的默认测试多一项独立的像素回归，覆盖早期淡入、回复框边界、中途反向和已完成后的普通返回。进入帖子专项涵盖浅色、深色、轻快、系统减少动画、应用关闭动画及 320 dp 宽度下的 200% 字体。大字体场景测试文字帖，其余场景都覆盖文字帖和图片帖。原版先记录坐标，候选版另要求 100 毫秒时回复框完整进入屏幕。中断测试在 25、75、125 和 175 毫秒触发系统返回，检查原阅读位置，并验证左右侧滑取消后重新接手以及输入法占位。

两版个人页六次切栏均记录 1,092 次构建回调、8,398 次绘制回调，单帧构建峰值为 130。额外 400 帖和 400 回复的导航测试中，两版的构建和绘制计数相同。视频测试使用 FFmpeg 解码的本地素材和测试播放驱动，控制器与滚动位置在转场后保留。

## 如何复测

以下命令从解压目录运行。媒体专项需要 FFmpeg。在日志目录 `audit-plus27/entry-review/` 中，original 对应上传源码，candidate 对应本次候选版。旧版 audit-plus27 下带 pre-x 的文件仍是交接时的历史数据。

```bash
cd v0.3.12
flutter pub get --enforce-lockfile
flutter analyze --no-pub lib test tool/quality/plus27_entry_capture_test.dart tool/quality/plus27_reversal_test.dart
flutter test --no-pub -r expanded --concurrency=3
flutter test --no-pub -r expanded tool/quality/plus27_motion_audit_test.dart
ROWS=400 flutter test --no-pub -r expanded tool/quality/plus26_navigation_audit_test.dart
flutter test --no-pub -r expanded tool/quality/offline0312_native_predictive_card_actual_test.dart tool/quality/offline0312_native_regrasp_actual_test.dart tool/quality/offline_route_video_guard_actual_test.dart
flutter test --no-pub -r expanded tool/quality/offline_media_photo_motion_actual_test.dart tool/quality/offline_gif_route_actual_test.dart tool/quality/offline_0312_native_input_growth_actual_test.dart tool/quality/offline_0312_sheet_keyboard_test.dart
flutter test --no-pub -r expanded --concurrency=1 tool/quality/plus27_entry_capture_test.dart tool/quality/plus27_reversal_test.dart
```

如需导出中文画面，运行最后一行前设置 `CJK_FONT_DIR` 及 `RDFZ_ADVANCED_QA_DIR`。前者应提供 `NotoSansSC-Regular.otf` 和 `NotoSansSC-Bold.otf`，后者为截图输出目录。另可设 `RDFZ_CAPTURE_TIMESTAMPS=1` 导出虚拟时钟值。对照页使用本机 Noto Sans CJK SC 的常规和粗体字形。

## 验收边界

没有收到 X 原始录屏，无法逐帧核对参考视频 0.50–0.70 秒的细节。测试机未连接 120 Hz 安卓设备。这里的测试引擎画面、模拟进度与回调次数不能证明真机稳帧或视频不掉帧。候选参数可供体验，未做真机验收，未生成 APK。

真机复测可在「设置和隐私 → 关于人大附中论坛 → 页面流畅度」选择「采样 12 秒」。分别操作个人页切栏、首页进帖、分区进帖、侧滑和视频播放，记录显示刷新率、UI 和光栅耗时及各自超过 8.33 毫秒的次数。视频还需核对实际呈现帧。
