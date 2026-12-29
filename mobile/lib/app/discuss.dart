import 'dart:async';
import 'package:flutter/material.dart';
import '../generic/ui_api.dart';
import '../odoo.dart';
import '../style.dart';
import 'discuss_calls.dart';
import '../ui/motion.dart';
import 'push.dart';

/// Thảo luận: danh sách kênh/tin nhắn riêng và khung chat native.
class DiscussPage extends StatefulWidget {
  final Odoo api;
  final Widget? leading;
  final String title;
  const DiscussPage({super.key, required this.api, this.leading, this.title = 'Thảo luận'});
  @override
  State<DiscussPage> createState() => _DiscussPageState();
}

class _DiscussPageState extends State<DiscussPage> {
  late Future<List<RowData>> future = load();
  Timer? timer;

  Future<List<RowData>> load() async => asList(await widget.api.ui('channels'));

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) setState(() => future = load());
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> open(int id, String name, {required bool direct}) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ChatPage(
        api: widget.api, channelId: id, title: name, direct: direct,
      )),
    );
    if (mounted) setState(() => future = load());
  }

  Future<void> newChat() async {
    final person = await showModalBottomSheet<RowData>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _PeoplePicker(api: widget.api),
    );
    if (person == null || !mounted) return;
    try {
      final id = await widget.api.ui('chat_with', {'partner_id': person['partner_id']}) as int;
      await open(id, '${person['name']}', direct: true);
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(leading: widget.leading, title: Text(widget.title)),
    floatingActionButton: FloatingActionButton.extended(
      heroTag: null,
      backgroundColor: brandFill,
      foregroundColor: Colors.white,
      onPressed: newChat,
      icon: const Icon(Icons.edit_outlined),
      label: const Text('Nhắn tin'),
    ),
    body: FutureBuilder<List<RowData>>(
      future: future,
      builder: (context, s) {
        if (s.hasError) return ErrorBox('${s.error}', onRetry: () => setState(() => future = load()));
        if (!s.hasData) return const SkeletonList();
        final channels = s.requireData;
        return RefreshIndicator(
          onRefresh: () async {
            setState(() => future = load());
            await future;
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
            children: [
              for (final c in channels)
                Panel(
                  onTap: () => open(c['id'], '${c['name']}', direct: c['type'] == 'chat'),
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: colorFor('${c['name']}'),
                        child: c['type'] == 'chat'
                            ? Text('${c['name']}'.characters.first.toUpperCase(), style: const TextStyle(color: Colors.white))
                            : const Icon(Icons.tag, color: Colors.white),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${c['name']}',
                              style: TextStyle(fontWeight: (c['unread'] ?? 0) > 0 ? FontWeight.bold : FontWeight.w500),
                            ),
                            if ('${c['last']}'.isNotEmpty)
                              Text(
                                '${'${c['last_author']}'.isEmpty ? '' : '${c['last_author']}: '}${'${c['last']}'.replaceAll('\n', ' ')}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: brandMuted, fontSize: 13),
                              ),
                          ],
                        ),
                      ),
                      if ((c['unread'] ?? 0) > 0)
                        CircleAvatar(
                          radius: 11,
                          backgroundColor: brandFill,
                          child: Text('${c['unread']}', style: const TextStyle(color: Colors.white, fontSize: 11)),
                        ),
                    ],
                  ),
                ),
              if (channels.isEmpty)
                const Padding(padding: EdgeInsets.all(24), child: Text('Chưa có cuộc trò chuyện nào.')),
            ],
          ),
        );
      },
    ),
  );
}

class ChatPage extends StatefulWidget {
  final Odoo api;
  final int channelId;
  final String title;
  final bool direct;
  const ChatPage({super.key, required this.api, required this.channelId, required this.title, this.direct = false});

  static final _open = <_ChatPageState>{};

  /// Cuộc trò chuyện đang hiện trên màn hình thì tải tin mới ngay và trả về true.
  static bool refresh(int channelId) {
    var seen = false;
    for (final chat in _open.where((c) => c.widget.channelId == channelId && c.onScreen)) {
      chat.load(quiet: true);
      seen = true;
    }
    return seen;
  }

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  List<RowData> messages = [];
  bool more = false, sending = false, loading = true;
  String error = '';
  final input = TextEditingController();
  final scroll = ScrollController();
  Timer? timer;

  /// Không tính khi bị trang khác che, ở tab ẩn, hoặc app đang ở nền: tin chưa ai đọc thì không đánh dấu đã đọc.
  bool get onScreen {
    final state = WidgetsBinding.instance.lifecycleState;
    return mounted &&
        (state == null || state == AppLifecycleState.resumed) &&
        ModalRoute.of(context)?.isCurrent != false &&
        Visibility.of(context);
  }

