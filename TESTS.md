# 附中论坛 0.3.12+18 · 发现页菜单测试

## 录屏对应位置

1000019791.mp4 约 0.54–0.83 秒和 1.8 秒处，点击「校园摄影」右侧三点，菜单与下一张卡片重叠，边界和阴影不易分辨。此版本针对分区、社群卡片的同一处入口，保留 0.3.11 的整页返回和视频逻辑。

## 动效与交互

- 菜单的起点取按钮在窗口中的实际中心，按可用空间决定上开或下开。圆角轮廓、裁剪区域和内容缩放共用路由动画进度，绘制阴影时同时调整高度和透明度。
- 按钮和卡片分别响应点击。选择项目时，菜单先收起，再进行搜索或复制。点空白处、系统返回或展开途中取消都不触发菜单操作。
- 「灵动」完整展开 282 ms，收起 198 ms。「轻快」分别为 180 ms 和 146 ms。使用「减少」或系统禁用动画时两个时长均为零。
- 测试覆盖按钮中心、以约 8.33 ms 步长推进的连续展开、布局尺寸、中途返回的连续性、浅色投影和关闭后像素恢复、320 dp 宽度和两倍字号、上开菜单、复制与卡片点击分离、反复取消及动效偏好。

## 检查与复现

在 v0.3.12 目录下准备 Flutter 3.32.8 依赖后执行以下命令。

```bash
flutter analyze --no-pub lib test tool/quality/menu_preview_test.dart
flutter test --no-pub test/discovery_menu_test.dart test/scroll_reversal_test.dart test/offline_beta_test.dart
flutter test --no-pub --concurrency=4 test
```

菜单及相关回归 22 项通过，全套 346 项测试通过。静态检查通过。Android arm64-v8a 离线安装包已通过 APK 签名和 zipalign 对齐验证，无 INTERNET 权限。使用新的测试签名和包名，旧版可以保留。

## 预览

4.5 秒 MP4 包含深色菜单展开、点空白收回、展开中途取消、浅色展开及搜索跳转。画面来自运行中的 Flutter 组件，分辨率 792 × 1720。按测试时钟每 8333 微秒推进一次动画，导出 540 帧，以 120 帧/秒编码。深色完整展开的第 42–75 帧、关闭的第 144–167 帧分别有 34 和 24 个不同画面。帧号从 0 开始。静止区间使用重复静帧。没有在 Android 真机上测量实际刷新率或掉帧。

如需重新生成，设置 FLUTTER_ROOT 指向 Flutter SDK，CJK_FONT_DIR 指向包含 NotoSansSC-Regular.otf 和 NotoSansSC-Bold.otf 的目录，MOTION_DIR 指向空目录，然后运行 `flutter test --no-pub tool/quality/menu_preview_test.dart`。将目录内的三个数字编号 PNG 按 120 帧/秒编码即可。
