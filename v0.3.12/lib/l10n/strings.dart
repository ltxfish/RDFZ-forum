// Central Chinese UI strings for 人大附中论坛 0.3.0.
// Drop at: lib/l10n/strings.dart → import 'package:tweaxy/l10n/strings.dart';
// [orig] = byte-exact from the 0.2.0 APK string pool
//          (~/workspace/rdfz-forum-recovery/analysis/ui_strings_cn.txt).
// [x]    = X Chinese app wording seen in Ramirez's recordings / X convention
//          (new for the X-style rebuild; not in his original app).
// ignore_for_file: constant_identifier_names

abstract final class S {
  // ── App / brand [orig]
  static const appName = '人大附中论坛';
  static const backToTop = '人大附中论坛 · 回到顶部';
  static const aboutBlurb = '非官方校园社区 · 本机体验版\n内含示例动态，内容仅存于此设备。';
  static const localOnlyNotice = '本机体验版 · 帖子和转发仅自己可见';
  static const savedLocally = '仅保存在本机';
  static const openSourceLicenses = '开源许可';
  static const shareFooter = ' · 人大附中论坛\n'; // appended to shared text
  static const defaultUserName = '附中同学';
  static const defaultHandle = 'rdfzer';
  static const openProfileMenu = '打开个人菜单';

  // ── Navigation [orig]
  static const navHome = '首页';
  static const navSearch = '搜索';
  static const navBookmarks = '收藏';
  static const navMe = '我的';
  static const profile = '个人主页';
  static const localGroups = '本机群组';
  static const myBookmarks = '我的收藏';

  // ── Feed tabs / sections [orig]
  static const tabForYou = '为你推荐';
  static const tabFollowing = '正在关注';
  static const secClass = '本班级';
  static const secSchool = '全校';
  static const secCampus = '校园';
  static const secClubs = '社团';
  static const sections = [secClass, secSchool, secCampus, secClubs];
  static const fromPrefix = '来自 '; // "来自 校园"

  // ── Compose [orig]
  static const composeHint = '附中有什么新鲜事？';
  static const composeTitle = '发帖';
  static const publish = '发布';
  static const addImage = '添加图片';
  static const replyHint = '发布你的回复';
  static const replyPrefix = '回复 @'; // "回复 @handle"
  static const replyLabel = '回复  ';
  static const cancel = '取消';
  static const save = '保存';
  static const close = '关闭';
  static const create = '创建';

  // ── Post actions & toasts [orig]
  static const reply = '回复';
  static const repost = '转发';
  static const like = '点赞';
  static const bookmark = '收藏';
  static const share = '分享';
  static const views = '浏览量';
  static const postOptions = '帖子选项';
  static const copyText = '复制文字';
  static const copied = '已复制';
  static const deleteThis = '删除这条内容';
  static const delete = '删除';
  static const confirmDelete = '确认删除？';
  static const deleteIrreversible = '删除后无法恢复。';
  static const replied = '已回复';
  static const reposted = '你已转发';
  static const repostedToProfile = '已转发到个人主页';
  static const unreposted = '已取消转发';
  static const bookmarked = '已收藏';
  static const unbookmarked = '已移出收藏';
  static const viewsSuffixLocal = ' 次浏览 · 本机示例';
  static const imageLoadFailed = '图片读取失败';
  static const imageOpenFailed = '无法打开图片';
  static const ellipsis = '…';
  static const dot = '•';

  // ── Follow [orig]
  static const follow = '关注';
  static const following = '已关注';
  static const unfollow = '取消关注';
  static const followingEmpty = '关注同学后，可以在这里看他们的公开动态。';

  // ── Empty states / search [orig]
  static const searchHint = '搜索帖子、昵称或群组';
  static const noMatch = '没有找到匹配的帖子';
  static const noPostsFirst = '还没有帖子，点右下角的加号写第一条吧。';
  static const noPosts = '还没有帖子，点右下角的加号写一条吧。';
  static const bookmarksEmpty = '轻触帖子下方的书签，就能收藏到这里。';
  static const posts = '帖子';

  // ── Groups [orig]
  static const createGroup = '创建群组';
  static const manageGroup = '管理群组';
  static const manage = '管理';
  static const groupName = '群组名称';
  static const groupNameHint = '例如：天文观测小组';
  static const groupDescHint = '群组简介（选填）';
  static const groupNameRequired = '请输入群组名称';
  static const groupNameMax = '群名最多 16 个字';
  static const groupNameTaken = '这个名称已被使用';
  static const groupMembersPrefix = '群组成员 · ';
  static const membersSuffix = ' 位成员';
  static const groupOwner = '群主';
  static const sampleMembersNotice = '本机体验版使用示例成员，不会发送邀请。';
  static const groupNameMaxLen = 16;

  // ── Seed content [orig] (texts byte-exact; pairing see data part)
  static const seedAuthors = ['光影社', '晚风与星轨', '课间电台', '翻页的人'];
  static const seedPostPostcard = '把熟悉的校园画进一张明信片。\n你最想把附中的哪个角落寄给未来的自己？';
  static const seedPostStars = '晚自习前的十分钟，操场上空的月亮特别亮。有人想组个观星小队吗？';
  static const seedPostRadio = '征集下课铃之后的声音。篮球落地、风吹过树叶、走廊里的一句「等我一下」……';
  static const seedPostBooks = '想在班里办一次旧书交换，扉页里夹一张给下一位读者的便签。大家最近在看什么书？';
  static const seedPostBasketball = '放学后三人篮球，差一位队友。新手也欢迎，打完一起吃饭！';
  static const seedPostReading = '明天下午班级读书分享会，大家记得带上想推荐的那本书。';
  static const seedPostAlbum = '这周班赛的照片我整理好了，想一起做纪念册的同学在这里集合吧。';
  static const seedReplyTripod = '算我一个，我带三脚架。';
  static const seedReplyCourt = '球场边见';
  static const seedReplyLibrary = '图书馆靠窗的那一排座位！';
  static const seedReplyStands = '操场看台。每年运动会都能在那里拍到好朋友。';
  // Original hard-coded relative times (0.2.0 used fixed labels).
  static const seedTimes = ['刚刚', '5分钟', '8分钟', '10分钟', '12分钟', '15分钟', '28分钟', '35分钟', '42分钟', '1小时', '2小时'];

  // ── X-style additions [x] (not in original APK)
  static const showMore = '显示更多';
  static const viewsWord = '浏览'; // detail line "· 8.6万 浏览"
  static const followers = '关注者';
  static const followingCount = '正在关注'; // "128 正在关注"
  static const editProfile = '编辑资料';
  static const profileTabPosts = '帖子';
  static const profileTabReplies = '回复';
  static const profileTabMedia = '媒体';
  static const profileTabLikes = '喜欢';
  static const postButton = '发帖';
  static const newPostsPill = '新帖子';
  static const repostedBy = '已转发'; // "附中同学 已转发"
  static const quote = '引用';
  static const undoRepost = '撤销转发';
  static const bookmarksTitle = '我的收藏';
  static const groupsTitle = '群组';
  static const settings = '设置';
}
