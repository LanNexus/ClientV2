import 'package:flutter/material.dart';
import '../../data/services/dicebear_avatar_service.dart';
import '../providers/avatar_config_provider.dart';

class AvatarEditorPage extends StatefulWidget {
  const AvatarEditorPage({super.key});

  @override
  State<AvatarEditorPage> createState() => _AvatarEditorPageState();
}

class _AvatarEditorPageState extends State<AvatarEditorPage> {
  final AvatarConfigProvider _avatarProvider = AvatarConfigProvider();
  String _selectedSection = 'top';

  // Section names (excluding background as per requirement)
  final List<String> _sections = [
    'top',
    'eyebrows',
    'eyes',
    'accessories',
    'mouth',
    'facialHair',
    'clothing',
    'skinColor',
    'hairColor',
    'clothesColor',
    'accessoriesColor',
  ];

  String _formatSectionName(String section) {
    // Convert camelCase to Title Case
    final result = section.replaceAllMapped(RegExp(r'([A-Z])'), (match) => ' ${match.group(0)}');
    return result[0].toUpperCase() + result.substring(1);
  }

  Widget _buildOptionsList() {
    switch (_selectedSection) {
      case 'top':
        return _buildTopOptions();
      case 'eyebrows':
        return _buildEyebrowsOptions();
      case 'eyes':
        return _buildEyesOptions();
      case 'accessories':
        return _buildAccessoriesOptions();
      case 'mouth':
        return _buildMouthOptions();
      case 'facialHair':
        return _buildFacialHairOptions();
      case 'clothing':
        return _buildClothingOptions();
      case 'skinColor':
        return _buildColorPicker(_avatarProvider.skinColor, (color) => _avatarProvider.setSkinColor(color));
      case 'hairColor':
        return _buildColorPicker(_avatarProvider.hairColor, (color) => _avatarProvider.setHairColor(color));
      case 'clothesColor':
        return _buildColorPicker(_avatarProvider.clothesColor, (color) => _avatarProvider.setClothesColor(color));
      case 'accessoriesColor':
        return _buildColorPicker(
          _avatarProvider.accessoriesColor,
          (color) => _avatarProvider.setAccessoriesColor(color),
        );
      default:
        return const Center(child: Text('Select a section'));
    }
  }

  Widget _buildTopOptions() {
    return ListView.builder(
      itemCount: AvataaarsTop.values.length,
      itemBuilder: (context, index) {
        final option = AvataaarsTop.values[index];
        final isSelected = _avatarProvider.top == option;
        return ListTile(
          leading: Icon(Icons.check, color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent),
          title: Text(_formatSectionName(option.value)),
          selected: isSelected,
          onTap: () {
            setState(() {
              _avatarProvider.setTop(option);
            });
          },
        );
      },
    );
  }

  Widget _buildEyebrowsOptions() {
    return ListView.builder(
      itemCount: AvataaarsEyebrows.values.length,
      itemBuilder: (context, index) {
        final option = AvataaarsEyebrows.values[index];
        final isSelected = _avatarProvider.eyebrows == option;
        return ListTile(
          leading: Icon(Icons.check, color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent),
          title: Text(_formatSectionName(option.value)),
          selected: isSelected,
          onTap: () {
            setState(() {
              _avatarProvider.setEyebrows(option);
            });
          },
        );
      },
    );
  }

  Widget _buildEyesOptions() {
    return ListView.builder(
      itemCount: AvataaarsEyes.values.length,
      itemBuilder: (context, index) {
        final option = AvataaarsEyes.values[index];
        final isSelected = _avatarProvider.eyes == option;
        return ListTile(
          leading: Icon(Icons.check, color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent),
          title: Text(_formatSectionName(option.value)),
          selected: isSelected,
          onTap: () {
            setState(() {
              _avatarProvider.setEyes(option);
            });
          },
        );
      },
    );
  }

  Widget _buildAccessoriesOptions() {
    return ListView.builder(
      itemCount: AvataaarsAccessories.values.length + 1, // +1 for None option
      itemBuilder: (context, index) {
        if (index == 0) {
          // None option
          final isSelected = _avatarProvider.accessories == null;
          return ListTile(
            leading: Icon(Icons.check, color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent),
            title: const Text('None'),
            selected: isSelected,
            onTap: () {
              setState(() {
                _avatarProvider.setAccessories(null);
              });
            },
          );
        }
        final option = AvataaarsAccessories.values[index - 1];
        final isSelected = _avatarProvider.accessories == option;
        return ListTile(
          leading: Icon(Icons.check, color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent),
          title: Text(_formatSectionName(option.value)),
          selected: isSelected,
          onTap: () {
            setState(() {
              _avatarProvider.setAccessories(option);
            });
          },
        );
      },
    );
  }

  Widget _buildMouthOptions() {
    return ListView.builder(
      itemCount: AvataaarsMouth.values.length,
      itemBuilder: (context, index) {
        final option = AvataaarsMouth.values[index];
        final isSelected = _avatarProvider.mouth == option;
        return ListTile(
          leading: Icon(Icons.check, color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent),
          title: Text(_formatSectionName(option.value)),
          selected: isSelected,
          onTap: () {
            setState(() {
              _avatarProvider.setMouth(option);
            });
          },
        );
      },
    );
  }

  Widget _buildFacialHairOptions() {
    return ListView.builder(
      itemCount: AvataarasFacialHair.values.length + 1, // +1 for None option
      itemBuilder: (context, index) {
        if (index == 0) {
          // None option
          final isSelected = _avatarProvider.facialHair == null;
          return ListTile(
            leading: Icon(Icons.check, color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent),
            title: const Text('None'),
            selected: isSelected,
            onTap: () {
              setState(() {
                _avatarProvider.setFacialHair(null);
              });
            },
          );
        }
        final option = AvataarasFacialHair.values[index - 1];
        final isSelected = _avatarProvider.facialHair == option;
        return ListTile(
          leading: Icon(Icons.check, color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent),
          title: Text(_formatSectionName(option.value)),
          selected: isSelected,
          onTap: () {
            setState(() {
              _avatarProvider.setFacialHair(option);
            });
          },
        );
      },
    );
  }

  Widget _buildClothingOptions() {
    return ListView.builder(
      itemCount: AvataaarsClothing.values.length,
      itemBuilder: (context, index) {
        final option = AvataaarsClothing.values[index];
        final isSelected = _avatarProvider.clothing == option;
        return ListTile(
          leading: Icon(Icons.check, color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent),
          title: Text(_formatSectionName(option.value)),
          selected: isSelected,
          onTap: () {
            setState(() {
              _avatarProvider.setClothing(option);
            });
          },
        );
      },
    );
  }

  Widget _buildColorPicker(Color currentColor, Function(Color) onColorChanged) {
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

    return GridView.builder(
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: colors.length,
      itemBuilder: (context, index) {
        final color = colors[index];
        final isSelected = currentColor.value == color.value;
        return GestureDetector(
          onTap: () {
            setState(() {
              onColorChanged(color);
            });
          },
          child: Container(
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(
                color: isSelected ? Theme.of(context).colorScheme.primary : Colors.grey.withOpacity(0.3),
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

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      body: Row(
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
              child: Hero(
                tag: 'avatar-hero',
                child: AnimatedBuilder(
                  animation: _avatarProvider,
                  builder: (context, child) {
                    return DiceBearAvatarService.toCircularAvatar(
                      _avatarProvider.generateAvatarWithFeatures(
                        size: 300,
                        backgroundColor: colorScheme.surfaceContainerHighest,
                      ),
                      radius: 150,
                    );
                  },
                ),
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
      ),
    );
  }
}
