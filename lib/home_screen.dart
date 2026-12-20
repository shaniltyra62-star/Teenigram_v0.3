import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'widgets.dart';
import 'chat_screen.dart';
import 'new_chat_screen.dart';
import 'channels_screen.dart';
import 'profile_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Map<String, dynamic>> _chats = [];
  bool _loading = true;
  RealtimeChannel? _ch;

  @override
  void initState() {
    super.initState();
    _load();
    _ch = supa
        .channel('home-messages')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'tg_messages',
          callback: (_) => _load(),
        )
        .subscribe();
  }

  @override
  void dispose() {
    if (_ch != null) supa.removeChannel(_ch!);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = await supa.rpc('tg_my_chats') as List;
      if (!mounted) return;
      setState(() {
        _chats = data.cast<Map<String, dynamic>>();
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not load chats. Did you run schema.sql? ($e)'),
          ),
        );
      }
    }
  }

  Future<void> _go(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    _load();
  }

  void _newMenu() {
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.person_add_alt_1),
              title: const Text('New message'),
              onTap: () {
                Navigator.pop(context);
                _go(const NewChatScreen(group: false));
              },
            ),
            ListTile(
              leading: const Icon(Icons.group_add),
              title: const Text('New group'),
              onTap: () {
                Navigator.pop(context);
                _go(const NewChatScreen(group: true));
              },
            ),
            ListTile(
              leading: const Icon(Icons.campaign),
              title: const Text('New channel'),
              onTap: () {
                Navigator.pop(context);
                _newChannel();
              },
            ),
            ListTile(
              leading: const Icon(Icons.explore),
              title: const Text('Browse channels'),
              onTap: () {
                Navigator.pop(context);
                _go(const ChannelsScreen());
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _newChannel() async {
    final t = TextEditingController();
    final d = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('New channel'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: t,
              decoration: const InputDecoration(labelText: 'Channel name'),
            ),
            TextField(
              controller: d,
              decoration: const InputDecoration(labelText: 'Description'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (ok != true || t.text.trim().isEmpty) return;
    final id = await supa.rpc(
      'tg_create_channel',
      params: {'title': t.text.trim(), 'description': d.text.trim()},
    );
    if (!mounted) return;
    _go(ChatScreen(id: id, title: t.text.trim(), kind: 'channel'));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Teenigram',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.account_circle_outlined),
            onPressed: () => _go(const ProfileScreen()),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _newMenu,
        child: const Icon(Icons.edit),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _chats.isEmpty
          ? const Center(
              child: Text('No chats yet. Tap the pencil to start one.'),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.separated(
                itemCount: _chats.length,
                separatorBuilder: (_, __) =>
                    const Divider(height: 1, indent: 76),
                itemBuilder: (_, i) {
                  final c = _chats[i];
                  final title = (c['title'] ?? 'Chat') as String;
                  final unread = (c['unread'] ?? 0) as int;
                  return ListTile(
                    leading: Avatar(
                      name: title,
                      url: c['avatar_url'],
                      kind: c['kind'],
                      radius: 26,
                    ),
                    title: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      c['last_body'] ?? 'No messages yet',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          hhmm(c['last_at']),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (unread > 0)
                          Container(
                            margin: const EdgeInsets.only(top: 4),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.primary,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '$unread',
                              style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(context).colorScheme.onPrimary,
                              ),
                            ),
                          ),
                      ],
                    ),
                    onTap: () => _go(
                      ChatScreen(id: c['id'], title: title, kind: c['kind']),
                    ),
                  );
                },
              ),
            ),
    );
  }
}
