# 人大附中论坛：iOS / 鸿蒙说明

Dart 代码（`lib/`）三端共用、不用改。唯一要逐端补的是原生通道
`campus.local`（read / save / photo / share）：安卓在
`android/.../MainActivity.java`，iOS 已补在 `ios/Runner/AppDelegate.swift`，
鸿蒙还需要在 ohos 工程的 ArkTS 侧照同样的四个方法实现一遍
（存储用 preferences，选图用 PhotoViewPicker，分享用系统分享）。

## iOS（已准备好）

- `ios/` 工程已生成，Bundle ID `campus.rdfz.forum`，显示名「人大附中论坛」，
  图标按安卓自适应图标的矢量标记重绘（黑底白标，1024 无透明通道）。
- 构建：把本目录推到 GitHub，在 Actions 里手动运行
  `build-ios-unsigned-ipa`（`.github/workflows/build-ios.yml`），
  在 macos runner 上用 Flutter 3.32.8 编出**未签名 IPA** 并作为 artifact 上传。
- 安装：未签名 IPA 不能直接装。用 AltStore / SideStore 以自己的 Apple ID
  自签（免费，7 天过期需续签），或用付费开发者账号走 TestFlight 发给同学。
- 注意：这份 Swift 通道代码是在没有 Mac 的环境里写的、没在本机编译过；
  第一次跑 workflow 若报 Swift 编译错误，把日志发回来即可修。

## 鸿蒙（还差工具链那一步）

- 鸿蒙 4.x 及更早兼容安卓，现有 APK 直接装。
- 纯血鸿蒙（NEXT / 5.0+）要 HAP 包：原版 Flutter 编不出来，必须用
  OpenHarmony SIG 维护的 flutter 分支（带 ohos 平台），配 DevEco Studio
  和与之版本对齐的 OpenHarmony SDK，在项目根目录执行
  `flutter create --platforms ohos .` 生成 `ohos/` 骨架，再
  `flutter build hap --release`。
- 生成骨架后还要在 ArkTS 侧实现 `campus.local` 四个方法（见上），
  否则帖子存不下来、选不了图。
- 签名/分发需要华为开发者账号（AGC 申请证书）；调试签名绑定设备，
  发给同学要走应用市场或邀请测试。网上没有现成的鸿蒙云构建服务，
  这一步没法像 iOS 那样蹭 GitHub 的 Mac runner。
