# 附中论坛 Plus27 源码交接

本包是离线测试版 0.3.12+27 的当前源码。可直接解压，不需要先应用补丁。以下路径相对于 v0.3.12。最后加入的是 X 式点帖进入，整包仍需真机验收。

## 当前代码

- 个人页的帖子、回复、媒体、喜欢四栏换成同一条动画时间线。去掉灰色水波块，按下时文字轻压，指示条在绘制阶段拉伸回落。空状态左右相邻滑动，快速反向接续当前位置。真实列表单独滑入，避免同时挂两份播放器。保留各栏滚动位置。主要代码在 lib/search_profile/profile_page.dart。
- 媒体栏先筛选有媒体的已授权原始记录，再按可见单元格生成显示数据。见 lib/app/slots.dart 与 lib/search_profile/sp_common.dart。
- 系统侧滑在高刷下按实际帧间隔拆分稀疏输入。2、3、4 帧分别等分，密集输入直接跟进，松手丢弃未画完的旧输入。保留居中缩页、阴影、取消回弹和重新接手。见 lib/widgets/motion/scene_motion.dart。设置的「页面流畅度」增加个人页切栏首帧分组。
- X 参考视频约 0.50–0.70 秒是点帖进入。详情从中心 1.15 倍收回到 1 倍并淡入，列表保持原位。1.15 是按录屏估算的初值。通过 lib/app/routes.dart 及 lib/compose_detail/post_detail_screen.dart 开启 threadEntrance，在 lib/widgets/motion/page_return.dart 中绘制并同步点击坐标。已完成入场后的返回仍走原有分支。分区列表自身的横向切换保留。

## 接下来要改和要验的地方

1. 优先对照 X 录屏，逐帧检查首页和浏览分区点进相同帖子。观察 0–100 毫秒新旧文字是否重叠太久，图片与回复栏是否同步，首帧是否空白。按结果微调 threadEntrance 分支的缩放幅度和淡入窗口。X 中底栏留在原处，当前论坛仍采用详情页自己的回复栏布局，暂未移植常驻底栏。
2. 覆盖中途按返回、左右边缘侧滑取消、快速重新接手、点图、GIF、视频转全屏及输入法弹起。若媒体出现双影，先检查 Hero 飞行与整页缩放是否叠加，保留原视频控制器和阅读位置。
3. 用真实 120 Hz 安卓设备分别采样个人页连点、首页进帖、分区进帖、侧滑和视频播放。设置和隐私 → 关于人大附中论坛 → 页面流畅度 → 采样 12 秒。记录 UI 与光栅阶段耗时、超过 8.33 毫秒的次数和显示刷新率。对照实际可呈现帧，不能用录屏帧率或构建次数替代。
4. 在加入 X 入场后的最终代码上重新跑全套回归，包含额外 400 帖和 400 回复。检查浅色、深色、轻快、减少动画和大字体。当前没有最终版真机帧率结论，也没有完成视频掉帧修复的验证。

## 已测数据的范围

Flutter 3.32.8，396 × 880 逻辑像素，DPR 2，模拟每步 8,333 微秒。个人页按回复、媒体、帖子、喜欢、媒体、帖子顺序连点。下表为加入最新 X 点帖效果之前的独立测试。空状态相邻滑动的最终版本包含单独绘制边界。抽样脚本为 tool/quality/plus27_motion_audit_test.dart。

| 指标 | Plus26 | Plus27 个人页修订 |
| --- | ---: | ---: |
| 六次切栏累计构建回调 | 7,686 | 1,092 |
| 六次切栏累计绘制回调 | 19,640 | 8,398 |
| 单帧构建峰值 | 182 | 130 |
| 系统每三帧送一次位置时的位移分配 | 61%、39%、0% | 各三分之一 |

以上属于 Flutter 测试环境，不能据此承诺手机稳定 120 帧。原始日志在包内 audit-plus27 目录，文件名中的 pre-x 表示加入 X 转场前。未附用户录屏、私钥、设备路径或 APK。

## 复测命令

在解压后的源码根目录运行 bash build_experience_apk.sh 可构建独立 arm64 测试包，需本机 Flutter 和 Android SDK。应用 ID 为 campus.rdfz.forum.offline.preview.ux27，与旧版独立安装。运行测试可用以下命令。

    cd v0.3.12
    flutter pub get --enforce-lockfile
    flutter analyze lib test
    flutter test --no-pub
    flutter test --no-pub -r expanded tool/quality/plus27_motion_audit_test.dart
    ROWS=400 flutter test --no-pub -r expanded tool/quality/plus26_navigation_audit_test.dart
    flutter test --no-pub tool/quality/offline0312_native_predictive_card_actual_test.dart tool/quality/offline0312_native_regrasp_actual_test.dart tool/quality/offline_route_video_guard_actual_test.dart
