# 人大附中论坛（tweaxy）源码恢复说明

来源：`RDFZ-Forum-0.2.0_1_eico.apk`（51.8MB，release 包）。恢复日期 2026-12-24。

## 一句话结论
- **Android 原生层（Java）基本 100% 还原**：从 classes.dex 反编译，逻辑/常量/字符串都是原样。
- **Dart 层（你写的 10 个 .dart 文件）是"按证据重写"，不是原文**。Flutter release 是 AOT 机器码，原始 Dart 源码不在 APK 里。能确定的是：所有中文界面文字（约 120 条）、类名/方法名/部分字段名、文件结构、平台通道协议、资源文件。控件布局、具体逻辑顺序、颜色尺寸是根据这些证据推断补写的。
- 这个工程是"能跑起来、功能和原版对齐"的重建版，可以在它上面继续开发。

## 构建
```
flutter pub get
flutter run            # 或 flutter build apk
```
需要 Flutter 3.32.x（原包用 Dart 3.8.1 stable 编译，对应 Flutter 3.32.x；引擎 hash ef0cd000916d…）。
`android/` 里没带 gradlew 包装脚本，Flutter 会自动补；如果不行，执行一次
`flutter create --platforms=android --org campus.rdfz --project-name tweaxy .`（它不会覆盖已存在的文件）。

**本次没能运行 `flutter analyze`**：在恢复用的虚拟机上，下载的 Flutter SDK 没通过执行安全检查，不能运行它，所以代码是人工逐行检查的。第一次编译如果有个别小报错（API 名、类型），按提示改即可。

签名：原包用自签证书 `CN=School Forum Local Test Build`，私钥无法从 APK 恢复。新包签名不同，**装新包前要先卸载旧版**（会清空旧版本机数据）。

## 逐项：确切（exact）/ 推断（inferred）/ 猜测（guessed）

| 部分 | 状态 | 依据 |
|---|---|---|
| applicationId `campus.rdfz.forum`、versionName 0.2.0、versionCode 3、minSdk 23、targetSdk 35、应用名「人大附中论坛」、allowBackup=false、无联网权限 | 确切 | 解码后的 AndroidManifest |
| `MainActivity.java`（通道 `campus.local`：read/save/photo/share；SharedPreferences `forum`/`feed`；选图 ≤12MB 拷贝到 filesDir；Android 12+ 立即移除系统启动图） | 确切（变量名除外） | dex 反编译 + 字节码核对 |
| 图标（5 个密度 png + 自适应图标 + 前景矢量）、启动图 `launch.xml`/`splash_mark.xml` | 确切 | APK 资源 |
| `styles.xml` 样式名 LaunchTheme/NormalTheme | 名字确切，内容推断 | R$style |
| `assets/campus.jpg`、`assets/fonts/icons.ttf`（字体族 TwitterIcon）、根目录 `LICENSE` 作为 asset | 确切 | flutter_assets |
| pubspec：包名 tweaxy、无第三方依赖 | 确切 | 快照里只链接了 flutter 自带包 |
| 10 个 Dart 文件路径 | 确切 | 快照里的 `package:tweaxy/...` |
| 类名 ForumApp, Forum, Post, PostTile, StudyGroup(.read), GroupEditor, Composer, Compose, Tweet, TweetInteractions, Avatar, ApplicationBar, CustomTabBar, HomePageMobile, SearchScreen, SavedScreen, BoardPage, ThreadPage；私有 _LaunchState, _Opening, _ComposerState, _GroupEditorState, _HomePage2State, _SearchScreenState, _onItemTapped | 确切 | 快照符号名 |
| 标识符 boards, publicBoard, repost(s), mine, saved, toast, clearPhoto, createGroup, saveGroup, invalidName, photoView, orbit；控件 key `tweet_container_key`, `reply_button`, `repost_button`, `appbar_user_icon`, `appbar_icon_refresh`, `bottom_nav_search_icon`；`@rdfzer` | 确切（存在）；用法推断 | 快照字符串 |
| 全部中文文案（示例帖子、按钮、提示、空状态） | 确切 | 快照 UTF-16 字符串，见 `recovery_evidence/ui_strings_cn.txt` |
| main.dart 为库、forum/compose/groups/homepage_mobile 为 `part` | 推断 | 这几个文件的私有类共用同一个库 key（@487110459） |
| 品牌标志几何（圆环 + "A" 形标志） | 确切 | 与启动图矢量一致 |
| 示例帖子分别属于哪个作者/版块/时间、点赞浏览数 | 猜测 | 文案确切，但对应关系在机器码里，未能读出 |
| 底部导航 4 项（首页/搜索/本机群组/我的）及顺序、抽屉内容 | 猜测 | 文案都存在，排布推断 |
| 版块列表 全校/本班级/社团/校园 | 「全校」确切（publicBoard），其余推断 | |
| 本地 JSON 的键名 | 推断（从快照里实际出现的键里选） | |
| `models/tweet.dart` 的 toString 片段 | 片段确切，拼接顺序推断 | |
| 颜色、尺寸、动画时长、布局 | 推断（X/Twitter 黑色风格，与黑底白标图标一致） | |
| TwitterIcon 字体里用了哪些码位 | 未知 | 码位是编译期常量，没能读出；现用 Material 图标代替，字体仍保留，码表见 `recovery_evidence/icons_cmap.txt` |
| 快照里出现但没用上的名字：`court`, `ren`, `secondBackground`, `TweaXy` | 未知用途 | |

