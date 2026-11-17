import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import '../providers/avatar_config_provider.dart';
import '../../core/utils/sip_client_data_codec.dart';

/// Developer-only page — shows the local avatar URL and its decoded base64
/// configuration object.  Accessible from Settings → Developer → Avatar Config.
class DebugAvatarConfigPage extends StatelessWidget {
  const DebugAvatarConfigPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final avatarUrl = AvatarConfigProvider().getLocalAvatarUrl();
    final avatarQParam = Uri.tryParse(avatarUrl)?.queryParameters['q'];
    final avatarConfig = SipClientDataCodec.decodeBase64JsonMap(avatarQParam);

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        backgroundColor: colorScheme.surfaceContainerLow,
        title: const Text('Avatar Config'),
        centerTitle: false,
        automaticallyImplyLeading: false,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── URL ────────────────────────────────────────────────────
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.link_rounded, size: 18, color: colorScheme.primary),
                      const SizedBox(width: 8),
                      Text('URL', style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SelectableText(
                    avatarUrl.isNotEmpty ? avatarUrl : '—',
                    style: textTheme.bodySmall?.copyWith(fontFamily: 'monospace', color: colorScheme.onSurface),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // ── Decoded config ─────────────────────────────────────────
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.data_object_rounded, size: 18, color: colorScheme.primary),
                      const SizedBox(width: 8),
                      Text('Decoded Config', style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SelectableText(
                      avatarConfig != null
                          ? const JsonEncoder.withIndent('  ').convert(avatarConfig)
                          : '(no avatar config)',
                      style: textTheme.bodySmall?.copyWith(fontFamily: 'monospace', color: colorScheme.onSurface),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
