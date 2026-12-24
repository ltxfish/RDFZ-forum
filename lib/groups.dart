// Local study groups.
//
// Exact from snapshot: classes `GroupEditor` (+ `_GroupEditorState`, same
// library as the home page), `StudyGroup`; identifiers `createGroup`,
// `saveGroup`, `invalidName`; strings '本机群组', '创建群组', '管理群组', '管理',
// '群组名称', '群组简介（选填）', '例如：天文观测小组', '请输入群组名称',
// '群名最多 16 个字', '这个名称已被使用', '创建', '保存', '删除', '群主',
// ' 位成员', '群组成员 · ', '本机体验版使用示例成员，不会发送邀请。'.
// `GroupsPage` / `GroupPage` names and layout are inferred.

part of 'main.dart';

class GroupEditor extends StatefulWidget {
  const GroupEditor({super.key, this.group});

  /// null = create a new group.
  final StudyGroup? group;

  @override
  State<GroupEditor> createState() => _GroupEditorState();
}

class _GroupEditorState extends State<GroupEditor> {
  late final TextEditingController _name = TextEditingController(text: widget.group?.name);
  late final TextEditingController _intro = TextEditingController(text: widget.group?.intro);
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _intro.dispose();
    super.dispose();
  }

  void _submit() {
    final f = Forum.instance;
    final err = f.invalidName(_name.text, editing: widget.group);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    final g = widget.group;
    if (g == null) {
      final created = f.createGroup(_name.text, _intro.text);
      Navigator.of(context).pop(created);
    } else {
      f.saveGroup(g, _name.text, _intro.text);
      Navigator.of(context).pop(g);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.group != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? '管理群组' : '创建群组'),
        actions: [
          TextButton(onPressed: _submit, child: Text(editing ? '保存' : '创建')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _name,
            autofocus: !editing,
            maxLength: 16,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(
              labelText: '群组名称',
              hintText: '例如：天文观测小组',
              errorText: _error,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _intro,
            maxLines: 3,
            decoration: const InputDecoration(labelText: '群组简介（选填）'),
          ),
          const SizedBox(height: 16),
          const Text('本机体验版使用示例成员，不会发送邀请。',
              style: TextStyle(color: Color(0xFF71767B), fontSize: 13)),
          if (editing) ...[
            const SizedBox(height: 24),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: Colors.redAccent),
              icon: const Icon(Icons.delete_outline),
              label: const Text('删除'),
              onPressed: () async {
                if (await _confirmDelete(context)) {
                  Forum.instance.deleteGroup(widget.group!);
                  if (context.mounted) Navigator.of(context).pop();
                }
              },
            ),
          ],
        ],
      ),
    );
  }
}

/// '本机群组' list.
class GroupsPage extends StatelessWidget {
  const GroupsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final f = Forum.instance;
    return ListenableBuilder(
      listenable: f,
      builder: (c, _) => ListView(
        children: [
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.group_add_outlined)),
            title: const Text('创建群组'),
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const GroupEditor())),
          ),
          const Divider(height: 0.5, color: _line),
          for (final g in f.groups)
            ListTile(
              leading: Avatar(name: g.name),
              title: Text(g.name),
              subtitle: Text(
                g.intro.isEmpty ? '${g.members.length} 位成员' : g.intro,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => GroupPage(group: g))),
            ),
          if (f.groups.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Text('本机体验版使用示例成员，不会发送邀请。',
                  textAlign: TextAlign.center, style: TextStyle(color: _muted)),
            ),
        ],
      ),
    );
  }
}

class GroupPage extends StatelessWidget {
  const GroupPage({super.key, required this.group});

  final StudyGroup group;

  @override
  Widget build(BuildContext context) {
    final f = Forum.instance;
    return ListenableBuilder(
      listenable: f,
      builder: (c, _) {
        if (!f.groups.contains(group)) return const Scaffold();
        return Scaffold(
          appBar: AppBar(
            title: Text(group.name),
            actions: [
              if (group.mine)
                TextButton(
                  onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => GroupEditor(group: group))),
                  child: const Text('管理'),
                ),
            ],
          ),
          body: ListView(
            children: [
              if (group.intro.isNotEmpty)
                Padding(padding: const EdgeInsets.all(16), child: Text(group.intro)),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Text('群组成员 · ${group.members.length}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              SizedBox(
                height: 84,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (final m in group.members)
                      Padding(
                        padding: const EdgeInsets.all(4),
                        child: Column(children: [
                          Avatar(name: m),
                          const SizedBox(height: 4),
                          Text(m == group.owner ? '$m · 群主' : m,
                              style: const TextStyle(fontSize: 12)),
                        ]),
                      ),
                  ],
                ),
              ),
              const Divider(height: 0.5, color: _line),
              for (final p in f.inGroup(group)) PostTile(post: p),
              if (f.inGroup(group).isEmpty)
                const Padding(
                  padding: EdgeInsets.all(40),
                  child: Text('还没有帖子，点右下角的加号写第一条吧。',
                      textAlign: TextAlign.center, style: TextStyle(color: _muted)),
                ),
            ],
          ),
          floatingActionButton: FloatingActionButton(
            tooltip: '发帖',
            shape: const CircleBorder(),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              fullscreenDialog: true,
              builder: (_) => Composer(group: group.id),
            )),
            child: const Icon(Icons.add),
          ),
        );
      },
    );
  }
}
