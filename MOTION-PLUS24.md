# 附中论坛 0.3.12+24 高刷测试版

本版基于提供的 +23 源码。Android arm64 离线测试包使用包名 `campus.rdfz.forum.offline.preview.ux24`，显示为「附中论坛·高刷测试」。它与 +23 分开安装和存储数据。请保留旧应用，卸载可能清除旧数据。不同包名的系统高刷许可可能不同。

## 在手机上对比切页

1. 在同一部手机上对比 +23 和 +24，保持省电模式、动效强度、亮度、系统高刷设置和页面内容尽量一致。如果手机有按应用设置高刷的功能，分别确认两个应用的设置。
2. 打开「设置和隐私 → 关于 → 页面流畅度」并点「采样 12 秒」。每次只测一种动作，例如反复切底栏，或反复进入同一个帖子并侧滑返回。约 13 秒后回到「关于」查看。第一次进入与预热后的重复切换建议分开测。
3. 120 Hz 每帧约 8.33 毫秒。构建和绘制两阶段可并行，不要把两列相加。P95 表示 95% 的样本耗时不超过这个值。一个样本可能两个阶段都超时，总超时帧只计一次。
4. 开始时的系统刷新率不代表整个采样期间的屏幕帧率。帧起点间隔取 Flutter 帧的 vsync 时间戳差值，含停顿。连续切页时，如果两个阶段大多在 8.33 毫秒内，但间隔中位数接近 16.67 毫秒，请进一步检查应用刷新策略、输入采样和系统合成。单靠这些数据无法断定锁帧。若某一列经常超时，优先在真机上用 Flutter DevTools 检查对应的 UI 或 Raster 线程。需要测量实际呈现时间时，再用系统跟踪核对。
5. 普通页面仍沿用原有 56% 进度换页的动效，侧滑返回仍保留原有卡片效果。如果每次都在同一位置出现突变但帧耗时正常，可用「动效强度 → 减少」进行对照。

## 改动

- 保留窗口级高刷请求。Android 11 起，使用 FlutterActivity 的渲染视图回调，向实际承载 Flutter 的 Surface 请求当前分辨率下系统报告的最高刷新率。Surface 重建时重新请求，开启省电模式时恢复系统默认。保留原有 Android 15 视图请求。系统有最终决定权。未改系统设置，未对视频解码 Surface 设置高刷。
- 底栏页面的位移动画和返回时的遮罩使用单独的绘制边界，静态内容与外层互相隔离。内容本身改变时仍会重绘。保留切换时长、触控区域和停用后台页的逻辑。
- 手动采样报告增加分阶段超时、P95 和帧起点间隔。采样数据只保存在本机内存。

## 验证结果与范围

Flutter 3.32.8 环境中，`flutter analyze --no-pub lib test` 未报告问题。完整 `test` 目录的 361 项测试通过。另跑的 Android 预测返回场景覆盖卡片、取消和权限变化。没有连接用户的 Android 真机，未测屏幕实际呈现帧率、GPU 耗时或功耗。

### 六次底栏切换

使用 `v0.3.12/tool/quality/plus24_tab_paint_test.dart`。相同测试夹具在 +23 和 +24 上依次跑旧、新、新、旧四轮。396 × 880、像素比 1，采用本地空记录初始化的 HomeShell，调用实际选择逻辑依次进入搜索、收藏、个人页、首页、个人页、搜索。按 8,333 微秒推进一次测试时钟。每次选择后的首帧单列，其余统计接下来的 29 次更新，两个版本各自两轮计数一致。

| Flutter paintChild 调用次数 | +23 | +24 |
| --- | ---: | ---: |
| 六次首帧合计 | 3,054 | 3,133 |
| 首帧后 174 次更新合计 | 20,372 | 1,899 |
| 其中非重绘边界子节点 | 19,325 | 1,722 |

后续更新的调用量减少约 90.7%，首帧调用量增加约 2.6%。单独保留外层或内层边界时，后续更新调用量分别为 4,190 和 18,081。计数由 Flutter 调试钩子 `debugOnProfilePaint` 提供，包含对子图层的合成调用。每次调用的实际成本不同，调用量变化不代表等比例耗时变化。此测试未覆盖重数据的首次加载。

另一个静态画布测试验证页面持续移动时，无内容变化的内层和外层绘制次数分别从 30 次降为 1 次（含首帧）。完整应用包含动态内容，因此以六次切换的结果为准。

## 重现

Flutter 3.32.8、JDK 17 和 Android SDK 35。源码保留仓库原来的 Android 调试签名配置。不同机器生成的测试签名可能不同。

```sh
bash build_experience_apk.sh
cd v0.3.12
flutter analyze --no-pub lib test
flutter test --no-pub --concurrency=3 test
flutter test --no-pub tool/quality/plus24_tab_paint_test.dart tool/quality/offline0312_native_predictive_card_actual_test.dart
```

## 参考

- [Android View.setRequestedFrameRate 的有效范围](https://developer.android.com/reference/android/view/View#setRequestedFrameRate(float))
- [Android Surface 帧率请求与系统决策](https://developer.android.com/media/optimize/performance/frame-rate)
- [Flutter 3.32.8 的 FlutterActivity 渲染视图](https://github.com/flutter/flutter/blob/3.32.8/engine/src/flutter/shell/platform/android/io/flutter/embedding/android/FlutterActivity.java)
- [Flutter RepaintBoundary](https://api.flutter.dev/flutter/widgets/RepaintBoundary-class.html)
- [Flutter 真机性能分析](https://docs.flutter.dev/perf/ui-performance)
- [Flutter FrameTiming](https://api.flutter.dev/flutter/dart-ui/FrameTiming-class.html)
