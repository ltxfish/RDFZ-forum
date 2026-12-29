# 人大附中论坛 · 离线动效测试版 0.3.7+13（源码快照）

基于 0.3.5+11 和 0.3.6+12 离线版连续修改。保留原包名、离线数据格式、校园素材和许可。这是非校方运营的 Android 交互测试项目。

## 0.3.7 新增和修复

- 个人页把自己的新帖放在前面，转帖单独排序。发布后新帖轻微上移落位，保留旧行的状态。
- 发帖结果固定在状态栏下方。短于 140 毫秒的本机写入跳过加载提示，保存完成就显示实际结果。发帖和回复使用相同规则。
- 主题色用于主要操作和选中态。默认头像按账号配色，图片、视频、文件按钮分别用不同颜色，照片头像沿用原图。
- 设置页改为分组卡片，头像随滚动收起，图标与各行错开进场。底栏图标随选中位置轻弹。附件按钮展开时依次出现。
- 本次尚未重做搜索、收藏、私信和社群的全部内页，也没有逐个重绘所有功能图标。未在小米 15 Ultra 上测帧率或实测输入法。

## 从 0.3.6 保留的改动

- **侧滑返回**　手指拖动时，每帧只处理最新进度。大幅拖动后仍保留当前页面的一部分，方便反向拖回。松手确认或取消时会清掉待处理的进度。
- **回复栏**　班内讨论和帖子详情共用一个输入框。展开、输入和发送在同一行，长回复向上扩展。保存成功后提示自动消失，写入失败时保留草稿。中文输入法还在选词时不会提交。
- **登录**　校标落位后，校园图和昵称表单依次出现，进入论坛时衔接首页。选择「减少」或开启系统减弱动画可跳过主要转场。
- **全局外观**　「胶囊」「柔光」「极简」会改变底栏、频道、卡片和输入框等组件。在「外观」右上角点「背景」，可选纯色、渐变、校园图或相册照片。拖动浓度滑块时可预览正文和回复栏，松手后保存。

## 直接试用

构建并安装 arm64 APK，填写昵称即可进入带示例数据的论坛。无需短信、API 地址、服务器或联网。包名为 `campus.rdfz.forum.offline`，与原版分开安装和保存数据。

- 点首页右上角的调色盘。界面风格可在预览条上直接拖动切换。动效有灵动、轻快、减少三档。支持深浅色、跟随系统、自定义 HEX 颜色和字号。系统减弱动画优先。
- 左右滑动顶部频道，或拖底栏选中块，松手后切换。拖到中间「＋」松手会回到原页。轻点「＋」展开编辑器，点取消收回。
- 在「本班」发帖、回复、点赞和收藏。进入「收藏」可以查正文、作者、账号、分区、文件名，多个词用空格隔开。点帖子卡片取消收藏后，4 秒内可撤销。
- 试着切换页面后返回、快速反向切换、重启应用，检查阅读位置和设置。阅读位置在同次运行内保留。帖子、回复、收藏和外观写入设备存储。

## 离线范围

- 内容只保存在安装此测试版的设备上。选择全校投稿会把申请保存在本班，离线没有审核结果。私信与社群只用于本地演示，无法跨设备送达。
- 延续原工程的草稿和附件管理。视频改用 Android MediaPlayer 和 Flutter Texture，支持的封装及编码取决于系统。release 清单显式移除联网权限。debug 和 profile 保留 Flutter 开发调试所需权限。
- 卸载或清除应用数据会删除本地内容。测试签名由当前构建机生成，包内无签名私钥。其他构建机产生的同包名 APK 可能无法直接覆盖安装，请先保留需要的数据。
- 原工程的服务端适配器与协议文档留作参考。当前入口为 `v0.3.7/lib/main.dart`，不会创建在线会话或上传离线内容。

## 构建

使用 Flutter 3.32.8、Dart 3.8.1、JDK 17、Android SDK 35、Build Tools 35.0.0、NDK 27.0.12077973。第一次配置 SDK 和下载编译依赖可能需要网络。手机运行时无需网络。

在解压后的根目录执行 `bash build_apk.sh`，或用 Android Studio 打开 `v0.3.7` 子目录。终端也可直接执行以下命令。

```bash
cd v0.3.7
flutter pub get --enforce-lockfile
flutter analyze --no-pub lib test
flutter test --no-pub --concurrency=4
flutter build apk --release --no-pub --target-platform android-arm64
```

产物位于 `v0.3.7/build/app/outputs/flutter-apk/app-release.apk`。已备好依赖的环境也可使用 `flutter pub get --offline --enforce-lockfile`。GitHub Actions 支持手动运行 Offline Android beta，只生成测试包。

## 源码导览

| 改动 | v0.3.7 下的主要文件 |
| --- | --- |
| 头像与设置分组 | lib/widgets/visual/forum_color.dart、lib/settings/settings_privacy.dart |
| 发帖与结果提示 | lib/search_profile/profile_page.dart、lib/widgets/motion/send_result_feedback.dart、lib/compose_detail/compose_screen.dart |
| 离线入口和本地读写 | lib/main.dart、lib/data/models.dart |
| 首页、底栏、拖动与中断衔接 | lib/app/home_shell.dart、lib/widgets/x_bottom_nav.dart、lib/app/slots.dart |
| 编辑器展开、频道进场、互动与主题切换 | lib/widgets/motion 下的 compose_portal.dart、feed_wave.dart、reaction_motion.dart、theme_reveal.dart |
| 页面背景 | lib/theme/forum_backdrop.dart、lib/theme/x_theme.dart、Android ForumAttachmentImporter.java |
| 外观预览和偏好保存 | lib/settings/appearance_settings_page.dart、lib/theme/appearance_controller.dart、Android MainActivity.java |
| 本地视频 | lib/widgets/inline_forum_video.dart、Android LocalVideoPlayer.java |
| 回归测试 | test/offline_ui_test.dart、test/advanced_back_gesture_test.dart、test/offline_beta_test.dart 等 |

历史截图基准缺少对应参考图，已将旧采集工具移至 `tool/quality/legacy_golden_harness.dart`。文档中涉及旧版签名、联网、播放器及版本验证的说明仅供追溯。本版验证范围与真机检查步骤见压缩包根目录的 TESTS.md。
