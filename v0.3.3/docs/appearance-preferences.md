# 外观：单一入口、任意颜色、真实预览

设置仅保留一个「外观」入口，提供跟随系统、浅色、深色，阅读字号标准、稍大、更大，以及低饱和预设和完整自定义色选择。自定义颜色输入值为不透明 RGB，可以手动输入六位十六进制或调整色相、饱和度和明度。编辑中的颜色仅预览，明确确认才提交一次真实本机设置写入。预览使用与实际页面相同的主题派生策略。

用户色只作为活动频道/选择态及主操作的强调色；正文、背景、分隔线、品牌、链接、教师蓝书/校领导金盾、固定点赞与转发语义色、错误色不随用户色全部染色。极浅、极深或高饱和颜色的原始值始终保留，前景/实色按钮自动派生可读版本。阅读字号不缩减系统已设置的 200% 等无障碍字号；减少动效依系统设定，媒体比例和原生输入仍保留。

`campus.local` 的 readAppearance/writeAppearance 向后兼容旧 dark、welcomeDone 和 mode、accent、readingSize；可选 customAccent 是 0xFF000000—0xFFFFFFFF 范围内的整数 ARGB，预设切换或恢复默认移除该字段；可选 localExperienceActive 持久记录是否退出本机体验，恢复默认外观不重新登录。外观和本机体验设置使用独立原子首选项，真实写失败可重试，不触碰帖子、私聊或导入媒体。

设计参考：[Telegram Themes](https://core.telegram.org/themes)、[Telegram 日夜与主题编辑](https://telegram.org/blog/verifiable-apps-and-more)，使用自己的 Flutter 实现及品牌元素，不复制 Telegram GPL 代码或美术资源。