  @override
  void initState() {
    super.initState();
    ChatPage._open.add(this);
    Push.clear(widget.channelId);
    load();
    timer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (onScreen) load(quiet: true);
    });
  }

  @override
  void dispose() {
    ChatPage._open.remove(this);
    timer?.cancel();
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> load({bool quiet = false}) async {
    try {
      final d = await widget.api.uiMap('messages', {'channel_id': widget.channelId});
      if (!mounted) return;
      final next = asList(d['messages']);
      final changed = next.length != messages.length || (next.isNotEmpty && messages.isNotEmpty && next.last['id'] != messages.last['id']);
      setState(() {
        if (!quiet || changed) messages = next;
        more = d['more'] == true;
        loading = false;
        error = '';
      });
      if (quiet && changed) Push.clear(widget.channelId);
      if (!quiet || changed) _toBottom();
    } catch (e) {
      if (mounted && !quiet) setState(() => error = '$e');
    }
  }

  Future<void> older() async {
    if (messages.isEmpty) return;
    final d = await widget.api.uiMap('messages', {'channel_id': widget.channelId, 'before_id': messages.first['id']});
    if (mounted) {
      setState(() {
        messages = [...asList(d['messages']), ...messages];
        more = d['more'] == true;
      });
    }
  }

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
  });

  Future<void> send() async {
    final text = input.text.trim();
    if (text.isEmpty || sending) return;
    setState(() => sending = true);
    try {
      await widget.api.ui('post', {'channel_id': widget.channelId, 'body': text});
      input.clear();
      await load();
    } catch (e) {
      if (mounted) toast(context, '$e');
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.title),
      actions: [
        if (widget.direct)
          IconButton(
            tooltip: 'Gọi thoại',
            icon: const Icon(Icons.call_outlined),
            onPressed: () => DiscussCalls.of(widget.api).dial(widget.channelId, widget.title),
          ),
        if (widget.direct)
          IconButton(
            tooltip: 'Gọi video',
            icon: const Icon(Icons.videocam_outlined),
            onPressed: () => DiscussCalls.of(widget.api).dial(
              widget.channelId, widget.title, video: true,
            ),
          ),
      ],
    ),
    body: Column(
      children: [
        Expanded(
          child: loading
              ? (error.isEmpty ? const Center(child: CircularProgressIndicator()) : ErrorBox(error, onRetry: load))
              : ListView.builder(
                  controller: scroll,
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  itemCount: messages.length + 1,
                  itemBuilder: (_, i) {
                    if (i == 0) {
                      return more
                          ? TextButton(onPressed: older, child: const Text('Xem tin cũ hơn'))
                          : const SizedBox(height: 4);
                    }
                    final m = messages[i - 1];
                    if (m['system'] == true) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text('${m['body']}', textAlign: TextAlign.center, style: TextStyle(color: brandMuted, fontSize: 12)),
                      );
                    }
                    final mine = m['mine'] == true;
                    return Align(
                      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .78),
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                        decoration: BoxDecoration(
                          color: mine ? brandFill : brandSurface,
                          borderRadius: BorderRadius.circular(14),
                          border: mine ? null : Border.all(color: brandBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (!mine)
                              Text('${m['author']}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: odooPrimary)),
                            Text('${m['body']}', style: TextStyle(color: mine ? Colors.white : brandText)),
                            for (final a in (m['attachments'] as List? ?? []))
                              Text('📎 $a', style: TextStyle(fontSize: 12, color: mine ? Colors.white70 : brandMuted)),
                            Text('${m['time']}', style: TextStyle(fontSize: 10, color: mine ? Colors.white70 : brandMuted)),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
            color: brandSurface,
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: input,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.newline,
                    decoration: const InputDecoration(hintText: 'Nhập tin nhắn…', isDense: true),
                  ),
                ),
                IconButton(
                  onPressed: sending ? null : send,
                  icon: Icon(Icons.send, color: odooPrimary),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _PeoplePicker extends StatefulWidget {
  final Odoo api;
  const _PeoplePicker({required this.api});
  @override
  State<_PeoplePicker> createState() => _PeoplePickerState();
}

class _PeoplePickerState extends State<_PeoplePicker> {
  List<RowData> people = [];
  @override
  void initState() {
    super.initState();
    find('');
  }

  Future<void> find(String q) async {
    final r = asList(await widget.api.ui('people', {'query': q}));
    if (mounted) setState(() => people = r);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .6,
      child: Column(
        children: [
          const ListTile(title: Text('Nhắn tin cho', style: TextStyle(fontWeight: FontWeight.bold))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
              onChanged: find,
              decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search), hintText: 'Tìm người…'),
            ),
          ),
          Expanded(
            child: ListView(
              children: [
                for (final p in people)
                  ListTile(
                    leading: CircleAvatar(
                      backgroundColor: colorFor('${p['name']}'),
                      child: Text('${p['name']}'.characters.first, style: const TextStyle(color: Colors.white)),
                    ),
                    title: Text('${p['name']}'),
                    onTap: () => Navigator.pop(context, p),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
