import 'dart:convert';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Developer-only page — shows all SharedPreferences key-value pairs and the
/// file path on disk.  Accessible from Settings → Developer → SharedPreferences.
class DebugSharedPrefsPage extends StatefulWidget {
  const DebugSharedPrefsPage({super.key});

  @override
  State<DebugSharedPrefsPage> createState() => _DebugSharedPrefsPageState();
}

class _DebugSharedPrefsPageState extends State<DebugSharedPrefsPage> {
  Map<String, Object>? _entries;
  String _filePath = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final all = <String, Object>{};
    for (final key in prefs.getKeys()) {
      final v = prefs.get(key);
      if (v != null) all[key] = v;
    }
    String path = '';
    try {
      final dir = await getApplicationSupportDirectory();
      path = '${dir.path}${Platform.pathSeparator}shared_preferences.json';
    } catch (_) {}
    if (mounted) {
      setState(() {
        _entries = all;
        _filePath = path;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        backgroundColor: colorScheme.surfaceContainerLow,
        title: const Text('SharedPreferences'),
        centerTitle: false,
        automaticallyImplyLeading: false,
        actions: [IconButton(icon: const Icon(Icons.refresh_rounded), tooltip: 'Reload', onPressed: _load)],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── File path ──────────────────────────────────────────────
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Icon(Icons.folder_outlined, size: 18, color: colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SelectableText(
                      _filePath.isNotEmpty ? _filePath : '—',
                      style: textTheme.bodySmall?.copyWith(fontFamily: 'monospace', color: colorScheme.onSurface),
                    ),
                  ),
                  if (_filePath.isNotEmpty && Platform.isWindows) ...[
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      icon: const Icon(Icons.folder_open_rounded, size: 18),
                      tooltip: 'Open folder in Explorer',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Process.run('explorer', [File(_filePath).parent.path]),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 20),

            // ── Key-value pairs ────────────────────────────────────────
            Row(
              children: [
                Text('Stored Keys', style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
                if (_entries != null) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${_entries!.length}',
                      style: textTheme.labelSmall?.copyWith(
                        color: colorScheme.onPrimaryContainer,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            if (_entries == null)
              const Center(
                child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()),
              )
            else if (_entries!.isEmpty)
              Text('(empty)', style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant))
            else
              ...(_entries!.entries.toList()..sort((a, b) => a.key.compareTo(b.key))).map(
                (e) => _entry(e.key, e.value, colorScheme, textTheme),
              ),
          ],
        ),
      ),
    );
  }

  Widget _entry(String key, Object value, ColorScheme cs, TextTheme tt) {
    dynamic jsonValue;
    if (value is String) {
      try {
        final decoded = jsonDecode(value);
        if (decoded is Map || decoded is List) jsonValue = decoded;
      } catch (_) {}
    } else if (value is List) {
      jsonValue = value;
    }

    if (jsonValue != null) {
      final pretty = const JsonEncoder.withIndent('  ').convert(jsonValue);
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(key, style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            const SizedBox(height: 4),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(8)),
              child: SelectableText(
                pretty,
                style: tt.bodySmall?.copyWith(fontFamily: 'monospace', color: cs.onSurface),
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 200,
            child: Text(key, style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          ),
          Expanded(
            child: SelectableText(value.toString(), style: tt.bodySmall?.copyWith(color: cs.onSurface)),
          ),
        ],
      ),
    );
  }
}
