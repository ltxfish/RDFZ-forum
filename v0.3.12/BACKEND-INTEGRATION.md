> 以下内容为原版技术档案。离线测试版的实际使用和构建方式请查看 README.md。

# RDFZ Forum — 服务端接入（提案 v1）

**这不是已上线的服务协议。** 仓库中没有现有服务地址或 API 定义；下面是客户端对接契约提案。后端文档到位后，可替换 `CampusRouteResolver` 及各业务编解码器。不得把本地示例资料、班级、号码、旧草稿和旧私聊队列迁往真实账号。

## 构建与鉴权
- 默认正式入口要求真实服务认证，不加载开发种子。无配置时入口明确提示服务不可用，不向任意地址提交手机号。
- 只有确认服务器实现本提案后，才传入 `--dart-define=CAMPUS_API_BASE_URL=https://<YOUR_HOST>/<optional-prefix>` 和 `--dart-define=CAMPUS_API_PROTOCOL=rdfz-v1`。这两个参数不是密钥；不要把令牌或者第三方服务密钥写进代码/构建。
- 实际协议不相同：注入经过确认的 `CampusBackend`/route resolver 与各 typed codec。未经确认不能仅填 URL 后默认猜测协议。
- Android INTERNET（普通权限），禁止明文传输；仅显式 loopback 测试允许 HTTP。默认 TLS 校验，不跟随重定向，不跨域带认证头。
- 登录认证由服务签发 memberId/classId/handle/verified role/capabilities、expiresAt 和 accessToken；角色不能由自填姓名/手机号/客户端徽标提供。当前 token 仅存内存，重启需要重新登录，持久安全会话可在得到正式刷新合约后接入系统加密凭据。
- 退出/认证过期/401/更换服务器先销毁旧导航与私有投影、取消请求，旧响应不能恢复旧账号数据；服务端仍须独立鉴权每个读写。

## 传输契约
JSON 请求使用 `Content-Type: application/json`，成功响应必须 HTTP 2xx + `{"ok":true,"data":{...}}`；失败映射 HTTP status 和安全枚举 code，不直接展示服务原始敏感响应。200 并不意味着业务成功；每个仓库额外校验真实回执 ID、版本、许可、结果。
授权请求用 Bearer token。写请求必须 Idempotency-Key（同一未决意图重试不换 ID，不自动重发陌生操作）。服务端应保证该 key 作用域为认证账号、操作、目标及规范 payload，并返回相同结果；超时结果未知时允许用同 ID 复查或重试，明确区分 401/403/429/5xx，客户端不可把暂时网络失败当已成功。
文件原始字节通过受限流传，长度确认后服务返回 upload/session receipt，finalize 才获 mediaId。读媒体需再次鉴权，不使用用户输入的绝对 URL/路径。上传取消/会话变更停读；不要自动上传开发数据。
`GET /health`（无凭据）proposal 成功数据 `{"ready":true}`。连接测试仅显式点击，非上传凭据探测。
`POST /v1/auth/otp/request` body {phone}; service data {accepted:true,challengeId,retryAfterSeconds?}; 仅真实受理才启动倒计时。
`POST /v1/auth/otp/verify` body {name,phone,code,challengeId}; data {accessToken,expiresAt,member:{id,name,handle,classId?,role?},capabilities:string[]}。验证码由实际服务器处理，不由客户端生成/保存。
`POST /v1/auth/logout` 服务使令牌失效；客户端不等待网络成功才退出旧界面。
`GET /v1/users/{id}` profile: {profile:{id,name,handle,bio,revision,permissions:{edit},role?,avatarMediaId?,coverMediaId?,counts?:{followers?,following?}}}。关注补充权威 author/following 投影，参见 feed codec。
`PATCH /v1/me` body {name,bio,revision,avatarMediaId,coverMediaId}，data {accepted:true,profile:同上新 revision}。客户端不得更改班级、身份、角色。
`GET /v1/search?q=...&cursor=...` data {items:[{kind:"post"|"user"|"community",id,title,subtitle?}],nextCursor?}。服务只返回当前请求者可见结果。

其余 endpoint 路由枚举可见 `lib/backend/campus_backend.dart`；业务投影/实际 ACK schema 以各 typed repository 为准。学校审核、私聊关系、入群/退群、学校/本班数据可见和限制均以服务核验为准。未知计数不伪装成 0，未经核验的发布不冒充成功。

## 现网联测前最少需要
1. 已确认的 HTTPS 基址及版本（或 OpenAPI / 接口说明），测试环境与正式环境边界。
2. 身份匹配/OTP/会话刷新、账号注销/过期、角色与班级字段和服务响应示例（仅合成测试账号，不要发送生产密钥）。
3. 帖子/评论、审核阶段和可见性、分页游标、社群/关注/限制、上传/下载/私聊实际请求及结果契约；服务端幂等/撤权策略。
4. 若需服务端实时消息推送或原生安全登录令牌持久化，另确认对应机制；不能把手动刷新等同实时送达。

开发期本地夹具与真实服务不可混用，已有 APK 数据不需要删除。
