> 此分支另含 [0.3.12+23 离线动效测试版](MOTION-PLUS23.md)。运行 `bash build_experience_apk.sh` 可构建独立安装包。以下说明适用于原有的联网版。

# 人大附中论坛 · 可接服务端的 Flutter 前端

非校方运营的校园社区客户端，基于原项目及 TweaXy/cross-platform（MIT）。源码版本 0.3.3+9。本版保留纯黑白、人大附中人标、可自定义强调色、教师蓝书/领导金盾、按压跟随轮廓和连续动效。开发测试数据不再作为正式账号或发布结果：**正式入口只接受已配置服务的真实认证与业务 ACK**。

## 状态与接入

仓库没有现网 API 地址或已确认的服务协议。客户端采用可注入的 CampusBackend 与严格 typed repository，附一套 **拟议 RDFZ v1 契约**，方便接到你实际服务器。它不是已部署服务，不能声称已发送真实短信或实现校园审核/跨设备送达。

- 只有服务端真实受理验证码请求才倒计时，实际验证响应提供账号、班级、角色、能力与令牌；无服务配置时登录不可用，不发送个人资料、不进入示例账号。
- 正式首页、搜索、个人资料、社群、点赞/关注/收藏、发帖/评论、私信和附件走独立认证数据层。服务端确认后展示成功；未知结果保持同幂等键和真实草稿。限制、阅读、审核、群成员和媒体访问由服务判定；切账号、过期、401 和退出立即关闭私有路由和请求，不自动上传旧体验内容。
- 发帖/私聊通过真实系统选择照片、视频、文件，受限字节流上传，确认 finalize 后才获得服务 mediaId。进度是真实字节进度，发布成功只由业务回执驱动。文本评论仍按原权限，仅支持文字，不假装支持回复附件。受限图片/文件下载走认证流，文本文件有实际预览；其他远端格式暂不声称可外部打开或另存。
- 远端视频当前是明确点击后，授权下载到临时缓存并使用原播放器；没有实际 Range/签名流地址/跨页权限契约，**本版不宣称服务器视频已流式滑动自动播或无缝跨层全屏**。旧开发夹具的本地视频/GIF仍保持此前实测路径。硬件编码器和真实手机 FPS 未测。私聊目前是真实列表/历史接口与手动刷新，未宣称有实时推送、已读或跨服务器同步。
- 真正黑 #000、白 #FFF 主背景、任意色预览、真实人标刷新、圆形接触和计数、开屏与浅深切换。中央反馈仅用「正在加载」「发布成功」「发布失败」等与实际操作相符的短语；必要权限/草稿/审核状态位于相关页面。
- 输入使用原生编辑器和真实 caret，单行视觉余量贴合实际行高，透明交互区保留 48dp、回车自然增长；中文 IME、大字、减动及失败重试都有实际专项验证。
- 封禁部分当前接服务端本人限制、具体操作授权与真实限制原因；没有伪造管理员封禁/解禁接口。使用提醒仅设备上的使用时长提醒，不宣称国家合规年龄验证或账号级服务端强制限时。学校审核和管理策略须由真实服务另行确认。
- 开发测试夹具可通过显式 RDFZ_DEV_FIXTURE=true 使用，不是正式发布版。切勿使用真实姓名、手机号或私人文件做无后端测试，也不要将本地示例记录迁移为服务端真实内容。

详见 [服务对接提案](v0.3.3/BACKEND-INTEGRATION.md) 与 [业务契约](v0.3.3/docs/server-contract/)；若实际后端已有 OpenAPI/其他协议，先按真实定义替换客户端 resolver/codec，**不直接将任意域名当作提案 v1**。

## 直接上传 GitHub

解压到仓库根目录，保留 .github/workflows/build-apk.yml、build_apk.sh、LICENSE、README.md、.gitignore 和完整 v0.3.3/。不需要提交 SDK、NDK、缓存或密钥。原 Flutter 3.32.8 / Dart 3.8.1 和生产锁保留。

在 Actions > build-apk > Run workflow：
1. 选择 stable（需匹配你自己的签名）或 preview（独立测试包 ID）。
2. 若实际服务器确认实现此提案，填写 api_base_url（可信 HTTPS 地址，不是密码）与 api_protocol=rdfz-v1，或在仓库 Variables 配 RDFZ_API_BASE_URL / RDFZ_API_PROTOCOL。留空依然可构建，但正式入口诚实提示服务未配置，不能认证、发布或发送。
3. Actions 严格锁定依赖、分析、测试全部非历史 golden suites、编译 arm64 release，并核验真实包名、版本、启动入口、ABI、签名及 SHA256；只是生成 Artifact，不自动发布。本次同源 +9 APK 已在真实官方 Android SDK/NDK 工具链 release-mode 构建并验签。

