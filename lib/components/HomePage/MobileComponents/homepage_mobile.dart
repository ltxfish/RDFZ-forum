// Home page (mobile). Started from TweaXy's
// components/HomePage/MobileComponents/homepage_mobile.dart (MIT), rewritten.
//
// Exact from snapshot: `HomePageMobile`, `_HomePage2State` (mixes in
// TickerProviderStateMixin), `_onItemTapped`, `SearchScreen` /
// `_SearchScreenState`, `SavedScreen`; key 'bottom_nav_search_icon'; strings
// '首页', '搜索', '我的', '本机群组', '我的收藏', '个人主页', '开源许可',
// '搜索帖子、昵称或群组', '没有找到匹配的帖子', '轻触帖子下方的书签，就能收藏到这里。',
// '关注同学后，可以在这里看他们的公开动态。', '还没有帖子，点右下角的加号写第一条吧。',
// '非官方校园社区 · 本机体验版\n内含示例动态，内容仅存于此设备。', '发帖'.
// Bottom-navigation item set and order, drawer layout: inferred.

part of '../../../main.dart';

class HomePageMobile extends StatefulWidget {
  const HomePageMobile({super.key});

  @override
  State<HomePageMobile> createState() => _HomePage2State();
}

class _HomePage2State extends State<HomePageMobile> with TickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  final ScrollController _forYou = ScrollController();
  final GlobalKey<ScaffoldState> _scaffold = GlobalKey<ScaffoldState>();
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    Forum.instance.read();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _forYou.dispose();
    super.dispose();
  }

  void _onItemTapped(int index) {
    if (index == _selectedIndex && index == 0) {
      _toTop();
      return;
    }
    setState(() => _selectedIndex = index);
  }

  void _toTop() {
    if (_forYou.hasClients) {
      _forYou.animateTo(0, duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
    }
  }

  Future<void> _compose() async {
    await Navigator.of(context).push<Post>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const Composer(),
    ));
  }

  Widget _home(Forum f) {
    return Column(
      children: [
        CustomTabBar(controller: _tabs),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [
              RefreshIndicator(
                onRefresh: f.read,
                child: _forYouList(f),
              ),
              postList(f.followingFeed, empty: '关注同学后，可以在这里看他们的公开动态。'),
            ],
          ),
        ),
      ],
    );
  }

  Widget _forYouList(Forum f) {
    final list = f.feed;
    return ListView.builder(
      controller: _forYou,
      itemCount: list.length + 3,
      itemBuilder: (c, i) {
        if (i == 0) return const Compose();
        if (i == 1) {
          return SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: [
                for (final b in f.boards)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ActionChip(
                      label: Text(b),
                      onPressed: () => Navigator.of(context)
                          .push(MaterialPageRoute(builder: (_) => BoardPage(board: b))),
                    ),
                  ),
              ],
            ),
          );
        }
        final j = i - 2;
        if (j < list.length) return PostTile(post: list[j]);
        return Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            list.isEmpty ? '还没有帖子，点右下角的加号写第一条吧。' : '本机体验版 · 帖子和转发仅自己可见',
            textAlign: TextAlign.center,
            style: const TextStyle(color: _muted, fontSize: 12),
          ),
        );
      },
    );
  }

  Widget _drawer(BuildContext context) {
    return Drawer(
      backgroundColor: Colors.black,
      child: SafeArea(
        child: ListView(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Avatar(name: Forum.me, radius: 24),
                  SizedBox(height: 10),
                  Text(Forum.me, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                  Text(Forum.handle, style: TextStyle(color: _muted)),
                  SizedBox(height: 10),
                  Text('非官方校园社区 · 本机体验版\n内含示例动态，内容仅存于此设备。',
                      style: TextStyle(color: _muted, fontSize: 13)),
                ],
              ),
            ),
            const Divider(color: _line),
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: const Text('个人主页'),
              onTap: () {
                Navigator.pop(context);
                _onItemTapped(3);
              },
            ),
            ListTile(
              leading: const Icon(Icons.bookmark_border),
              title: const Text('我的收藏'),
              onTap: () {
                Navigator.pop(context);
                Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => const SavedScreen()));
              },
            ),
            ListTile(
              leading: const Icon(Icons.groups_outlined),
              title: const Text('管理群组'),
              onTap: () {
                Navigator.pop(context);
                _onItemTapped(2);
              },
            ),
            const Divider(color: _line),
            ListTile(
              leading: const Icon(Icons.description_outlined),
              title: const Text('开源许可'),
              onTap: () {
                Navigator.pop(context);
                showLicensePage(
                  context: context,
                  applicationName: '人大附中论坛',
                  applicationVersion: '0.2.0',
                  applicationIcon: const Padding(
                    padding: EdgeInsets.all(8),
                    child: BrandMark(size: 56),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _profile(Forum f) {
    final list = f.minePosts.reversed.toList();
    return ListView(
      children: [
        Image.asset('assets/campus.jpg', height: 140, fit: BoxFit.cover),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Avatar(name: Forum.me, radius: 32),
              SizedBox(height: 8),
              Text(Forum.me, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
              Text(Forum.handle, style: TextStyle(color: _muted)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text('${f.following.length} 正在关注',
              style: const TextStyle(color: _muted)),
        ),
        const Divider(color: _line),
        for (final p in list) PostTile(post: p),
        if (list.isEmpty)
          const Padding(
            padding: EdgeInsets.all(40),
            child: Text('还没有帖子，点右下角的加号写第一条吧。',
                textAlign: TextAlign.center, style: TextStyle(color: _muted)),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final f = Forum.instance;
    return ListenableBuilder(
      listenable: f,
      builder: (context, _) {
        final pages = <Widget>[
          _home(f),
          const SearchScreen(),
          const GroupsPage(),
          _profile(f),
        ];
        return Scaffold(
          key: _scaffold,
          appBar: ApplicationBar(
            userName: Forum.me,
            onUserTap: () => _scaffold.currentState?.openDrawer(),
            onLogoTap: () {
              _onItemTapped(0);
              _toTop();
            },
            onRefresh: f.read,
          ),
          drawer: _drawer(context),
          body: f.loaded
              ? IndexedStack(index: _selectedIndex, children: pages)
              : const Center(child: CircularProgressIndicator()),
          floatingActionButton: _selectedIndex == 1
              ? null
              : FloatingActionButton(
                  tooltip: '发帖',
                  shape: const CircleBorder(),
                  onPressed: _selectedIndex == 2
                      ? () => Navigator.of(context)
                          .push(MaterialPageRoute(builder: (_) => const GroupEditor()))
                      : _compose,
                  child: const Icon(Icons.add),
                ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _selectedIndex,
            onDestinationSelected: _onItemTapped,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home),
                label: '首页',
              ),
              NavigationDestination(
                key: ValueKey('bottom_nav_search_icon'),
                icon: Icon(Icons.search),
                label: '搜索',
              ),
              NavigationDestination(
                icon: Icon(Icons.groups_outlined),
                selectedIcon: Icon(Icons.groups),
                label: '本机群组',
              ),
              NavigationDestination(
                icon: Icon(Icons.person_outline),
                selectedIcon: Icon(Icons.person),
                label: '我的',
              ),
            ],
          ),
        );
      },
    );
  }
}

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = Forum.instance;
    final q = _query.text;
    final results = f.search(q);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: TextField(
            controller: _query,
            onChanged: (_) => setState(() {}),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: '搜索帖子、昵称或群组',
              prefixIcon: const Icon(Icons.search),
              filled: true,
              fillColor: const Color(0xFF202327),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(24),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(vertical: 0),
            ),
          ),
        ),
        Expanded(
          child: q.trim().isEmpty
              ? const SizedBox.shrink()
              : postList(results, empty: '没有找到匹配的帖子'),
        ),
      ],
    );
  }
}

class SavedScreen extends StatelessWidget {
  const SavedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final f = Forum.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('我的收藏')),
      body: ListenableBuilder(
        listenable: f,
        builder: (c, _) =>
            postList(f.savedPosts, empty: '轻触帖子下方的书签，就能收藏到这里。'),
      ),
    );
  }
}
