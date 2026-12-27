> 历史开发夹具说明：下文介绍旧离线体验。当前正式构建默认使用服务端认证入口；服务接入、构建和当前验收以仓库根 README 与本目录 BACKEND-INTEGRATION.md 为准。不会自动加载或上传下述旧测试账号数据。

# 人大附中论坛 0.3.3

Flutter 3.32.8 / Dart 3.8.1，Java 17，Android SDK 35，arm64-v8a。包名 `campus.rdfz.forum`，versionCode 8。基于 MIT TweaXy/cross-platform 的独立非官方单机校园社区体验项目。

## 本机测试

从本目录运行：

```bash
flutter pub get --enforce-lockfile
flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings
mapfile -d '' suites < <(find test -type f -name '*_test.dart' ! -name '*golden*' -print0 | sort -z)
flutter test --no-pub "${suites[@]}"
```

截图基线与设备 CJK 字体相关，旧版 golden 不能作为新版界面验证。仅在明确审阅新截图后于隔离工作副本运行 `CJK_FONT_DIR=/path/to/noto-sc flutter test test/golden_harness_test.dart --update-goldens`。不可将更新 golden 等同于通过回归测试。

## 短视频与媒体体验

- 发帖页面点击「添加视频」从 Android 系统文件选择器导入本机视频。支持 MP4/MOV/WebM 等系统可识别的视频容器，视频不超过 128 MiB、3 分钟，长边不超过 4096 像素、总像素不超过 3840×2160（包括常见 20:9 竖屏）；图片不超过 40 MiB，独立文件不超过 128 MiB。视频与图片互斥，替换需真实确认并保留原草稿直到确认；发帖和私聊支持实际复制进度、取消、失败、真实保存和明确的本机待连接状态。文件复制至应用私有存储并验证媒体元数据，不申请全盘读取权限，不联网传输；实际硬件解码能力不由容量上限保证。
- 信息流与帖子详情使用锁定版本官方 `video_player`，默认静音、达到可见比例及短暂停留后自动播放。全应用最多一个播放器；快滑跳过、离屏、切换页面/打开抽屉或后台时取消或释放，减少动态效果设置下需手动播放。点按播放/暂停、静音、全屏按钮；全屏与信息流共用单播放器协调器，返回可衔接播放进度。发帖草稿预览需手动播放；媒体网格点击视频条目进入实际帖子，而不并行创建解码器。
- 图片沿用原文件，展示时按尺寸限制解码像素。短视频和照片共用受控媒体管理，失败的草稿/删除操作不造成原文件被过早清理。全校候选视频必须人工复核。

## 跟手动效与渲染策略

- 快速反向、连续触摸与取消不重启动画到初始位置；详情横向前后景协同、发布页垂直进入；返回继续使用框架交互手势/导航保护。顶部频道与底部实际选择同步，滚动栏按手指位移跟随、释放弹簧归位；减少动态效果时去除非必要位移与自动播放。
- 顶栏、底栏、发布按钮使用 render transform，焦点/语义门禁只在可见边界变化时更新。触控染色及回弹为纯绘制，未触碰时不创建动画 ticker。帖子列表顺序不变则保留 ListView，未变的可见帖子保留原组件，只刷新真实变动与授权状态。图片从点击的真实卡片做保持比例的 Hero 飞行，短拖取消回弹、长拖关闭；不同列表的同一帖不会共用冲突的 Hero tag。
- 视觉保留学校居中标志与极简黑底；天空蓝选中、主按钮沉蓝、青绿班级、琥珀候审、玫红喜欢与危险红仅表示功能和状态，同时保留文字/图形提示、可访问触控区和精确计数。
- 高频点赞、收藏、关注保存仅合并**未开始的等待快照**，关键发帖、删除、审核、资料等仍为独立耐久提交。大文档编码/解码后台执行，小文档避免额外 isolate 成本；媒体删除以已提交数据及当前引用、草稿验证为准。

测量详见 [tool/quality/SILKY-PROTOCOL.md](tool/quality/SILKY-PROTOCOL.md) 和 [tool/quality/README.md](tool/quality/README.md)。宿主测试的控件构建次数、合成 60/90/120Hz 手势节奏与 debug 计时**不是 Android 真机 FPS、实际 raster 耗时或高刷保证**。真机 profile / Android FrameTimeline 仍须实测。

## APK 构建、签名和升级

1. 配置 Flutter/Java/Android SDK，确保 `android/gradlew` 可执行。
2. 在仓库根的 `keys/debug.keystore` 放入**已有可升级的匹配签名**（当前 Gradle 配置的 alias 为 androiddebugkey，使用开发签名约定的密码）。绝不提交密钥。不知道既有签名时，不要把新建 key 误当成升级兼容 key。
3. 运行 `flutter build apk --no-pub --release --target-platform android-arm64`，APK 位于 `build/app/outputs/flutter-apk/app-release.apk`。
4. 用 `apksigner verify --print-certs` 和 `aapt dump badging` 校验实际 APK，比较新旧证书 SHA-256；上传时附 SHA-256 文件校验和。

GitHub Actions 仅手动执行，stable 模式需配置上述原密钥 Base64 Secret；preview 模式通过 rdfzPreview=true 使用独立包名 campus.rdfz.forum.preview 和「人大附中论坛（测试）」名称、一次性签名，能与原正式应用并存；数据隔离且不同签名仍不能覆盖其他 preview。不要卸载原应用。稳定开发签名不是生产发布安全方案；上生产之前需迁移到独立安全密钥管理流程。

## 数据与审核边界

当前只有本机状态，本班发帖不经发布审核；面向全校的投稿先留存班内，再进入审核队列。没接可信服务则保持待审；图片、视频与不能确认的结果转人工。班内评论不自动公开。真正多人部署需要服务端可信时间、班级成员权限、授权与脱敏以及人工复核/申诉接口，不能信任客户端的放行字段或把本机审核逻辑当作线上授权。

## 此次真机反馈迭代

最终完整版本、实际验收、源码指纹及 APK 签名状态见仓库根 README。VALIDATION.md 与 ADVANCED-PREVIEW.md 是此前独立候选的历史验证，不是本次最终 APK 性能或测试结论。
