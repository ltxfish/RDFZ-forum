# 从 Telegram 与 X 学到的，是动作之间怎么接上

本轮看过 Telegram 的实际 Android 设置截图、官方操作演示、用户提供的返回录屏，以及 X 的实际产品画面与帮助说明。我们没有引入它们的图标、代码或动效插件。这些产品是操作参考，不是论坛的性能测试设备。

| 在参考产品里观察到的操作 | 论坛里如何落地、怎么验证 |
| --- | --- |
| [Telegram 设置截图](https://translations.telegram.org/screenshots/18336)：分类以不同彩色徽底和白色实形区别；正文、说明与开关状态各有位置。[X 旧版网页外观预览](https://blog.x.com/en/engineering/make-your-twitter-truly-yours)：调颜色时先看到帖子预览，不把所有层级染成一个颜色。 | 论坛重画了可供评审的分类徽章，名字和 @ID 仍随背景用黑白。编辑 HEX 的第1–5位不再把框从56dp顶到81dp（大字原会由93dp跳到171dp）；不完整值仍不能应用。省流开关旁边显示的是当前实际策略。 |
| [Telegram 原生侧滑示例](https://telegram.org/blog/payments-2-0-scheduled-voice-chats)：手势在真实页面之间进行；用户参照录像可观察到卡片停留时约缩至90%宽。 | Android 设置→外观中，取消后同边再滑，不必等卡片弹回满屏。受控手势中二次按下时前景都保持371.04dp宽，下一次移动才收至366.57dp；普通返回、键盘、局部拦截和减弱动态各自走原有规则。不能据录像推断TG的精确触摸时延或所有返回曲线。 |
| [X Android 时间线](https://help.x.com/en/using-x/x-for-android-faqs)不强制刷新，目的之一是保留你读到的位置；[TG 引用回复](https://telegram.org/blog/reply-revolution)定位的是实际原文。 | 在完整帖子详情发送回复后，若用户已继续读前文，即使写入结果晚到也不拉回底部。普通与两倍字号下，同一条实测阅读行的屏幕位置在回执前后各差0dp。若用户未移动，仍带到新回复；失败保留草稿。半屏反向插入仍有挪位情况，本版没有假装解决。 |
| [X 的全屏视频演示](https://blog.x.com/en/product/new-video-products-make-easier-watch-what-happening-twitter)从原帖一步打开，退出回到同一帖；[TG 的媒体缩放演示](https://telegram.org/blog/payments-2-0-scheduled-voice-chats)强调当前媒体直接操作。 | 多图放大、点当前缩略图还原、横滑下一张现在是一套连贯手势，旧版还原后首个横滑会被吞；撤权仍立即清画面。整条视频回到同一帖/同一播放器的原读位，上传竖、方、横GIF的编辑、个人页及详情预览保留原比例。没有因“更快”而改低原文件质量。 |
| [X 搜索说明](https://help.x.com/en/using-x/top-search-results-faqs)区分搜索类型与显示顺序；[X 官方性能对照](https://blog.x.com/en/engineering/rebuilding-the-global-town-square-from-scratch)把首条真实内容和空启动页分开衡量；[TG 省电](https://telegram.org/blog/power-saving)允许按需减少动效。 | 发现页去掉相同构建内反复分区。300条已授权帖子由7,200次分区判断降至300次，10组对应画面像素未变，换号/撤权不沿用旧数据。数字只证明少做重复工作，不代表整机提速了24倍。 |

**未照搬的地方**：不会因 Telegram 有可选彩色用户名就给你的ID染色，不复制刘海、液态效果、更多反应或网络推荐。此版没有实际校方服务器；[TG 的在线多码率视频](https://telegram.org/blog/dynamic-video-quality-and-more)依赖服务端转码，论坛离线文件不能因此宣传“边下边播”。X的历史Web/iOS宣传图也不等于今天Android的逐帧测量。尚未在实体 Android 或 iPhone 测得帧率或系统触摸时延。

## 学习后新增、已按真实操作再验：设置页长名字不再变成透明按钮

在 320dp 宽、200% 字号、非减弱动态时，通过本人资料编辑器保存五个汉字的名字，再进设置。过去滑到 106dp，头部还占着一块空白，点空白却会进个人资料，读屏标签也已消失。现在，当名字/账号需要竖排或整块装不进原折叠距离时，身份头按真实尺寸跟随列表自然滚出，而不是提前淡没。原位置还能看到名字和 @ID 时仍可点，真正滚走后既不截触摸也不残留语义。

真实同一触点、同一停位和同一已保存账号进行了修复前后对照；普通396dp与320dp大字减弱动态的对照截图保持一致。这是应用界面语义树与手势的实测，不等于已在实体机使用 TalkBack 逐项朗读。原样参考的是 [Telegram Android 实际列表几何与命中分离](https://github.com/TelegramMessenger/Telegram-Android/blob/4a0740dc2a41e53bbb563eee9dafdcf3999bb8d7/TMessagesProj/src/main/java/org/telegram/ui/SettingsActivity.java) 的原则，不是照搬其外观材质。
