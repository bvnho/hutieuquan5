import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'live.dart';
import 'odoo.dart';
import 'style.dart';

class WorkspacePage extends StatefulWidget {
  const WorkspacePage({super.key, required this.api, this.leading});
  final Odoo api;
  final Widget? leading;

  @override
  State<WorkspacePage> createState() => _WorkspacePageState();
}

class _WorkspacePageState extends State<WorkspacePage>
    with LivePage<WorkspacePage> {
  final search = TextEditingController();
  List tabs = [];
  RowData data = {};
  String key = '', query = '', error = '';
  int offset = 0;
  int listVersion = 0;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> load() async {
    if (busy) return;
    listVersion++;
    setState(() => busy = true);
    try {
      if (tabs.isEmpty) {
        tabs = await widget.api.work('document', 'workspace_options') as List;
        if (tabs.isNotEmpty) key = tabs.first['key'];
      }
      final next = key.isEmpty
          ? <String, dynamic>{}
          : await widget.api.work(key, 'page_data', [query, offset]) as RowData;
      if (mounted) {
        setState(() {
          data = next;
          error = '';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => error = '$e');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Future<void> refreshVisible() async {
    if (busy || key.isEmpty) return;
    final version = listVersion;
    try {
      final next =
          await widget.api.work(key, 'page_data', [query, offset]) as RowData;
      if (mounted && !busy && version == listVersion) {
        setState(() {
          data = next;
          error = '';
        });
      }
    } catch (_) {
      // Preserve the last list until the next refresh or a manual retry.
    }
  }

  Future<void> open(int? id) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            _WorkspaceItemPage(api: widget.api, model: key, itemId: id),
      ),
    );
    if (mounted) await load();
  }

  void move(int direction) {
    offset += 50 * direction;
    load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: widget.leading,
      title: const Text('Không gian nội bộ'),
      actions: [
        IconButton(
          tooltip: 'Tải lại',
          onPressed: busy ? null : load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: RefreshIndicator(
      onRefresh: load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (key.isNotEmpty) ...[
            InputDecorator(
              decoration: const InputDecoration(labelText: 'Chức năng'),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: key,
                  isExpanded: true,
                  menuMaxHeight: 440,
                  items: [
                    for (final tab in tabs)
                      DropdownMenuItem<String>(
                        value: tab['key'],
                        child: Text(tab['title']),
                      ),
                  ],
                  onChanged: busy
                      ? null
                      : (value) {
                          if (value == null || value == key) return;
                          setState(() {
                            key = value;
                            query = '';
                            offset = 0;
                            data = {};
                          });
                          search.clear();
                          load();
                        },
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: search,
              decoration: InputDecoration(
                labelText: 'Tìm theo tên',
                suffixIcon: IconButton(
                  tooltip: 'Tìm',
                  onPressed: busy
                      ? null
                      : () {
                          query = search.text;
                          offset = 0;
                          load();
                        },
                  icon: const Icon(Icons.search),
                ),
              ),
              onSubmitted: busy
                  ? null
                  : (value) {
                      query = value;
                      offset = 0;
                      load();
                    },
            ),
            if (data['create'] == true)
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: busy ? null : () => open(null),
                  child: const Text('Mới'),
                ),
              ),
          ],
          if (busy) const LinearProgressIndicator(),
          if (error.isNotEmpty)
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (!busy &&
              error.isEmpty &&
              (data['rows'] as List?)?.isEmpty == true)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Text('Chưa có mục nào.'),
            ),
          for (final row in data['rows'] as List? ?? [])
            Card(
              child: ListTile(
                title: Text(
                  row['name'],
                  style: const TextStyle(
                    color: odooPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(row['state']),
                trailing: const Icon(Icons.chevron_right),
                onTap: busy ? null : () => open(row['id']),
              ),
            ),
          Wrap(
            spacing: 8,
            children: [
              if (offset > 0)
                TextButton(
                  onPressed: busy ? null : () => move(-1),
                  child: const Text('Trang trước'),
                ),
              if (data['more'] == true)
                TextButton(
                  onPressed: busy ? null : () => move(1),
                  child: const Text('Trang sau'),
                ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _WorkspaceItemPage extends StatefulWidget {
  const _WorkspaceItemPage({
    required this.api,
    required this.model,
    required this.itemId,
  });
  final Odoo api;
  final String model;
  final int? itemId;

  @override
  State<_WorkspaceItemPage> createState() => _WorkspaceItemPageState();
}

class _WorkspaceItemPageState extends State<_WorkspaceItemPage> {
  final form = GlobalKey<FormState>();
  RowData? item;
  RowData changes = {};
  int generation = 0;
  String error = '';
  bool busy = false;
  bool get changed => changes.entries.any((e) => e.value != value(e.key));
  String value(String key) => item?['values'][key]?.toString() ?? '';

  @override
  void initState() {
    super.initState();
    run(() => load(widget.itemId));
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await task();
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load(int? id) async {
    final next =
        await widget.api.work(
              widget.model,
              id == null ? 'item_template' : 'item_data',
              id == null
                  ? []
                  : [
                      [id],
                    ],
            )
            as RowData;
    if (mounted) {
      setState(() {
        item = next;
        changes = {};
        generation++;
      });
    }
  }

  Future<void> attach() => run(() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: [
        'pdf',
        'txt',
        'png',
        'jpg',
        'jpeg',
        'docx',
        'xlsx',
        'pptx',
      ],
    );
    if (file == null) return;
    const maxBytes = 5 * 1024 * 1024;
    final size = await file.length();
    if (size == null || size > maxBytes) throw 'Dung lượng tối đa là 5 MB.';
    final bytes = await file.readAsBytes();
    if (bytes.length > maxBytes) throw 'Dung lượng tối đa là 5 MB.';
    if (mounted) {
      setState(() {
        changes['payload'] = base64Encode(bytes);
        changes['filename'] = file.name;
      });
    }
  });

  Future<void> download() => run(() async {
    final file = await widget.api.work(widget.model, 'download_file', [
      [item!['id']],
    ]);
    await FilePicker.saveFile(
      fileName: file['filename'],
      bytes: base64Decode(file['data']),
    );
  });

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    await run(() async {
      final values = <String, dynamic>{
        for (final field in item!['fields'])
          if (field['edit'] == true && field['kind'] != 'file')
            field['key']: value(field['key']),
        ...changes,
      };
      final id =
          await widget.api.work(widget.model, 'save_item', [
                item!['id'] ?? false,
                item!['revision'] ?? false,
                values,
              ])
              as int;
      await load(id);
    });
  }

  Future<void> apply(RowData action) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(action['label']),
        content: Text(item!['title']),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xác nhận'),
          ),
        ],
      ),
    );
    if (!mounted || approved != true) return;
    await run(() async {
      final id = item!['id'] as int;
      await widget.api.work(widget.model, 'apply_action', [
        [id],
        action['key'],
        item!['revision'],
      ]);
      await load(id);
    });
  }

  Future<void> openLink(String value) => run(() async {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !['tel', 'https'].contains(uri.scheme) ||
        !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      throw 'Thiết bị không mở được liên kết này.';
    }
  });

  Widget field(RowData spec) {
    final String name = spec['key'], label = spec['label'], kind = spec['kind'];
    final data = value(name);
    final input = (changes[name] ?? data).toString();
    final edit = spec['edit'] == true;
    String? validate(String? input) =>
        spec['required'] == true && (input ?? '').trim().isEmpty
        ? 'Nhập $label'
        : null;
    if (kind == 'file') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (edit)
            OutlinedButton.icon(
              onPressed: busy ? null : attach,
              icon: const Icon(Icons.attach_file),
              label: const Text('Chọn tệp'),
            ),
          if (changes['filename'] != null) Text(changes['filename']),
          if (data.isNotEmpty)
            TextButton.icon(
              onPressed: busy ? null : download,
              icon: const Icon(Icons.download),
              label: Text('Tải tệp · $data'),
            ),
        ],
      );
    }
    if (!edit) {
      return ListTile(
        title: Text(label),
        subtitle: Text(
          data.isEmpty
              ? '—'
              : kind == 'datetime'
              ? data.replaceFirst('T', ' ')
              : data,
        ),
        contentPadding: EdgeInsets.zero,
      );
    }
    if (spec['options'] is Map) {
      final options = spec['options'] as Map;
      return DropdownButtonFormField<String>(
        key: ValueKey((generation, name)),
        isExpanded: true,
        initialValue: options.containsKey(input) ? input : null,
        decoration: InputDecoration(labelText: label),
        items: options.entries
            .map(
              (e) => DropdownMenuItem(
                value: e.key as String,
                child: Text(e.value),
              ),
            )
            .toList(),
        onChanged: busy ? null : (v) => setState(() => changes[name] = v ?? ''),
        validator: validate,
      );
    }
    if (kind == 'date' || kind == 'datetime') {
      final current = (changes[name] ?? data) as String;
      return FormField<String>(
        key: ValueKey((generation, name, current)),
        initialValue: current,
        validator: validate,
        builder: (s) => InputDecorator(
          decoration: InputDecoration(labelText: label, errorText: s.errorText),
          child: TextButton.icon(
            icon: const Icon(Icons.calendar_today),
            label: Text(
              current.isEmpty ? 'Chọn ngày' : current.replaceFirst('T', ' '),
            ),
            onPressed: busy
                ? null
                : () async {
                    final date = await showDatePicker(
                      context: context,
                      initialDate: DateTime.tryParse(current) ?? DateTime.now(),
                      firstDate: DateTime(1900),
                      lastDate: DateTime(2200),
                    );
                    if (!mounted || date == null) return;
                    var wire = date.toIso8601String().substring(0, 10);
                    if (kind == 'datetime') {
                      final previous = DateTime.tryParse(current);
                      final selected = await showTimePicker(
                        context: context,
                        initialTime: previous == null
                            ? const TimeOfDay(hour: 9, minute: 0)
                            : TimeOfDay.fromDateTime(previous),
                      );
                      if (!mounted || selected == null) return;
                      final hour = selected.hour.toString().padLeft(2, '0');
                      final minute = selected.minute.toString().padLeft(2, '0');
                      wire += 'T$hour:$minute';
                    }
                    setState(() => changes[name] = wire);
                  },
          ),
        ),
      );
    }
    return TextFormField(
      key: ValueKey((generation, name)),
      initialValue: input,
      enabled: !busy,
      decoration: InputDecoration(labelText: label),
      maxLines: kind == 'long' ? 4 : 1,
      maxLength: name == 'name' ? 180 : null,
      keyboardType: kind == 'decimal'
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      validator: validate,
      onChanged: (v) => setState(() => changes[name] = v),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(item?['title'] ?? 'Không gian nội bộ')),
    body: Form(
      key: form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (busy) const LinearProgressIndicator(),
          if (error.isNotEmpty)
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (item == null && !busy)
            TextButton(
              onPressed: () => run(() => load(widget.itemId)),
              child: const Text('Tải lại'),
            ),
          if ((item?['state'] ?? '') != '')
            Align(
              alignment: Alignment.centerLeft,
              child: Chip(label: Text(item!['state'])),
            ),
          for (final spec in item?['fields'] as List? ?? [])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: field(spec),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              if (item?['edit'] == true)
                FilledButton(
                  onPressed: busy ? null : save,
                  child: const Text('Lưu'),
                ),
              for (final link in item?['links'] as List? ?? [])
                OutlinedButton(
                  onPressed: busy ? null : () => openLink(link['url']),
                  child: Text(link['label']),
                ),
              for (final action in item?['actions'] as List? ?? [])
                OutlinedButton(
                  onPressed: busy || changed ? null : () => apply(action),
                  child: Text(action['label']),
                ),
            ],
          ),
        ],
      ),
    ),
  );
}
