# 附中论坛 · 0.3.12+28 离线测试源码

[GIF 全屏转场、解码与复测](MOTION-PLUS28.md) · [上版点帖动效](PLUS27-ENTRY-REVIEW.md)

从源码根目录运行 `bash build_experience_apk.sh` 构建 arm64 体验包。动效 28 沿用动效 27 的应用 ID。相同签名可以覆盖升级，本地重新构建会使用本机测试签名。请保留原有数据。以下为历史版本记录。

---

# 人大附中论坛 · 0.3.12+22 体验候选

当前分支从已验证的 +21 修订源码独立派生。旧版本保留在原始提交/交付包中。此处是离线论坛客户端的体验评审版，不是已接入校园服务器的发布版。请从 [本次体验说明](UX-CHANGES.md)、[参考来源](UX-REFERENCES.md) 、[TG 与 X 的具体对照](TG-X-LEARNINGS.md)和[随包验收结果](UX-VALIDATION.md)开始。

**Android 安装边界**：可选命令 `./build_experience_apk.sh` 专门生成 `campus.rdfz.forum.offline.preview.ux22`，显示「附中论坛·体验版」。它与以前的 `.preview.r6fix`、`.preview.menu` 以及默认渠道是不同应用，不能读取或覆盖它们的本地记录；请不要卸载旧版。源码不含任何签名私钥，其他机器的本地测试签名不能保证覆盖同包名的已安装应用。原默认构建脚本和 CI 保留原有渠道，不会悄悄改包名。

**适配边界**：下述 UI 验证是在 Flutter 软件引擎中操作实际页面，不等于 Android 真机稳定帧率或 iPhone/Xcode 原生安装测试。发布、回执和图片授权等验证使用受控测试数据，不代表校方服务在线。

---

## 以下为 +21 及更早版本的历史文档

# 人大附中论坛 · 0.3.12+21 离线测试版

本轮继续维护 0.3.12 离线测试版：修复已有交互与本地数据问题、改善性能和设置动效，并添加 iOS 工程源码适配。不接入新后端，不提供真实校方账号、在线发帖或消息送达。本项目不是校方运营服务。

## 当前构建与安装边界

- 本源码的 Android 正式默认包名仍为 `campus.rdfz.forum.offline`；原 Gradle 并行安装开关、预览后缀 `.preview.menu`、CI、权限与依赖锁不变，并非同一份源码默认生成 `.preview.r6fix`。
- 若另行交付使用历史 `.preview.r6fix` 渠道的 Android APK，该产物只在隔离构建副本中受控修改包名后缀及应用显示名称；发包前需核对包名、签名证书和版本码。仅当证书、包名均与原安装版一致且版本条件满足时才可覆盖，不据文件名或版本号承诺升级。若不满足，请保留旧版和本地数据，勿为安装而卸载旧版。
- 不分发签名私钥、证书私密材料或 Apple 凭据。源码可独立构建；其他环境自动生成的测试签名未必与此前签名相同。
- iOS/iPadOS 工程的部署目标为 14.0，bundle ID 为 `campus.rdfz.forum.offline.ios`。这是源码级适配；Mac/Xcode 原生编译、模拟器、原生测试、签名及 iPhone/iPad 安装仍须实证。详细验证步骤见 `v0.3.12/ios/README.md`（从应用根目录阅读时为 `ios/README.md`）。
- 本轮最终测试、性能采样及是否生成 APK 以实际交付验证记录为准。Linux 软件渲染/Flutter 交互测试不代表手机刷新率或实测掉帧；不把 iOS 静态检查当作原生测试通过。

## 历史记录：0.3.12+18 及此前版本

以下保留原项目说明供查阅。其中的构建产物、安装名称、版本号和当时的测试细节均属于历史记录；当前安装边界以上文及实际交付记录为准。

基于 0.3.11+17 离线版，非校方运营。使用本机昵称和示例数据，不需要注册或联网。

## 安装与本地数据

安装 arm64-v8a 版后，打开「附中论坛 0.3.12」。新版测试签名与 0.3.11 不同，因此采用独立的 Android 包名 `campus.rdfz.forum.offline.preview.menu`。两版可以同时安装，帖子、附件、收藏和本地设置各自独立。请保留旧版及其数据。

源码不含签名私钥。自行构建将使用构建机的测试签名。

## 0.3.12 发现页三点菜单

在发现页找到「校园摄影」，点击右边的三点按钮。菜单从三点处展开，阴影逐渐加深，图标和文字分两步出现。点空白处或按返回键，菜单沿原路径收回。展开途中也能直接收起。下方空间不足时，菜单会优先向上展开。