本地构建需 Flutter、Java 17、Android SDK 35、项目指定的官方 NDK 与你自己的签名。例（先确认服务确实采用本契约再替换占位域名）：

    ./build_apk.sh --dart-define=CAMPUS_API_BASE_URL=https://YOUR_CONFIRMED_API_HOST --dart-define=CAMPUS_API_PROTOCOL=rdfz-v1

独立开发夹具（明确测试用途）：

    ./build_apk.sh --dart-define=RDFZ_DEV_FIXTURE=true

stable campus.rdfz.forum 需原签名，preview campus.rdfz.forum.preview 独立包、签名与数据隔离；不同签名不可覆盖旧安装。**不要卸载旧版换测试包。** 未来升级同预览需保留同一证书且适当增加 versionCode。签名密钥不随源码/聊天传输。

## 实际 +9 测试 APK

2026-12-26 实际 release-mode arm64 APK 构建成功，Gradle assembleRelease exit 0（621.2 s）。包名 campus.rdfz.forum.preview，版本 0.3.3+9，应用名「人大附中论坛（测试）」，MainActivity 启动项、ARM64-v8a、minSdk 23 / targetSdk 35 通过核验。文件 19,510,745 bytes，SHA256：

    a0de9c7ad5011abbe127974fd8a5df3f0dd2b1928c67e84a02071c9409a0e039

真实证书与此前 +8 测试 APK 一致，v1/v2 签名、ZIP CRC、16KiB 对齐及 ELF LOAD 对齐通过。可用同签名覆盖该 +8 测试包，保持原应用存储；不要卸载原应用。正式认证入口不会自动加载旧演示数据，真实 API 未配置，因此当前安装只能访问欢迎、登录及服务状态，不能联网发布或进入虚假账号。未在实体 Android 手机上执行安装、系统相册或硬件播放器实测。密钥不随源码交付，不自动发布 GitHub Release。

## 验收记录

- 准确冻结 291 个应用文件 SHA256 fingerprint：3df78aa53bc4fb9ae788db240bf4e79318addb8bec3f740a8583f951fd3a4c45（有序相对 POSIX 路径、NUL、原文件 SHA256 bytes）；原生产锁 SHA256 a4a780cf40f1af9bfbe3c38ac797c8a79b45d0897b348ba1d23a96b32a84e864。独立正式、实际专项及 APK 构建前后应用源码逐文件相同。
- 56 套正式非历史 golden suites，**293/293 同一次实际全部通过**，exit 0，17:39。包括原交互和开发夹具回归，以及真实 localhost 合成协议 HTTP、取消迟到结果、线上授权 Feed/Reaction、发布/阅读权限和媒体上传。Workflow 参数分析 exit 0，零 error，24 个 warning 均为既有 tool/quality 专项工具的测试 API 使用，无正式 lib/test warning/error。
- 独立同源真实 UI 专项 **17/17 同轮全部通过**，3:27：完整真实组件跨入口旅程 1、生产登录验证/账户退出及到期 5、权威社群 7、顶部栏目/搜索输入 2、服务器私聊 2。输入实际测量普通字号 20dp native line + 10dp 可视区域且 48dp 点击，200% 放大随原文自然增长。原跨入口首轮发现共享 feed 在详情初建时同步通知旧页面；真实修复后完整复验通过，原失败保留。
- 独立 Android APK 真实构建并验签，构建后源文件仍全部相同。所有服务端请求测试使用隔离 loopback 或注入的合成接口结果，不向真实学生发送验证码或上传真实数据，不代表学校实际系统已经上线。没有物理设备 FPS、硬件解码或实体 Android 安装测试的结论。
- 独立生产 shipping main 模拟平台入口 **2/2 实际通过**：初次测试及有界模拟时钟诊断因测试宿主缺 SystemChannels.platform 返回而未完成；仅在独立夹具补真实平台消息回执后，fresh 与旧 localExperienceActive=true 两种均实际从 native handoff 进入未配置登录且没有加载旧论坛。两个通过项独立于前述 17/293，原失败日志与复验夹具另存，不更改正式源码或 APK。不能把模拟平台与 Android 文件验包等同实体手机实启动。
- 此源码不含签名密钥、真实身份资料、私人参考录屏、工具链、构建缓存或实拍输出。后续独立改善（群发帖返回自动重读、个别视觉字重/布局）未混入本次实际 APK；本版群成功后可手动刷新真实帖子，不虚构内容。
