# 体验改进取舍：从真实产品学到了什么

这里只记录查阅的官方资料和采用原则。项目没有引入 Telegram 代码、素材、SDK 或来路不明的「设计插件」。论坛图标是项目自己的绘制。用户提供的参照片段不是本应用测试录像，不能用它证明本应用的表现。

| 参考 | 实际借鉴 | 不照搬的部分 |
| --- | --- | --- |
| [Telegram：Android 设计改版](https://telegram.org/blog/crafting-android-design-and-more)、[Telegram Android 设置源码](https://github.com/DrKLO/Telegram/blob/master/TMessagesProj/src/main/java/org/telegram/ui/SettingsActivity.java) | 设置按用途分组，图形有辨认度，现值要和实际行为一致；一步可以做完的操作不为了播动画多等一次。 | 不把所有栏目染成自定义主题色，不套 Liquid Glass，不复制它的图标。 |
| [Android：预测性返回的设计](https://developer.android.com/design/ui/mobile/guides/patterns/predictive-back)、[Flutter：预测性返回与预先声明可返回状态](https://docs.flutter.dev/release/breaking-changes/android-predictive-back) | 拖到一半时也能看清返回目标，尽早响应，区分取消和真正返回；保持页面本身的手势所有权。 | 不把 Android 的缩卡做成 iOS 的返回，也不借全屏假手势绕过键盘和草稿保护。 |
| [Telegram：草稿和回到最后一条消息](https://telegram.org/blog/drafts)、[Slack：从上次阅读位置继续](https://slack.com/help/articles/360000411963-Use-Slack-with-a-screen-reader) | 把看哪一条与提交结果分开。用户在等待时改变了阅读位置，应尊重更新的意图。该原则用于论坛回复，不声称 Telegram 有完全相同的本地保存流程。 | 不添加未读推荐、在线回执、账号同步或新的提示动画。 |
| [Apple Photos：在 iPhone 中浏览照片和视频](https://support.apple.com/guide/iphone/iph3d267610/ios)、[Telegram：媒体缩放](https://telegram.org/blog/payments-2-0-scheduled-voice-chats) | 缩略图、缩放、左右翻页是同一趟浏览。画面看似已经归位时，下一步操作就应当可用。 | 不为了显得顺滑而换低画质图、丢掉手势或跳过访问权限检查。 |
| [Telegram Android：列表组件](https://github.com/DrKLO/Telegram/blob/master/TMessagesProj/src/main/java/org/telegram/ui/Components/RecyclerListView.java)、[Flutter：性能实践](https://docs.flutter.dev/perf/best-practices) | 把无谓的重复工作从交互路径移开；用可重复的操作和真实列表检查，不将减少扫描次数直接换算成帧率。 | 不跨权限或跨账号缓存上一轮的结果，也不把调试计数器放进普通设置。 |
| [Telegram：动态视频质量](https://telegram.org/blog/dynamic-video-quality-and-more)、[Telegram：省电模式](https://telegram.org/blog/power-saving)、[Android：帧率选择](https://developer.android.com/media/optimize/performance/frame-rate) | 检查省流等设置描述和实际行为是否一致，并区分播放器的选择能力、媒体源、系统显示条件。 | 离线分支没有服务器转码梯度，不能宣传在线自适应码率；Linux 软件渲染也不能证明手机始终 120fps。 |

本次真正落地的变更、源码范围及实测结果另列交付说明。以上只是参考，不等于每一项都在这一版添加了新功能。
