import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'config.dart';

const _emojis = ['👍', '❤️', '😂', '😮', '😢', '🔥'];

class ChatScreen extends StatefulWidget {
  final String id, title, kind;
  const ChatScreen({
    super.key,
    required this.id,
    required this.title,
    required this.kind,
  });
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _ctl = TextEditingController();
  final Map<String, String> _names = {};
  List<Map<String, dynamic>> _msgs = [], _reacts = [], _members = [];
  Map<String, dynamic>? _replyTo, _editing;
  StreamSubscription? _s1, _s2, _s3;
  bool _sending = false;
  String get _me => supa.auth.currentUser!.id;

  @override
  void initState() {
    super.initState();
    _s1 = supa
        .from('tg_messages')
        .stream(primaryKey: ['id'])
        .eq('conversation_id', widget.id)
        .order('created_at')
        .listen((d) {
          if (!mounted) return;
          setState(() => _msgs = d);
          _markRead();
        });
    _s2 = supa
        .from('tg_reactions')
        .stream(primaryKey: ['message_id', 'user_id', 'emoji'])
        .eq('conversation_id', widget.id)
        .listen((d) {
          if (mounted) setState(() => _reacts = d);
        });
    _s3 = supa
        .from('tg_members')
        .stream(primaryKey: ['conversation_id', 'user_id'])
        .eq('conversation_id', widget.id)
        .listen((d) {
          if (mounted) setState(() => _members = d);
        });
    _loadNames();
    _markRead();
  }