「搜索相关帖子」在收起后打开对应的搜索结果。「复制名称」复制分区或社群的名称。直接点击卡片仍可打开原来的内容。按压三点只点亮按钮自身。

菜单跟随深浅色和动效强度。默认「灵动」有轻微回弹，「轻快」用更短的过渡，「减少」或系统关闭动画时立即切换。这次改动仅覆盖发现页的分区和社群菜单。

## 0.3.11 返回动效

- **返回键和顶部箭头**　参考 GPT 录屏，当前页短距离向右移并逐渐淡出，上一页从左边回到原位。两页共用同一条时间线。深色、浅色分别使用当前主题背景。
- **系统侧滑**　在支持预测性返回的 Android 设备上，手指滑动时跟随系统进度。中途松手取消时回到原位，确认时从当前位置收尾。保留输入法、草稿保护和媒体查看器的返回逻辑。
- **减少交接时的绘制**　首次打开页面时提前准备静态内容。切换时只把可见页交给屏幕绘制。首页重新显示时，如果数据没有变化，跳过额外的数据通知。
- **搜索和标签页**　退出搜索结果或从其他标签页返回首页时，内容区短距离回位，底栏位置保持不变。

## 0.3.10 录屏修复

- **班内讨论**　空回复提示上方只放一个 (・ω・)。详情和半屏讨论共用样式，读屏只朗读「还没有回复」。无讨论权限时保持原有权限提示。
- **滑动**　滑动时暂缓新视频自动播放。当前的静音视频在短距离折返时保留播放，划出视口便释放。滚动只沿渲染树计算一次裁剪位置。详情页滚动时，顶部分隔线独立更新。
- **竖屏视频**　详情居中，列表保留左对齐。新导入的论坛视频在导入时记录显示尺寸，首帧前按原比例占位。旧文件继续使用缓存与播放器读出的尺寸。全屏过渡只改变背景和关闭按钮的透明度。
- **导航**　发现页和搜索结果为状态栏留出固定空间。首页松手后，停在半路的顶栏自动展开或收起。支持高刷的 Android 设备在应用回到前台时请求同分辨率的高刷新率，省电模式下使用系统默认值。最终刷新率由系统决定。
- 本轮录屏核对、测试方法和边界见根目录 TESTS.md。之前版本的记录保存在 docs 中。

## 保留的互动

- **视频**　竖屏卡片保留原比例，左下角显示播放状态和剩余时间，右下角控制声音。点画面进全屏，可拖进度、改倍速、横屏、点赞和收藏。向下轻拉回弹，拉过阈值返回。全屏和列表共用播放器。
- **点赞**　开启「灵动」动效后，爱心会先收拢再弹起，彩环向外散成七对短暂的光点。连续取消立即收回，系统关闭动画时直接更新状态。
- **详情与私聊**　修正内置图片的加载路径。未记录联系请求时，输入内容后的按钮先记录请求并保留草稿，再次点击才保存。私聊视频仍须手点播放，图片可显示小预览。
- **性能**　视频控制指令交给 Android 独立线程，拖动进度只更新进度控件，减少设置入场和私聊打字时的重建。独立开发性能测量保留分阶段超时次数、超过两倍预算的帧数和最慢阶段出现时间，不再在普通设置中展示。

## 其他功能

- **搜索**　进入「发现」，按点赞和转帖查看本机公开帖的前三名。输入「社团 明信片」或「@focus 明信片」试试联合匹配，也可以查附件名。输入时可直接查看匹配的帖子。热门、最新、用户、媒体和社群有独立结果页。不会把班级私有、待审核或社群内的帖子加入全局搜索。
- **收藏**　输入正文、作者、账号、分区或文件名。可在匹配结果中按图片、视频、文件、文字筛选，或按最新发布、点赞最多排序。筛选项显示符合条件的帖子数，同一帖如有多类附件可计入多项。清空关键词与重置全部筛选是两个独立操作。保留了取消收藏后的撤销。
- **私聊**　从个人菜单打开私聊，按联系人昵称、账号查找。可分别查看草稿、含待发送消息的会话及示例联系人。列表不展示私聊正文和草稿内容。对话按日期分组，所有消息均留在本机，没有送达、同步或自动补发。
- **社群**　可分别查看自己创建的社群、加入的社群和可加入的本机目录。搜索目录只匹配名称、简介。加入成功后才会显示成员和帖子。退出、屏蔽、清除等操作仍按原有规则生效。
- **交互与外观**　功能图标有独立配色，选中态使用自定义主题色。横向滑动可查看更多分类。筛选按钮选中时缩放并自动滚入视野，系统减弱动效和应用「减少」档会关闭这些过渡。

