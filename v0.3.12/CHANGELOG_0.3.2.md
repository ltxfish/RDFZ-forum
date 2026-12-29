# 0.3.2（versionCode 6，覆盖安装 0.3.1）

Ramirez 自己改的 3 个文件（rdfz-splash-fix 补丁），原样放入，未为编译改动：

- **开屏 `lib/splash/splash_reveal.dart`**：重写动画。停顿 150ms → 轻微收缩到 0.86（200ms）→ 放大穿出 380ms（人标对数插值放大到 16×，外圈同时放大 3.5×，黑底/圆环/人标依次淡出，不闪白）；首页同时从 1.06 缩放归位。第 0 帧尺寸改用与原生启动图 splash_mark.xml（288dp）一致的固定 dp，避免交接跳帧。取代 0.3.1 的“40× 放大 + 圆环镂空开洞 + 硬切”。
- **主题 `lib/theme/x_theme.dart`**：按下高亮改为 `XColors.pressed`，并关掉水波纹（`NoSplash`），即 X 的按下变色效果。
- **帖子 `lib/widgets/post_tile.dart`**：点赞时加轻震动反馈（`HapticFeedback.lightImpact`）。

其余代码、素材、签名与 0.3.1 相同。
