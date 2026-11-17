import 'package:material_ui/material_ui.dart';

/// A developer-only page that showcases every Material 3 surface, colour role,
/// typography style, button variant, chip, card, and container pattern used in
/// the app.  Accessible from Settings → Developer Tools.
class DebugUiKitPage extends StatefulWidget {
  const DebugUiKitPage({super.key});

  @override
  State<DebugUiKitPage> createState() => _DebugUiKitPageState();
}

class _DebugUiKitPageState extends State<DebugUiKitPage> {
  bool _switchValue = true;
  bool _checkValue = true;
  double _sliderValue = 0.4;
  int _selectedChip = 0;

  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return ScaffoldMessenger(
      key: _messengerKey,
      child: Scaffold(
        backgroundColor: colorScheme.surface,
        appBar: AppBar(
          backgroundColor: colorScheme.surfaceContainerLow,
          title: const Text('UI Kit'),
          centerTitle: false,
          automaticallyImplyLeading: false,
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Typography ─────────────────────────────────────────────
              _sectionHeader('Typography', Icons.text_fields_rounded, colorScheme, textTheme),
              const SizedBox(height: 12),
              _showcaseCard(colorScheme, [
                _typographyRow('displayLarge', textTheme.displayLarge),
                _typographyRow('displayMedium', textTheme.displayMedium),
                _typographyRow('displaySmall', textTheme.displaySmall),
                _typographyRow('headlineLarge', textTheme.headlineLarge),
                _typographyRow('headlineMedium', textTheme.headlineMedium),
                _typographyRow('headlineSmall', textTheme.headlineSmall),
                _typographyRow('titleLarge', textTheme.titleLarge),
                _typographyRow('titleMedium', textTheme.titleMedium),
                _typographyRow('titleSmall', textTheme.titleSmall),
                _typographyRow('bodyLarge', textTheme.bodyLarge),
                _typographyRow('bodyMedium', textTheme.bodyMedium),
                _typographyRow('bodySmall', textTheme.bodySmall),
                _typographyRow('labelLarge', textTheme.labelLarge),
                _typographyRow('labelMedium', textTheme.labelMedium),
                _typographyRow('labelSmall', textTheme.labelSmall),
              ]),
              const SizedBox(height: 24),

              // ── Colour Roles ───────────────────────────────────────────
              _sectionHeader('Colour Roles', Icons.palette_rounded, colorScheme, textTheme),
              const SizedBox(height: 12),
              _colourRolePairs(colorScheme),
              const SizedBox(height: 24),

              // ── Theme Palette ──────────────────────────────────────────
              _sectionHeader('Theme Palette', Icons.color_lens_rounded, colorScheme, textTheme),
              const SizedBox(height: 12),
              _showcaseCard(colorScheme, [_themePaletteSwatches(colorScheme, textTheme)]),
              const SizedBox(height: 24),

              // ── Surfaces ───────────────────────────────────────────────
              _sectionHeader('Surfaces', Icons.layers_rounded, colorScheme, textTheme),
              const SizedBox(height: 12),
              _surfaceStrip(colorScheme, textTheme),
              const SizedBox(height: 24),

              // ── Buttons ────────────────────────────────────────────────
              _sectionHeader('Buttons', Icons.smart_button_rounded, colorScheme, textTheme),
              const SizedBox(height: 12),
              _showcaseCard(colorScheme, [
                _buttonRow(colorScheme),
                const SizedBox(height: 12),
                _iconButtonRow(colorScheme),
              ]),
              const SizedBox(height: 24),

              // ── Chips ──────────────────────────────────────────────────
              _sectionHeader('Chips', Icons.label_rounded, colorScheme, textTheme),
              const SizedBox(height: 12),
              _showcaseCard(colorScheme, [_chipRow(colorScheme)]),
              const SizedBox(height: 24),

              // ── Form Controls ──────────────────────────────────────────
              _sectionHeader('Form Controls', Icons.tune_rounded, colorScheme, textTheme),
              const SizedBox(height: 12),
              _showcaseCard(colorScheme, [
                SwitchListTile(
                  value: _switchValue,
                  onChanged: (v) => setState(() => _switchValue = v),
                  title: Text('Switch', style: textTheme.bodyMedium),
                  subtitle: Text(_switchValue ? 'On' : 'Off', style: textTheme.bodySmall),
                ),
                CheckboxListTile(
                  value: _checkValue,
                  onChanged: (v) => setState(() => _checkValue = v ?? false),
                  title: Text('Checkbox', style: textTheme.bodyMedium),
                ),
                ListTile(
                  title: Text('Slider', style: textTheme.bodyMedium),
                  subtitle: Slider(value: _sliderValue, onChanged: (v) => setState(() => _sliderValue = v)),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: TextField(
                    decoration: InputDecoration(
                      labelText: 'Text field',
                      hintText: 'Type something…',
                      prefixIcon: Icon(Icons.edit_rounded),
                    ),
                  ),
                ),
              ]),
              const SizedBox(height: 24),

              // ── Cards ──────────────────────────────────────────────────
              _sectionHeader('Cards', Icons.grid_view_rounded, colorScheme, textTheme),
              const SizedBox(height: 12),
              _cardShowcase(colorScheme, textTheme),
              const SizedBox(height: 24),

              // ── List Tiles ─────────────────────────────────────────────
              _sectionHeader('List Tiles', Icons.list_rounded, colorScheme, textTheme),
              const SizedBox(height: 12),
              _showcaseCard(colorScheme, [
                ListTile(
                  leading: Icon(Icons.star_rounded, color: colorScheme.primary),
                  title: const Text('Standard list tile'),
                  subtitle: const Text('With subtitle and leading icon'),
                  trailing: const Icon(Icons.chevron_right),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: colorScheme.primaryContainer,
                    child: Icon(Icons.person_rounded, color: colorScheme.onPrimaryContainer),
                  ),
                  title: const Text('List tile with avatar'),
                  subtitle: const Text('CircleAvatar leading widget'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.info_rounded, color: colorScheme.tertiary),
                  title: const Text('Tertiary accent tile'),
                  trailing: Switch(value: true, onChanged: (_) {}),
                ),
              ]),
              const SizedBox(height: 24),

              // ── Dialogs / Banners ──────────────────────────────────────
              _sectionHeader('Dialogs & Banners', Icons.notification_important_rounded, colorScheme, textTheme),
              const SizedBox(height: 12),
              _showcaseCard(colorScheme, [
                Row(
                  children: [
                    FilledButton(
                      onPressed: () => showDialog(
                        context: context,
                        useRootNavigator: false,
                        builder: (dialogContext) => AlertDialog(
                          icon: Icon(Icons.info_rounded, color: colorScheme.primary),
                          title: const Text('Example dialog'),
                          content: const Text('This is the dialog body text explaining the action.'),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
                            FilledButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Confirm')),
                          ],
                        ),
                      ),
                      child: const Text('Open Dialog'),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton(
                      onPressed: () => _messengerKey.currentState?.showSnackBar(
                        SnackBar(
                          content: const Text('This is a snackbar'),
                          action: SnackBarAction(label: 'Undo', onPressed: () {}),
                        ),
                      ),
                      child: const Text('Show Snackbar'),
                    ),
                  ],
                ),
              ]),
              const SizedBox(height: 24),

              // ── Containers ─────────────────────────────────────────────
              _sectionHeader('Containers', Icons.crop_square_rounded, colorScheme, textTheme),
              const SizedBox(height: 12),
              _containerShowcase(colorScheme, textTheme),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }

  // ── Helpers ─────────────────────────────────────────────────────────────

  Widget _themePaletteSwatches(ColorScheme cs, TextTheme tt) {
    final entries = [
      ('primary', cs.primary),
      ('onPrimary', cs.onPrimary),
      ('primaryContainer', cs.primaryContainer),
      ('onPrimaryContainer', cs.onPrimaryContainer),
      ('secondary', cs.secondary),
      ('onSecondary', cs.onSecondary),
      ('secondaryContainer', cs.secondaryContainer),
      ('onSecondaryContainer', cs.onSecondaryContainer),
      ('tertiary', cs.tertiary),
      ('onTertiary', cs.onTertiary),
      ('tertiaryContainer', cs.tertiaryContainer),
      ('onTertiaryContainer', cs.onTertiaryContainer),
      ('error', cs.error),
      ('onError', cs.onError),
      ('errorContainer', cs.errorContainer),
      ('onErrorContainer', cs.onErrorContainer),
      ('surface', cs.surface),
      ('onSurface', cs.onSurface),
      ('onSurfaceVariant', cs.onSurfaceVariant),
      ('surfaceContainerLowest', cs.surfaceContainerLowest),
      ('surfaceContainerLow', cs.surfaceContainerLow),
      ('surfaceContainer', cs.surfaceContainer),
      ('surfaceContainerHigh', cs.surfaceContainerHigh),
      ('surfaceContainerHighest', cs.surfaceContainerHighest),
      ('inverseSurface', cs.inverseSurface),
      ('onInverseSurface', cs.onInverseSurface),
      ('inversePrimary', cs.inversePrimary),
      ('outline', cs.outline),
      ('outlineVariant', cs.outlineVariant),
      ('shadow', cs.shadow),
      ('scrim', cs.scrim),
    ];

    String hexOf(Color c) => '#${c.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Wrap(
        spacing: 12,
        runSpacing: 14,
        children: entries.map((e) {
          final label = e.$1;
          final color = e.$2;
          final hex = hexOf(color);
          final onColor = color.computeLuminance() > 0.35 ? Colors.black87 : Colors.white70;
          return SizedBox(
            width: 76,
            child: Column(
              children: [
                Tooltip(
                  message: '$label\n$hex',
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5), width: 1),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      hex.substring(1, 4),
                      style: TextStyle(
                        fontSize: 8,
                        fontFamily: 'monospace',
                        color: onColor,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: tt.labelSmall?.copyWith(fontSize: 9, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _sectionHeader(String title, IconData icon, ColorScheme cs, TextTheme tt) {
    return Row(
      children: [
        Icon(icon, size: 20, color: cs.primary),
        const SizedBox(width: 8),
        Text(title, style: tt.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
      ],
    );
  }

  Widget _showcaseCard(ColorScheme cs, List<Widget> children) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(color: cs.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
    );
  }

  Widget _typographyRow(String name, TextStyle? style) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          SizedBox(
            width: 150,
            child: Text(
              name,
              style: const TextStyle(fontSize: 11, color: Colors.grey, fontFamily: 'monospace'),
            ),
          ),
          Expanded(
            child: Text('The quick brown fox', style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }

  Widget _colourRolePairs(ColorScheme cs) {
    final pairs = [
      ('primary', cs.primary, 'onPrimary', cs.onPrimary),
      ('primaryContainer', cs.primaryContainer, 'onPrimaryContainer', cs.onPrimaryContainer),
      ('secondary', cs.secondary, 'onSecondary', cs.onSecondary),
      ('secondaryContainer', cs.secondaryContainer, 'onSecondaryContainer', cs.onSecondaryContainer),
      ('tertiary', cs.tertiary, 'onTertiary', cs.onTertiary),
      ('tertiaryContainer', cs.tertiaryContainer, 'onTertiaryContainer', cs.onTertiaryContainer),
      ('error', cs.error, 'onError', cs.onError),
      ('errorContainer', cs.errorContainer, 'onErrorContainer', cs.onErrorContainer),
    ];
    return Column(children: pairs.map((p) => _colourPairRow(p.$1, p.$2, p.$3, p.$4)).toList());
  }

  Widget _colourPairRow(String bgName, Color bg, String fgName, Color fg) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              color: bg,
              child: Text(
                bgName,
                style: TextStyle(color: fg, fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              color: fg,
              child: Text(fgName, style: TextStyle(color: bg, fontSize: 11)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _surfaceStrip(ColorScheme cs, TextTheme tt) {
    final surfaces = [
      ('surface', cs.surface),
      ('surfaceContainerLowest', cs.surfaceContainerLowest),
      ('surfaceContainerLow', cs.surfaceContainerLow),
      ('surfaceContainer', cs.surfaceContainer),
      ('surfaceContainerHigh', cs.surfaceContainerHigh),
      ('surfaceContainerHighest', cs.surfaceContainerHighest),
      ('inverseSurface', cs.inverseSurface),
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: surfaces.map((s) {
        final onColor = s.$2.computeLuminance() > 0.35 ? Colors.black87 : Colors.white70;
        return Container(
          width: 130,
          height: 64,
          decoration: BoxDecoration(
            color: s.$2,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.4)),
          ),
          alignment: Alignment.center,
          padding: const EdgeInsets.all(8),
          child: Text(
            s.$1,
            textAlign: TextAlign.center,
            style: tt.labelSmall?.copyWith(color: onColor, fontSize: 10),
          ),
        );
      }).toList(),
    );
  }

  Widget _buttonRow(ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          FilledButton(onPressed: () {}, child: const Text('Filled')),
          FilledButton.tonal(onPressed: () {}, child: const Text('Tonal')),
          ElevatedButton(onPressed: () {}, child: const Text('Elevated')),
          OutlinedButton(onPressed: () {}, child: const Text('Outlined')),
          TextButton(onPressed: () {}, child: const Text('Text')),
          FilledButton(onPressed: null, child: const Text('Disabled')),
        ],
      ),
    );
  }

  Widget _iconButtonRow(ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          IconButton(icon: const Icon(Icons.favorite_rounded), onPressed: () {}),
          IconButton.filled(icon: const Icon(Icons.favorite_rounded), onPressed: () {}),
          IconButton.filledTonal(icon: const Icon(Icons.favorite_rounded), onPressed: () {}),
          IconButton.outlined(icon: const Icon(Icons.favorite_rounded), onPressed: () {}),
          const Text('← icon buttons', style: TextStyle(fontSize: 12, color: Colors.grey)),
        ],
      ),
    );
  }

  Widget _chipRow(ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilterChip(
            label: const Text('Filter'),
            selected: _selectedChip == 0,
            onSelected: (_) => setState(() => _selectedChip = 0),
          ),
          FilterChip(
            label: const Text('Selected'),
            selected: _selectedChip == 1,
            onSelected: (_) => setState(() => _selectedChip = 1),
          ),
          InputChip(label: const Text('Input'), onDeleted: () {}),
          ActionChip(label: const Text('Action'), onPressed: () {}),
          const Chip(label: Text('Static')),
          Chip(
            avatar: CircleAvatar(
              backgroundColor: cs.primary,
              child: const Text('A', style: TextStyle(fontSize: 10)),
            ),
            label: const Text('With Avatar'),
          ),
        ],
      ),
    );
  }

  Widget _cardShowcase(ColorScheme cs, TextTheme tt) {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        _namedCard(
          'Card (elevated)',
          cs,
          tt,
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Elevated Card', style: tt.titleSmall),
                  const SizedBox(height: 4),
                  Text('Default card surface.', style: tt.bodySmall),
                ],
              ),
            ),
          ),
        ),
        _namedCard(
          'Card (filled)',
          cs,
          tt,
          child: Card.filled(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Filled Card', style: tt.titleSmall),
                  const SizedBox(height: 4),
                  Text('surfaceContainerHighest.', style: tt.bodySmall),
                ],
              ),
            ),
          ),
        ),
        _namedCard(
          'Card (outlined)',
          cs,
          tt,
          child: Card.outlined(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Outlined Card', style: tt.titleSmall),
                  const SizedBox(height: 4),
                  Text('With outline border.', style: tt.bodySmall),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _namedCard(String name, ColorScheme cs, TextTheme tt, {required Widget child}) {
    return SizedBox(
      width: 210,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name, style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant, fontSize: 10)),
          const SizedBox(height: 4),
          child,
        ],
      ),
    );
  }

  Widget _containerShowcase(ColorScheme cs, TextTheme tt) {
    // (label, background, onBackground, borderRadius)
    final containers = [
      ('surfaceContainerLow\nborderRadius 8', cs.surfaceContainerLow, cs.onSurface, 8.0),
      ('surfaceContainerLow\nborderRadius 12', cs.surfaceContainerLow, cs.onSurface, 12.0),
      ('primaryContainer\nborderRadius 12', cs.primaryContainer, cs.onPrimaryContainer, 12.0),
      ('secondaryContainer\nborderRadius 16', cs.secondaryContainer, cs.onSecondaryContainer, 16.0),
      ('tertiaryContainer\nborderRadius 24', cs.tertiaryContainer, cs.onTertiaryContainer, 24.0),
      ('errorContainer\nborderRadius 12', cs.errorContainer, cs.onErrorContainer, 12.0),
    ];
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: containers.map((c) {
        final onColor = c.$3;
        return Container(
          width: 180,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: c.$2, borderRadius: BorderRadius.circular(c.$4)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Container', style: tt.titleSmall?.copyWith(color: onColor)),
              const SizedBox(height: 4),
              Text(c.$1, style: tt.bodySmall?.copyWith(color: onColor.withValues(alpha: 0.7), fontSize: 10)),
            ],
          ),
        );
      }).toList(),
    );
  }
}
