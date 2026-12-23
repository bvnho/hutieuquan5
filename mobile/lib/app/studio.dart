import 'package:flutter/material.dart';

import '../generic/ui_api.dart';
import '../odoo.dart';

class StudioPage extends StatefulWidget {
  const StudioPage({super.key, required this.api, this.model, this.actionId});
  final Odoo api;
  final String? model;
  final int? actionId;

  @override
  State<StudioPage> createState() => _StudioPageState();
}

class _StudioPageState extends State<StudioPage> {
  List<RowData> models = [];
  RowData view = {};
  String? model;
  String error = '';
  bool busy = false;
  String? paletteField;

  Future<dynamic> rpc(String method, List<dynamic> args) =>
      widget.api.rpc('dataset/call_kw', {
        'model': 'om.pen.studio',
        'method': method,
        'args': args,
        'kwargs': {'context': widget.api.userContext},
      });

  int get id => view['customization_id'] as int;
  Map<String, dynamic> get nodes => asMap(view['nodes']);
  Map<String, dynamic> get allFields => asMap(view['all_fields']);

  @override
  void initState() {
    super.initState();
    model = widget.model;
    run(() async {
      if (model == null) {
        models = asList(await rpc('studio_models', []));
      } else {
        await readView();
      }
    });
  }

  Future<void> run(Future<void> Function() job) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await job();
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> readView() async {
    if (model == null) return;
    view = {};
    paletteField = null;
    final info = asMap(
      await rpc('studio_open', [
        model,
        'form',
        false,
        widget.model == model ? widget.actionId ?? false : false,
      ]),
    );
    view = asMap(await rpc('studio_view', [info['customization_id']]));
  }

  void change(RowData op) => run(() async {
    view = asMap(await rpc('studio_change', [id, view['revision'], op]));
  });

  Future<void> history(String method) => run(() async {
    view = asMap(await rpc(method, [id]));
  });

  Future<void> publish() async {
    if (busy ||
        !await confirmBox(
          context,
          'Công bố giao diện?',
          'Bản nháp sẽ được áp dụng cho người dùng có quyền trên Odoo web và app.',
          'Công bố',
        ) ||
        !mounted) {
      return;
    }
    await history('studio_publish');
  }

  String nodeLabel(RowData node) {
    final attrs = asMap(node['attrs']);
    return '${attrs['string'] ?? node['field_string'] ?? attrs['name'] ?? node['tag']}';
  }

  int depth(RowData node) {
    var parent = node['parent'];
    var depth = 0;
    while (parent != null && depth < 4) {
      depth++;
      parent = asMap(nodes['$parent'])['parent'];
    }
    return depth;
  }

  Widget nodeRow(int key, RowData node) {
    final movable = [
      'field',
      'group',
      'page',
      'separator',
      'label',
      'notebook',
    ].contains(node['tag']);
    final target = DragTarget<Object>(
      onWillAcceptWithDetails: (d) {
        if (busy || d.data == key) return false;
        if (d.data is String) {
          return node['model'] == model && node['tag'] != 'page';
        }
        return asMap(nodes['${d.data}'])['parent'] == node['parent'];
      },
      onAcceptWithDetails: (d) => change(
        d.data is int
            ? {
                'op': 'move',
                'node': d.data,
                'target': key,
                'position': 'before',
              }
            : {
                'op': 'insert',
                'target': key,
                'position': 'before',
                'element': {'kind': 'field', 'name': d.data},
              },
      ),
      builder: (context, candidates, _) => Card(
        margin: EdgeInsets.only(left: 12.0 * depth(node), bottom: 4),
        color: candidates.isEmpty
            ? null
            : Theme.of(context).colorScheme.secondaryContainer,
        child: ListTile(
          dense: true,
          title: Text(nodeLabel(node)),
          subtitle: Text('${node['tag']}'),
          trailing: movable ? const Icon(Icons.drag_handle) : null,
        ),
      ),
    );
    return movable && !busy
        ? LongPressDraggable<Object>(
            data: key,
            feedback: Material(
              elevation: 4,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(nodeLabel(node)),
              ),
            ),
            child: target,
          )
        : target;
  }

  Future<String?> pick(String title, List<(String, String)> options) {
    var query = '';
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => StatefulBuilder(
        builder: (context, refresh) {
          final matches = options
              .where((o) => o.$2.toLowerCase().contains(query))
              .toList();
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .55,
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextField(
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: title,
                        prefixIcon: const Icon(Icons.search),
                      ),
                      onChanged: (s) =>
                          refresh(() => query = s.trim().toLowerCase()),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: matches.length,
                      itemBuilder: (_, i) => ListTile(
                        title: Text(matches[i].$2),
                        onTap: () => Navigator.pop(c, matches[i].$1),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget palette() => Row(
    children: [
      Expanded(
        child: OutlinedButton(
          onPressed: () async {
            final value = await pick('Chọn trường có sẵn', [
              for (final f in allFields.entries)
                (f.key, '${asMap(f.value)['string']} · ${f.key}'),
            ]);
            if (mounted && value != null) setState(() => paletteField = value);
          },
          child: Text(
            paletteField == null
                ? 'Chọn trường có sẵn'
                : '${asMap(allFields[paletteField])['string']}',
          ),
        ),
      ),
      if (paletteField case final String field)
        LongPressDraggable<Object>(
          data: field,
          feedback: Material(
            elevation: 4,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text('${asMap(allFields[field])['string']}'),
            ),
          ),
          child: const Chip(
            avatar: Icon(Icons.drag_indicator),
            label: Text('Kéo vào'),
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Studio · Biểu mẫu')),
    body: SafeArea(
      child: Column(
        children: [
          if (busy) const LinearProgressIndicator(),
          if (error.isNotEmpty)
            Padding(padding: const EdgeInsets.all(12), child: Text(error)),
          if (models.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.search),
                label: Text(model ?? 'Tìm đối tượng Odoo'),
                onPressed: busy
                    ? null
                    : () async {
                        final selected = await pick('Tìm đối tượng Odoo', [
                          for (final m in models)
                            ('${m['model']}', '${m['name']} · ${m['model']}'),
                        ]);
                        if (!mounted || selected == null || selected == model) {
                          return;
                        }
                        model = selected;
                        run(readView);
                      },
              ),
            ),
          if (view.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(
                spacing: 8,
                children: [
                  IconButton(
                    tooltip: 'Hoàn tác',
                    onPressed: !busy && view['can_undo'] == true
                        ? () => history('studio_undo')
                        : null,
                    icon: const Icon(Icons.undo),
                  ),
                  IconButton(
                    tooltip: 'Làm lại',
                    onPressed: !busy && view['can_redo'] == true
                        ? () => history('studio_redo')
                        : null,
                    icon: const Icon(Icons.redo),
                  ),
                  IconButton(
                    tooltip: 'Tải bản nháp',
                    onPressed: busy ? null : () => run(readView),
                    icon: const Icon(Icons.refresh),
                  ),
                  FilledButton(
                    onPressed: !busy && view['has_draft'] == true
                        ? publish
                        : null,
                    child: const Text('Công bố'),
                  ),
                ],
              ),
            ),
            if (!busy)
              Padding(padding: const EdgeInsets.all(12), child: palette()),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                'Giữ và kéo thẻ lên trước thẻ đích. Các chỉnh sửa được lưu vào bản nháp Odoo.',
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  for (final e in nodes.entries)
                    if (int.tryParse(e.key) != null &&
                        asMap(e.value)['parent'] != null)
                      nodeRow(int.parse(e.key), asMap(e.value)),
                ],
              ),
            ),
          ],
        ],
      ),
    ),
  );
}