  @override
  void dispose() {
    _s1?.cancel();
    _s2?.cancel();
    _s3?.cancel();
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _loadNames() async {
    try {
      final rows = await supa
          .from('tg_members')
          .select('tg_profiles(id,display_name,username)')
          .eq('conversation_id', widget.id);
      for (final r in rows) {
        final p = r['tg_profiles'] as Map<String, dynamic>?;
        if (p != null)
          _names[p['id']] = (p['display_name'] ?? p['username'] ?? '?');
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _markRead() async {
    try {
      await supa.rpc('tg_mark_read', params: {'cid': widget.id});
    } catch (_) {}
  }

  void _snack(String m) {
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  bool get _canPost {
    if (widget.kind != 'channel') return true;
    final mine = _members.where((m) => m['user_id'] == _me);
    if (mine.isEmpty) return false;
    final role = mine.first['role'];
    return role == 'owner' || role == 'admin';
  }

  DateTime? get _otherReadAt {
    if (widget.kind != 'direct') return null;
    final o = _members.where((m) => m['user_id'] != _me);
    if (o.isEmpty) return null;
    return DateTime.tryParse('${o.first['last_read_at']}');
  }

  Future<void> _send({String? imageUrl}) async {
    final text = _ctl.text.trim();
    if (text.isEmpty && imageUrl == null) return;
    setState(() => _sending = true);
    try {
      if (_editing != null) {
        await supa
            .from('tg_messages')
            .update({
              'body': text,
              'edited_at': DateTime.now().toUtc().toIso8601String(),
            })
            .eq('id', _editing!['id']);
      } else {
        await supa.from('tg_messages').insert({
          'conversation_id': widget.id,
          'body': text.isEmpty ? null : text,
          'image_url': imageUrl,
          'reply_to': _replyTo?['id'],
        });
      }
      _ctl.clear();
      setState(() {
        _editing = null;
        _replyTo = null;
      });
    } catch (e) {
      _snack('Could not send: $e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _pickImage() async {
    try {
      final f = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 80,
        maxWidth: 1600,
      );
      if (f == null) return;
      setState(() => _sending = true);
      final url = await uploadImage('tg-media', f);
      await _send(imageUrl: url);
    } catch (e) {
      _snack('Could not send photo: $e');
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _react(Map<String, dynamic> m, String emoji) async {
    final has = _reacts.any(
      (r) =>
          r['message_id'] == m['id'] &&
          r['user_id'] == _me &&
          r['emoji'] == emoji,
    );
    try {
      if (has) {
        await supa.from('tg_reactions').delete().match({
          'message_id': m['id'],
          'user_id': _me,
          'emoji': emoji,
        });
      } else {
        await supa.from('tg_reactions').insert({
          'message_id': m['id'],
          'conversation_id': widget.id,
          'emoji': emoji,
        });
      }
    } catch (e) {
      _snack('Could not react: $e');
    }
  }

  Future<void> _delete(Map<String, dynamic> m) async {
    try {
      await supa
          .from('tg_messages')
          .update({'deleted': true, 'body': null, 'image_url': null})
          .eq('id', m['id']);
    } catch (e) {
      _snack('Could not delete: $e');
    }
  }

  void _menu(Map<String, dynamic> m) {
    final mine = m['sender_id'] == _me;
    final deleted = m['deleted'] == true;
    if (deleted) return;
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final e in _emojis)
                    InkWell(
                      onTap: () {
                        Navigator.pop(context);
                        _react(m, e);
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(e, style: const TextStyle(fontSize: 26)),
                      ),
                    ),
                ],
              ),
            ),
            if (_canPost)
              ListTile(
                leading: const Icon(Icons.reply),
                title: const Text('Reply'),
                onTap: () {
                  Navigator.pop(context);
                  setState(() {
                    _replyTo = m;
                    _editing = null;
                  });
                },
              ),
            if ((m['body'] ?? '').toString().isNotEmpty)
              ListTile(
                leading: const Icon(Icons.copy),
                title: const Text('Copy'),
                onTap: () {
                  Navigator.pop(context);
                  Clipboard.setData(ClipboardData(text: m['body']));
                },
              ),
            if (mine && (m['body'] ?? '').toString().isNotEmpty)
              ListTile(
                leading: const Icon(Icons.edit),
                title: const Text('Edit'),
                onTap: () {
                  Navigator.pop(context);
                  setState(() {
                    _editing = m;
                    _replyTo = null;
                    _ctl.text = m['body'];
                  });
                },
              ),
            if (mine)
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Delete'),
                onTap: () {
                  Navigator.pop(context);
                  _delete(m);
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _leave() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Leave ${widget.title}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await supa.rpc('tg_leave_chat', params: {'cid': widget.id});
    if (mounted) Navigator.pop(context);
  }

  Widget _bubble(Map<String, dynamic> m) {
    final cs = Theme.of(context).colorScheme;
    final mine = m['sender_id'] == _me;
    final deleted = m['deleted'] == true;
    final replied = m['reply_to'] == null
        ? null
        : _msgs.cast<Map<String, dynamic>?>().firstWhere(
            (x) => x!['id'] == m['reply_to'],
            orElse: () => null,
          );

    final counts = <String, int>{};
    final mineSet = <String>{};
    for (final r in _reacts.where((r) => r['message_id'] == m['id'])) {
      counts[r['emoji']] = (counts[r['emoji']] ?? 0) + 1;
      if (r['user_id'] == _me) mineSet.add(r['emoji']);
    }

    final readAt = _otherReadAt;
    final seen =
        readAt != null &&
        !readAt.isBefore(
          DateTime.tryParse('${m['created_at']}') ?? DateTime.now(),
        );

    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: () => _menu(m),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 3),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.78,
          ),
          decoration: BoxDecoration(
            color: mine ? cs.primaryContainer : cs.surfaceContainerHighest,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(16),
              topRight: const Radius.circular(16),
              bottomLeft: Radius.circular(mine ? 16 : 4),
              bottomRight: Radius.circular(mine ? 4 : 16),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.kind == 'group' && !mine)
                Text(
                  _names[m['sender_id']] ?? '',
                  style: TextStyle(
                    color: cs.primary,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              if (replied != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 4),
                  padding: const EdgeInsets.only(left: 8),
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(color: cs.primary, width: 3),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _names[replied['sender_id']] ?? '',
                        style: TextStyle(
                          color: cs.primary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        replied['deleted'] == true
                            ? 'Message deleted'
                            : (replied['body'] ?? 'Photo'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
              if (deleted)
                const Text(
                  'Message deleted',
                  style: TextStyle(fontStyle: FontStyle.italic),
                )
              else ...[
                if (m['image_url'] != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: GestureDetector(
                      onTap: () => showDialog(
                        context: context,
                        builder: (_) => Dialog.fullscreen(
                          child: Stack(
                            children: [
                              Center(
                                child: InteractiveViewer(
                                  child: Image.network(m['image_url']),
                                ),
                              ),
                              SafeArea(
                                child: IconButton(
                                  icon: const Icon(Icons.close),
                                  onPressed: () => Navigator.pop(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.network(
                          m['image_url'],
                          height: 220,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) =>
                              const Icon(Icons.broken_image),
                        ),
                      ),
                    ),
                  ),
                if ((m['body'] ?? '').toString().isNotEmpty) Text(m['body']),
              ],
              if (counts.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final e in counts.entries)
                        InkWell(
                          onTap: () => _react(m, e.key),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: mineSet.contains(e.key)
                                  ? cs.primary.withOpacity(0.25)
                                  : cs.surface.withOpacity(0.6),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '${e.key} ${e.value}',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              Align(
                alignment: Alignment.bottomRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (m['edited_at'] != null && !deleted)
                      Text(
                        'edited  ',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    Text(
                      hhmm(m['created_at']),
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                    if (mine && widget.kind == 'direct' && !deleted) ...[
                      const SizedBox(width: 4),
                      Icon(
                        seen ? Icons.done_all : Icons.done,
                        size: 14,
                        color: seen ? cs.primary : null,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _banner(
    IconData icon,
    String label,
    String text,
    VoidCallback onClose,
  ) {
    return Container(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      child: Row(
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$label: $text',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, size: 18),
            onPressed: onClose,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final msgs = _msgs.reversed.toList();
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.title, style: const TextStyle(fontSize: 18)),
            if (widget.kind != 'direct')
              Text(
                widget.kind == 'channel'
                    ? 'Channel · ${_members.length} subscribers'
                    : 'Group · ${_members.length} members',
                style: Theme.of(context).textTheme.labelSmall,
              ),
          ],
        ),
        actions: [
          if (widget.kind != 'direct')
            PopupMenuButton<String>(
              onSelected: (_) => _leave(),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'leave', child: Text('Leave')),
              ],
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              reverse: true,
              padding: const EdgeInsets.all(12),
              itemCount: msgs.length,
              itemBuilder: (_, i) => _bubble(msgs[i]),
            ),
          ),
          if (_replyTo != null)
            _banner(
              Icons.reply,
              'Replying',
              '${_replyTo!['body'] ?? 'Photo'}',
              () => setState(() => _replyTo = null),
            ),
          if (_editing != null)
            _banner(Icons.edit, 'Editing', '${_editing!['body']}', () {
              setState(() => _editing = null);
              _ctl.clear();
            }),
          SafeArea(
            child: _canPost
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 8, 8),
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.image_outlined),
                          onPressed: _sending || _editing != null
                              ? null
                              : _pickImage,
                        ),
                        Expanded(
                          child: TextField(
                            controller: _ctl,
                            minLines: 1,
                            maxLines: 5,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: InputDecoration(
                              hintText: 'Message',
                              filled: true,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(24),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton.filled(
                          onPressed: _sending ? null : () => _send(),
                          icon: Icon(
                            _editing != null ? Icons.check : Icons.send,
                          ),
                        ),
                      ],
                    ),
                  )
                : const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(
                      child: Text('Only admins can post in this channel'),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