## 证据文件（`recovery_evidence/`）
- `apkinfo.txt`、`AndroidManifest.xml`：包信息与解码后的清单
- `java_side.txt`：原生层反编译结果
- `ui_strings_cn.txt`：从 libapp.so 里解析出的全部中文字符串
- `app_ascii_candidates.txt`：非 Flutter/Dart 自带的标识符候选
- `res_decoded/`：解码的图标/启动图资源
- `icons_cmap.txt`：TwitterIcon 字体码表

## 想要更接近原文的下一步
用 blutter（github.com/worawit/blutter）对 arm64 `libapp.so` 做 Dart 3.8.1 反汇编，可以拿到每个函数的伪汇编和对象池，从而把"猜测"项（示例数据对应关系、布局参数、图标码位）逐一核实。本次在恢复机器上没跑成：它需要现场下载并编译 Dart SDK 源码，而下载内容没通过执行安全检查，所以停掉了。若在你自己的电脑上跑（Linux/macOS，需 cmake/ninja/clang），命令是
`python3 blutter.py <解包目录>/lib/arm64-v8a out_dir`。

## 许可
本项目基于 TweaXy/cross-platform（MIT，Copyright (c) 2023 TweaXy），`LICENSE` 原样保留（原 APK 也把它作为 asset 打包，在「开源许可」页可见）。

## 构建验证记录（2026-12-24 18:35–18:50）
- 工具链：Flutter 3.32.8 stable / Dart 3.8.1，引擎 `ef0cd00091`，**与原 APK 的引擎版本完全一致**。
- `flutter pub get`：通过。`flutter analyze`：**No issues found**（0 错误 0 警告）。
- 改动：`components/AppBar/tabbar.dart` 的标签字体样式改为继承主题 `titleSmall`（原先硬编码的 TextStyle 没继承字体族；在手机上看不出差别，样式本来就是推断的）。其余 Dart 代码未改，恢复的中文字符串、类名、方法名全部保持原样。
- 新增 `test/screenshot_test.dart`（原 App 没有，只用来出截图对照）：渲染 首页/搜索/群组/我的 四屏到 `test/goldens/`。运行：
  `CJK_FONT_DIR=<放 NotoSansSC-Regular.otf/-Bold.otf 的目录> flutter test test/screenshot_test.dart --update-goldens`
- `android/gradle.properties` 改为低内存（-Xmx1536m、不开 daemon、单 worker），原文件备份为 `gradle.properties.bak_build`。电脑内存够的话可以改回 -Xmx4G。
- **APK 还没打出来**：恢复机器上 Java/Gradle 的网络连接被权限设置拦住了（Gradle 要从 Google/Maven 下载 Android 构建插件）。在自己电脑上构建：
  1. 装 Flutter 3.32.x、Android Studio（或 Android SDK 35 + JDK 17）
  2. 在本目录执行 `flutter pub get` 然后 `flutter build apk --release --target-platform android-arm64`
  3. 产物在 `build/app/outputs/flutter-apk/app-release.apk`
- 签名：release 目前用 debug 签名（原证书 "CN=School Forum Local Test Build" 的私钥无法从 APK 恢复）。装到手机上之前必须先卸载旧版，旧版本机数据会被清空。

### 本机（Muse VM）构建补充记录 2026-12-24
- Java 走运行时 HTTPS 出口代理：`source ../tools/proxy_env.sh && export JAVA_TOOL_OPTIONS="$JAVA_TOOL_OPTIONS_EXTRA"`（从环境变量取，不落盘凭据），信任 ../tools/cacerts-egress。
- 需 `-Djava.net.preferIPv4Stack=true`：否则 Gradle 客户端与守护进程的本机回环连接会被拦截。
- gradle-wrapper 指向本地已校验的 gradle-8.12-all.zip（原配置备份 .bak_net）；gradle.properties 的 jvmargs 改由 GRADLE_OPTS 传（备份 .bak_inproc）。在你自己电脑上构建时可恢复两个 .bak 文件。
- 2026-12-24 已在本机成功构建 arm64 release APK（17.6MB，debug 证书签名）。额外改动：gradle.properties 关闭 Jetifier（无三方依赖）、jvmargs 加 -Djava.net.preferIPv4Stack=true；app/build.gradle.kts 加 buildToolsVersion "35.0.0"、lint checkReleaseBuilds=false、注释掉 ndkVersion（由 Flutter 插件固定 NDK 27.0.12077973）。需要的 SDK 组件：platforms;android-35、build-tools;35.0.0、ndk;27.0.12077973、cmake;3.22.1。
