import 'package:material_ui/material_ui.dart';
import '../../data/services/dicebear_avatar_service.dart';
import '../providers/avatar_config_provider.dart';

/// Shared avatar editor widget used in both AvatarEditorPage and WelcomeSetupPage
class AvatarEditorWidget extends StatefulWidget {
  final AvatarConfigProvider avatarProvider;
  final String? seed; // Optional seed for preview (used in welcome setup)

  const AvatarEditorWidget({super.key, required this.avatarProvider, this.seed});

  @override
  State<AvatarEditorWidget> createState() => _AvatarEditorWidgetState();
}

class _AvatarEditorWidgetState extends State<AvatarEditorWidget> {
  String _selectedSection = 'skinColor';

  // Section names
  final List<String> _sections = [
    'skinColor',
    'eyebrows',
    'eyes',
    'mouth',
    'hair',
    'headwear',
    'facialHair',
    'accessories',
    'clothing',
  ];

  String _formatSectionName(String section) {
    if (section == 'lannexus') {
      return 'Lan Nexus';
    }

    // Convert camelCase to Title Case
    final result = section.replaceAllMapped(RegExp(r'([A-Z])'), (match) => ' ${match.group(0)}');
    return result[0].toUpperCase() + result.substring(1);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Row(
      children: [
        // Left panel - Section toggles
        Container(
          width: 200,
          color: colorScheme.surfaceContainerLow,
          child: ListView.builder(
            itemCount: _sections.length,
            itemBuilder: (context, index) {
              final section = _sections[index];
              final isSelected = _selectedSection == section;
              return ListTile(
                selected: isSelected,
                selectedTileColor: colorScheme.primaryContainer,
                title: Text(_formatSectionName(section)),
                onTap: () {
                  setState(() {
                    _selectedSection = section;
                  });
                },
              );
            },
          ),
        ),

        // Center - Large avatar preview
        Expanded(
          flex: 2,
          child: Center(
            child: ListenableBuilder(
              listenable: widget.avatarProvider,
              builder: (context, _) {
                return Hero(
                  tag: 'avatar-hero',
                  child: DiceBearAvatarService.toCircularAvatar(
                    widget.avatarProvider.generateAvatarWithFeatures(
                      seed: widget.seed,
                      size: 300,
                      backgroundColor: colorScheme.primaryContainer,
                    ),
                    radius: 150,
                  ),
                );
              },
            ),
          ),
        ),

        // Right panel - Options for selected section
        Container(
          width: 300,
          color: colorScheme.surfaceContainerLow,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Text(
                  _formatSectionName(_selectedSection),
                  style: Theme.of(
                    context,
                  ).textTheme.headlineSmall?.copyWith(color: colorScheme.onSurface, fontWeight: FontWeight.bold),
                ),
              ),
              const Divider(height: 1),
              Expanded(child: _buildOptionsList()),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildOptionsList() {
    return ListenableBuilder(
      listenable: widget.avatarProvider,
      builder: (context, _) {
        switch (_selectedSection) {
          case 'hair':
            return _buildTopOptionsWithColor();
          case 'headwear':
            return _buildHeadwearOptionsWithColor();
          case 'eyebrows':
            return _buildEyebrowsOptions();
          case 'eyes':
            return _buildEyesOptions();
          case 'accessories':
            return _buildAccessoriesOptionsWithColor();
          case 'mouth':
            return _buildMouthOptions();
          case 'facialHair':
            return _buildFacialHairOptionsWithColor();
          case 'clothing':
            return _buildClothingOptionsWithColor();
          case 'skinColor':
            return _buildColorPicker(
              widget.avatarProvider.skinColor ?? const Color(0xFFFFDBB5),
              (color) => widget.avatarProvider.setSkinColor(color),
            );
          default:
            return const Center(child: Text('Select a section'));
        }
      },
    );
  }

  // Top (Hair) with color
  Widget _buildTopOptionsWithColor() {
    // Filter out headwear items
    final headwearItems = [
      AvataaarsTop.hat,
      AvataaarsTop.hijab,
      AvataaarsTop.turban,
      AvataaarsTop.winterHat1,
      AvataaarsTop.winterHat02,
      AvataaarsTop.winterHat03,
      AvataaarsTop.winterHat04,
    ];
    final hairOptions = AvataaarsTop.values.where((option) => !headwearItems.contains(option)).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: ListView.builder(
            itemCount: hairOptions.length,
            itemBuilder: (context, index) {
              final option = hairOptions[index];
              final isSelected = widget.avatarProvider.top == option;
              return ListTile(
                leading: Icon(
                  Icons.check,
                  color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent,
                ),
                title: Text(_formatSectionName(option.value)),
                selected: isSelected,
                onTap: () => widget.avatarProvider.setTop(option),
              );
            },
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(16.0),
          child: Text(
            'Hair Color',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
          ),
        ),
        Expanded(
          child: SizedBox(
            height: 200,
            child: _buildColorPickerGrid(
              widget.avatarProvider.hairColor ?? const Color(0xFF4A312C),
              (color) => widget.avatarProvider.setHairColor(color),
            ),
          ),
        ),
      ],
    );
  }

  // Headwear (Hat, Hijab, Turban, Winter Hats) with color
  Widget _buildHeadwearOptionsWithColor() {
    // Only show headwear items
    final headwearItems = [
      AvataaarsTop.hat,
      AvataaarsTop.hijab,
      AvataaarsTop.turban,
      AvataaarsTop.winterHat1,
      AvataaarsTop.winterHat02,
      AvataaarsTop.winterHat03,
      AvataaarsTop.winterHat04,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: ListView.builder(
            itemCount: headwearItems.length,
            itemBuilder: (context, index) {
              final option = headwearItems[index];
              final isSelected = widget.avatarProvider.top == option;
              return ListTile(
                leading: Icon(
                  Icons.check,
                  color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent,
                ),
                title: Text(_formatSectionName(option.value)),
                selected: isSelected,
                onTap: () => widget.avatarProvider.setTop(option),
              );
            },
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(16.0),
          child: Text(
            'Hat Color',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
          ),
        ),
        Expanded(
          child: SizedBox(
            height: 200,
            child: _buildColorPickerGrid(
              widget.avatarProvider.hatColor ?? const Color(0xFF3C4F5C),
              (color) => widget.avatarProvider.setHatColor(color),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEyebrowsOptions() {
    return ListView.builder(
      itemCount: AvataaarsEyebrows.values.length,
      itemBuilder: (context, index) {
        final option = AvataaarsEyebrows.values[index];
        final isSelected = widget.avatarProvider.eyebrows == option;
        return ListTile(
          leading: Icon(Icons.check, color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent),
          title: Text(_formatSectionName(option.value)),
          selected: isSelected,
          onTap: () => widget.avatarProvider.setEyebrows(option),
        );
      },
    );
  }

  Widget _buildEyesOptions() {
    return ListView.builder(
      itemCount: AvataaarsEyes.values.length,
      itemBuilder: (context, index) {
        final option = AvataaarsEyes.values[index];
        final isSelected = widget.avatarProvider.eyes == option;
        return ListTile(
          leading: Icon(Icons.check, color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent),
          title: Text(_formatSectionName(option.value)),
          selected: isSelected,
          onTap: () => widget.avatarProvider.setEyes(option),
        );
      },
    );
  }

  // Accessories with color
  Widget _buildAccessoriesOptionsWithColor() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: ListView.builder(
            itemCount: AvataaarsAccessories.values.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                final isSelected = widget.avatarProvider.accessories == null;
                return ListTile(
                  leading: Icon(
                    Icons.check,
                    color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent,
                  ),
                  title: const Text('None'),
                  selected: isSelected,
                  onTap: () => widget.avatarProvider.setAccessories(null),
                );
              }
              final option = AvataaarsAccessories.values[index - 1];
              final isSelected = widget.avatarProvider.accessories == option;
              return ListTile(
                leading: Icon(
                  Icons.check,
                  color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent,
                ),
                title: Text(_formatSectionName(option.value)),
                selected: isSelected,
                onTap: () => widget.avatarProvider.setAccessories(option),
              );
            },
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(16.0),
          child: Text('Color', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
        ),
        Expanded(
          child: SizedBox(
            height: 200,
            child: _buildColorPickerGrid(
              widget.avatarProvider.accessoriesColor ?? const Color(0xFF4A312C),
              (color) => widget.avatarProvider.setAccessoriesColor(color),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMouthOptions() {
    return ListView.builder(
      itemCount: AvataaarsMouth.values.length,
      itemBuilder: (context, index) {
        final option = AvataaarsMouth.values[index];
        final isSelected = widget.avatarProvider.mouth == option;
        return ListTile(
          leading: Icon(Icons.check, color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent),
          title: Text(_formatSectionName(option.value)),
          selected: isSelected,
          onTap: () => widget.avatarProvider.setMouth(option),
        );
      },
    );
  }

  // Facial Hair with color
  Widget _buildFacialHairOptionsWithColor() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: ListView.builder(
            itemCount: AvataarasFacialHair.values.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                final isSelected = widget.avatarProvider.facialHair == null;
                return ListTile(
                  leading: Icon(
                    Icons.check,
                    color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent,
                  ),
                  title: const Text('None'),
                  selected: isSelected,
                  onTap: () => widget.avatarProvider.setFacialHair(null),
                );
              }
              final option = AvataarasFacialHair.values[index - 1];
              final isSelected = widget.avatarProvider.facialHair == option;
              return ListTile(
                leading: Icon(
                  Icons.check,
                  color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent,
                ),
                title: Text(_formatSectionName(option.value)),
                selected: isSelected,
                onTap: () => widget.avatarProvider.setFacialHair(option),
              );
            },
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(16.0),
          child: Text(
            'Facial Hair Color',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
          ),
        ),
        Expanded(
          child: SizedBox(
            height: 200,
            child: _buildColorPickerGrid(
              widget.avatarProvider.facialHairColor ?? const Color(0xFF4A312C),
              (color) => widget.avatarProvider.setFacialHairColor(color),
            ),
          ),
        ),
      ],
    );
  }

  // Clothing with color
  Widget _buildClothingOptionsWithColor() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: ListView.builder(
            itemCount: AvataaarsClothing.values.length,
            itemBuilder: (context, index) {
              final option = AvataaarsClothing.values[index];
              final isSelected = widget.avatarProvider.clothing == option;
              return ListTile(
                leading: Icon(
                  Icons.check,
                  color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent,
                ),
                title: Text(_formatSectionName(option.value)),
                selected: isSelected,
                onTap: () => widget.avatarProvider.setClothing(option),
              );
            },
          ),
        ),
        if (widget.avatarProvider.clothing == AvataaarsClothing.graphicShirt) ...[
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Text(
              'Clothing Graphic',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            ),
          ),
          Expanded(
            child: Builder(
              builder: (context) {
                const lanNexusAllowedUsers = {'TerryTel', 'SamDems'};
                final effectiveUsername = widget.seed ?? widget.avatarProvider.prefs?.getString('user_name') ?? '';
                final availableGraphics = AvataaarsClothingGraphic.values
                    .where(
                      (g) =>
                          g != AvataaarsClothingGraphic.lanNexus || lanNexusAllowedUsers.contains(effectiveUsername),
                    )
                    .toList();
                return ListView.builder(
                  itemCount: availableGraphics.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      final isSelected = widget.avatarProvider.clothingGraphic == null;
                      return ListTile(
                        leading: Icon(
                          Icons.check,
                          color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent,
                        ),
                        title: const Text('Generated'),
                        selected: isSelected,
                        onTap: () => widget.avatarProvider.setClothingGraphic(null),
                      );
                    }
                    final option = availableGraphics[index - 1];
                    final isSelected = widget.avatarProvider.clothingGraphic == option;
                    return ListTile(
                      leading: Icon(
                        Icons.check,
                        color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent,
                      ),
                      title: Text(_formatSectionName(option.value)),
                      selected: isSelected,
                      onTap: () => widget.avatarProvider.setClothingGraphic(option),
                    );
                  },
                );
              },
            ),
          ),
        ],
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(16.0),
          child: Text(
            'Clothes Color',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
          ),
        ),
        Expanded(
          child: _buildColorPickerGrid(
            widget.avatarProvider.clothesColor ?? const Color(0xFF3C4F5C),
            (color) => widget.avatarProvider.setClothesColor(color),
          ),
        ),
      ],
    );
  }

  Widget _buildColorPickerGrid(Color currentColor, Function(Color) onColorChanged) {
    // Predefined color palette
    final colors = [
      const Color(0xFFFFDBB5), // Light skin
      const Color(0xFFD08B5B), // Medium skin
      const Color(0xFF8D5524), // Dark skin
      const Color(0xFF4A312C), // Dark brown
      const Color(0xFF724133), // Brown
      const Color(0xFFE8E1E1), // Light grey
      const Color(0xFF3C4F5C), // Dark blue-grey
      const Color(0xFF5199E4), // Blue
      const Color(0xFFFF5C5C), // Red
      const Color(0xFFFF6900), // Orange
      const Color(0xFFFFC700), // Yellow
      const Color(0xFF00B8A9), // Teal
      const Color(0xFF4CAF50), // Green
      const Color(0xFF9C27B0), // Purple
      const Color(0xFFE91E63), // Pink
      Colors.black,
      Colors.white,
    ];

    // Check if current color is in predefined palette
    final isCustomColor = !colors.any((color) => color.toARGB32() == currentColor.toARGB32());

    return GridView.builder(
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: colors.length + 1, // +1 for custom color picker
      itemBuilder: (context, index) {
        // Custom color picker button
        if (index == colors.length) {
          return GestureDetector(
            onTap: () => _showCustomColorPicker(context, currentColor, onColorChanged),
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Theme.of(context).colorScheme.primary, width: isCustomColor ? 4 : 2),
                gradient: const LinearGradient(
                  colors: [Colors.red, Colors.yellow, Colors.green, Colors.cyan, Colors.blue, Colors.purple],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: Icon(isCustomColor ? Icons.check : Icons.colorize, color: Colors.white, size: 32),
            ),
          );
        }

        final color = colors[index];
        final isSelected = currentColor.toARGB32() == color.toARGB32();
        return GestureDetector(
          onTap: () => onColorChanged(color),
          child: Container(
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(
                color: isSelected ? Theme.of(context).colorScheme.primary : Colors.grey.withValues(alpha: 0.3),
                width: isSelected ? 4 : 2,
              ),
            ),
            child: isSelected
                ? Icon(Icons.check, color: color.computeLuminance() > 0.5 ? Colors.black : Colors.white, size: 32)
                : null,
          ),
        );
      },
    );
  }

  Widget _buildColorPicker(Color currentColor, Function(Color) onColorChanged) {
    return _buildColorPickerGrid(currentColor, onColorChanged);
  }

  void _showCustomColorPicker(BuildContext context, Color currentColor, Function(Color) onColorChanged) {
    Color selectedColor = currentColor;

    showDialog(
      context: context,
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Custom Color'),
              content: SizedBox(
                width: 300,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Color preview
                    Container(
                      width: double.infinity,
                      height: 80,
                      decoration: BoxDecoration(
                        color: selectedColor,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.grey.withValues(alpha: 0.3), width: 2),
                      ),
                    ),
                    const SizedBox(height: 24),
                    // Red slider
                    _buildColorSlider('Red', selectedColor.red.toDouble(), Colors.red, (value) {
                      setDialogState(() {
                        selectedColor = Color.fromARGB(255, value.round(), selectedColor.green, selectedColor.blue);
                      });
                    }),
                    const SizedBox(height: 16),
                    // Green slider
                    _buildColorSlider('Green', selectedColor.green.toDouble(), Colors.green, (value) {
                      setDialogState(() {
                        selectedColor = Color.fromARGB(255, selectedColor.red, value.round(), selectedColor.blue);
                      });
                    }),
                    const SizedBox(height: 16),
                    // Blue slider
                    _buildColorSlider('Blue', selectedColor.blue.toDouble(), Colors.blue, (value) {
                      setDialogState(() {
                        selectedColor = Color.fromARGB(255, selectedColor.red, selectedColor.green, value.round());
                      });
                    }),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Cancel')),
                FilledButton(
                  onPressed: () {
                    onColorChanged(selectedColor);
                    Navigator.of(dialogContext).pop();
                  },
                  child: const Text('Apply'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildColorSlider(String label, double value, Color color, Function(double) onChanged) {
    return Row(
      children: [
        SizedBox(
          width: 50,
          child: Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
        ),
        Expanded(
          child: Slider(value: value, min: 0, max: 255, divisions: 255, activeColor: color, onChanged: onChanged),
        ),
        SizedBox(
          width: 40,
          child: Text(value.round().toString(), style: const TextStyle(fontSize: 14), textAlign: TextAlign.right),
        ),
      ],
    );
  }
}
