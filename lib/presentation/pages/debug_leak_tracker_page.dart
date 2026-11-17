import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:leak_tracker/leak_tracker.dart';

/// Developer-only page — collects and displays memory leak data from LeakTracking.
/// Accessible from Settings → Developer → Memory Leaks.
class DebugLeakTrackerPage extends StatefulWidget {
  const DebugLeakTrackerPage({super.key});

  @override
  State<DebugLeakTrackerPage> createState() => _DebugLeakTrackerPageState();
}

class _DebugLeakTrackerPageState extends State<DebugLeakTrackerPage> {
  String _output = 'Press "Collect Leaks" to run a check.';
  bool _loading = false;
  int _notGCed = 0;
  int _notDisposed = 0;
  int _gcedLate = 0;

  Future<void> _collectLeaks() async {
    setState(() {
      _loading = true;
      _output = 'Collecting…';
    });

    try {
      final leaks = await LeakTracking.collectLeaks();
      final buffer = StringBuffer();

      _notGCed = leaks.notGCed.length;
      _notDisposed = leaks.notDisposed.length;
      _gcedLate = leaks.gcedLate.length;

      if (leaks.notGCed.isEmpty && leaks.notDisposed.isEmpty && leaks.gcedLate.isEmpty) {
        buffer.writeln('No leaks detected.');
      } else {
        if (leaks.notDisposed.isNotEmpty) {
          buffer.writeln('══ NOT DISPOSED (${leaks.notDisposed.length}) ══');
          for (final leak in leaks.notDisposed) {
            buffer.writeln('  • ${leak.type}');
            if (leak.context != null) buffer.writeln('    context: ${leak.context}');
            buffer.writeln();
          }
        }

        if (leaks.notGCed.isNotEmpty) {
          buffer.writeln('══ NOT GC\'d (${leaks.notGCed.length}) ══');
          for (final leak in leaks.notGCed) {
            buffer.writeln('  • ${leak.type}');
            if (leak.context != null) buffer.writeln('    context: ${leak.context}');
            buffer.writeln();
          }
        }

        if (leaks.gcedLate.isNotEmpty) {
          buffer.writeln('══ GC\'d LATE (${leaks.gcedLate.length}) ══');
          for (final leak in leaks.gcedLate) {
            buffer.writeln('  • ${leak.type}');
            if (leak.context != null) buffer.writeln('    context: ${leak.context}');
            buffer.writeln();
          }
        }
      }

      setState(() => _output = buffer.toString());
    } catch (e, st) {
      setState(() => _output = 'Error collecting leaks:\n$e\n\n$st');
    } finally {
      setState(() => _loading = false);
    }
  }

  void _copyToClipboard() {
    Clipboard.setData(ClipboardData(text: _output));
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Copied to clipboard'), duration: Duration(seconds: 2)));
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final hasLeaks = _notGCed + _notDisposed + _gcedLate > 0;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        backgroundColor: colorScheme.surfaceContainerLow,
        title: const Text('Memory Leaks'),
        centerTitle: false,
        automaticallyImplyLeading: false,
        actions: [
          IconButton(icon: const Icon(Icons.copy_rounded), tooltip: 'Copy to clipboard', onPressed: _copyToClipboard),
        ],
      ),
      body: Column(
        children: [
          // Summary chips
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Row(
              children: [
                _chip(colorScheme, 'Not disposed', _notDisposed, _notDisposed > 0 ? colorScheme.errorContainer : null),
                const SizedBox(width: 8),
                _chip(colorScheme, 'Not GC\'d', _notGCed, _notGCed > 0 ? colorScheme.errorContainer : null),
                const SizedBox(width: 8),
                _chip(colorScheme, 'GC\'d late', _gcedLate, _gcedLate > 0 ? colorScheme.tertiaryContainer : null),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Output area
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: hasLeaks ? colorScheme.error.withValues(alpha: 0.4) : colorScheme.outlineVariant,
                  ),
                ),
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : SingleChildScrollView(
                        child: SelectableText(
                          _output,
                          style: textTheme.bodySmall?.copyWith(
                            fontFamily: 'monospace',
                            color: colorScheme.onSurface,
                            height: 1.6,
                          ),
                        ),
                      ),
              ),
            ),
          ),

          // Actions
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Row(
              children: [
                if (!kReleaseMode)
                  FilledButton.icon(
                    onPressed: _loading ? null : _collectLeaks,
                    icon: _loading
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.search_rounded),
                    label: const Text('Collect Leaks'),
                  )
                else
                  Text(
                    'Leak tracking unavailable in release mode.',
                    style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                const SizedBox(width: 12),
                OutlinedButton.icon(
                  onPressed: _copyToClipboard,
                  icon: const Icon(Icons.copy_rounded),
                  label: const Text('Copy'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(ColorScheme colorScheme, String label, int count, Color? bgColor) {
    return Chip(
      backgroundColor: bgColor ?? colorScheme.surfaceContainerHighest,
      label: Text(
        '$label: $count',
        style: TextStyle(
          fontSize: 12,
          color: bgColor != null ? colorScheme.onErrorContainer : colorScheme.onSurfaceVariant,
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4),
    );
  }
}