## 在手机上检查高刷表现

普通用户设置不再暴露帧耗时诊断入口；开发和自动化测量仍保留（见 `test/frame_sampling_test.dart` 和 `tool/quality`）。真机检查应在开发工具中使用相同刷新率、相同操作路径和独立采样。

页面使用系统在开始时报告的刷新率计算单帧预算。例如 120 Hz 对应约 8.33 ms。分别统计 Flutter 构建和栅格化阶段的 P95，只要任一阶段超预算，该帧就计一次。动态刷新率可能变化。采集不会主动制造连续绘制帧，静止页面样本数可能很少。实际显示帧率和掉帧需要在真机上另行核对。建议在同一设备、同一刷新率和亮度下重复同一操作，分开比较首轮与预热后的结果。

## 构建

Flutter 3.32.8、Dart 3.8.1、JDK 17、Android SDK 35、Build Tools 35.0.0、NDK 27.0.12077973、CMake 3.22.1、Gradle 8.12。第一次下载工具和构建依赖时需要网络。应用的 release 清单移除了联网权限。

在压缩包根目录运行 `bash build_apk.sh`，或用 Android Studio 打开 `v0.3.12`。脚本和手动触发的 GitHub Actions 默认生成预览渠道安装包。以下是等效的终端命令。

```bash
cd v0.3.12
flutter pub get --enforce-lockfile
flutter analyze --no-pub lib test
flutter test --no-pub --concurrency=4 test
ORG_GRADLE_PROJECT_parallelInstall=true flutter build apk --release --no-pub --target-platform android-arm64
```

产物在 `v0.3.12/build/app/outputs/flutter-apk/app-release.apk`。为兼容原开发流程，Gradle 未指定 parallelInstall 时仍使用原包名。已有原签名环境时，在根目录运行 `ORG_GRADLE_PROJECT_parallelInstall=false bash build_apk.sh` 可构建原包名版本，能否覆盖安装仍取决于签名。项目不分发任何私钥。

## 主要源码

| 部分 | v0.3.12 下的文件 |
| --- | --- |
| 入口与本地存储 | lib/main.dart、lib/data/models.dart |
| 发现页菜单及入口 | lib/widgets/motion/discovery_menu.dart、lib/search_profile/search_page.dart |
| 菜单回归与画面导出 | test/discovery_menu_test.dart、tool/quality/menu_preview_test.dart |
| 普通页面返回 | lib/widgets/motion/page_return.dart、lib/widgets/motion/scene_motion.dart |
| 首页和搜索返回 | lib/app/home_shell.dart、lib/app/forum_scope.dart、lib/widgets/motion/shell_motion.dart、lib/search_profile/search_page.dart |
| 返回测试与预览 | test/return_motion_test.dart、test/scene_retained_paint_test.dart、tool/quality/back_timing_test.dart、tool/quality/back_preview_test.dart |
| 播放器 | lib/widgets/inline_forum_video.dart、lib/widgets/video_post_actions.dart、android/app/src/main/java/campus/rdfz/forum/LocalVideoPlayer.java |
| 点赞 | lib/widgets/motion/reaction_motion.dart |
| 视频和图片回归 | test/scroll_reversal_test.dart、test/motion_video_regression_test.dart |
| 搜索 | lib/search_profile/search_page.dart |
| 收藏与页面入口 | lib/pages/saved_posts.dart、lib/app/slots.dart |
| 私聊 | lib/direct_messages/direct_message_pages.dart |
| 社群 | lib/pages/groups_bookmarks.dart |
| 公共控件 | lib/widgets/visual/discovery.dart |
| 开发帧耗时采样 | tool/quality/developer_frame_sampling.dart、lib/widgets/motion/motion_frame_audit.dart |
| 验证与预览 | test/offline_discovery_test.dart、test/frame_sampling_test.dart、tool/quality/offline_motion_test.dart |

原项目的 MIT 许可、校园素材和服务端适配代码均保留。本版没有启用真实账号或服务器。历史文档中的旧版本信息不适用于当前构建，本轮验证范围见根目录 TESTS.md。

### 自行构建独立体验版时
运行 `./build_experience_apk.sh` 前，把 `ANDROID_HOME` 或 `ANDROID_SDK_ROOT` 指向本机装有 Android Build Tools 35.0.0 的 SDK。若找不到 `aapt` 或 `apksigner`，脚本将明确失败，不会将未核包名和签名的文件报告为可交付。
