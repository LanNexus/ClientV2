import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../data/services/dicebear_avatar_service.dart';
import '../../data/services/app_settings_service.dart';
import '../providers/avatar_config_provider.dart';
import '../widgets/custom_title_bar.dart';
import '../widgets/network_background.dart';

class WelcomeSetupPage extends StatefulWidget {
  const WelcomeSetupPage({super.key});

  @override
  State<WelcomeSetupPage> createState() => _WelcomeSetupPageState();
}

class _WelcomeSetupPageState extends State<WelcomeSetupPage> with SingleTickerProviderStateMixin {
  final PageController _pageController = PageController();
  final TextEditingController _usernameController = TextEditingController();
  final AvatarConfigProvider _avatarProvider = AvatarConfigProvider();
  final AppSettingsService _settingsService = AppSettingsService();

  int _currentPage = 0;
  String _selectedSection = 'top';
  bool _isLoading = false;
  bool _showBootScreen = true;
  late AnimationController _fadeController;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();

    // Initialize fade animation controller
    _fadeController = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));

    _fadeAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _fadeController, curve: Curves.easeInOut));

    // Start the boot sequence
    _startBootSequence();
  }

  void _startBootSequence() async {
    // Fade in
    await _fadeController.forward();

    // Hold for a moment
    await Future.delayed(const Duration(milliseconds: 800));

    // Fade out
    await _fadeController.reverse();

    // Hide boot screen and show setup pages
    await Future.delayed(const Duration(milliseconds: 200));
    if (mounted) {
      setState(() {
        _showBootScreen = false;
      });

      // Fade in the username page
      await Future.delayed(const Duration(milliseconds: 100));
      if (mounted) {
        await _fadeController.forward();
      }
    }
  }

  @override
  void dispose() {
    _fadeController.dispose();
    _pageController.dispose();
    _usernameController.dispose();
    super.dispose();
  }

  void _nextPage() {
    if (_currentPage < 1) {
      _pageController.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
    }
  }

  void _previousPage() {
    if (_currentPage > 0) {
      _pageController.previousPage(duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
    }
  }

  Future<void> _completeSetup() async {
    if (_usernameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please enter a username')));
      return;
    }

    setState(() => _isLoading = true);

    try {
      // Save username to shared preferences
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('user_name', _usernameController.text.trim());

      // Mark setup as completed
      await _settingsService.setSetupCompleted(true);

      // Avatar is already saved through the provider

      if (mounted) {
        // Navigate to the home page
        context.go('/');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error completing setup: $e')));
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    // Show boot screen during initial animation
    if (_showBootScreen) {
      return Scaffold(
        body: NetworkBackground(
          child: Column(
            children: [
              const CustomTitleBar(title: 'Welcome Setup'),
              Expanded(child: _buildWelcomePage()),
            ],
          ),
        ),
      );
    }

    // Show actual setup pages after boot screen
    return Scaffold(
      body: NetworkBackground(
        child: Column(
          children: [
            const CustomTitleBar(title: 'Welcome Setup'),
            // Progress indicator
            LinearProgressIndicator(
              value: (_currentPage + 1) / 2, // Pages 1 and 2 out of 2
              backgroundColor: colorScheme.surfaceContainerHighest,
              valueColor: AlwaysStoppedAnimation<Color>(colorScheme.primary),
            ),

            Expanded(
              child: PageView(
                controller: _pageController,
                physics: const NeverScrollableScrollPhysics(),
                onPageChanged: (index) {
                  setState(() {
                    _currentPage = index;
                  });
                },
                children: [_buildUsernamePage(), _buildAvatarPage()],
              ),
            ),

            // Navigation buttons
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLow,
                boxShadow: [
                  BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 8, offset: const Offset(0, -2)),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (_currentPage > 0)
                    TextButton.icon(
                      onPressed: _previousPage,
                      icon: const Icon(Icons.arrow_back),
                      label: const Text('Back'),
                    )
                  else
                    const SizedBox.shrink(),

                  if (_currentPage < 1)
                    FilledButton.icon(
                      onPressed: _nextPage,
                      icon: const Icon(Icons.arrow_forward),
                      label: const Text('Next'),
                    )
                  else
                    FilledButton.icon(
                      onPressed: _isLoading ? null : _completeSetup,
                      icon: _isLoading
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.check),
                      label: Text(_isLoading ? 'Saving...' : 'Get Started'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWelcomePage() {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(48),
        child: FadeTransition(
          opacity: _fadeAnimation,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Image.asset('assets/icons/icon.png', width: 150, fit: BoxFit.contain),
              const SizedBox(height: 32),
              Text(
                'Welcome to LAN Nexus',
                style: textTheme.headlineLarge?.copyWith(color: colorScheme.onSurface, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFeatureItem(IconData icon, String title, String description) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: colorScheme.primary.withOpacity(0.1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 24, color: colorScheme.primary),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(description, style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildUsernamePage() {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return FadeTransition(
      opacity: _fadeAnimation,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(48),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.account_circle, size: 80, color: colorScheme.primary),
                const SizedBox(height: 32),
                Text(
                  'What should we call you?',
                  style: textTheme.headlineMedium?.copyWith(color: colorScheme.onSurface, fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Text(
                  'Choose a username that will be displayed to other players on your network',
                  style: textTheme.bodyLarge?.copyWith(color: colorScheme.onSurfaceVariant),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 48),
                TextField(
                  controller: _usernameController,
                  decoration: InputDecoration(
                    labelText: 'Username',
                    hintText: 'Enter your username',
                    prefixIcon: const Icon(Icons.person),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    filled: true,
                    fillColor: colorScheme.surfaceContainerHighest,
                  ),
                  textAlign: TextAlign.center,
                  style: textTheme.headlineSmall,
                  autofocus: true,
                  textInputAction: TextInputAction.next,
                  onSubmitted: (_) => _nextPage(),
                ),
                const SizedBox(height: 16),
                Text(
                  'You can change this later in Settings',
                  style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAvatarPage() {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Text(
                'Customize Your Avatar',
                style: textTheme.headlineMedium?.copyWith(color: colorScheme.onSurface, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'Make your profile unique with a personalized avatar',
                style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),

              // Avatar preview
              SizedBox(
                width: 200,
                height: 200,

                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: ListenableBuilder(
                    listenable: _avatarProvider,
                    builder: (context, _) {
                      final avatar = _avatarProvider.generateAvatarWithFeatures(
                        size: 200,
                        radius: 0,
                        backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
                      );
                      return Hero(tag: 'avatar-hero', child: DiceBearAvatarService.toImage(avatar));
                    },
                  ),
                ),
              ),
            ],
          ),
        ),

        // Section selector
        SizedBox(
          height: 60,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: _getSections().map((section) {
              final isSelected = _selectedSection == section['key'];
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(section['label']!),
                  selected: isSelected,
                  onSelected: (selected) {
                    setState(() {
                      _selectedSection = section['key']!;
                    });
                  },
                  avatar: Icon(
                    section['icon'] as IconData,
                    size: 18,
                    color: isSelected ? colorScheme.onSecondaryContainer : colorScheme.onSurfaceVariant,
                  ),
                ),
              );
            }).toList(),
          ),
        ),

        const Divider(height: 1),

        // Options list
        Expanded(child: _buildAvatarOptionsList()),
      ],
    );
  }

  List<Map<String, dynamic>> _getSections() {
    return [
      {'key': 'top', 'label': 'Hair', 'icon': Icons.cut},
      {'key': 'eyes', 'label': 'Eyes', 'icon': Icons.visibility},
      {'key': 'eyebrows', 'label': 'Eyebrows', 'icon': Icons.horizontal_rule},
      {'key': 'mouth', 'label': 'Mouth', 'icon': Icons.sentiment_satisfied},
      {'key': 'facialHair', 'label': 'Facial Hair', 'icon': Icons.face},
      {'key': 'accessories', 'label': 'Accessories', 'icon': Icons.remove_red_eye},
      {'key': 'clothing', 'label': 'Clothing', 'icon': Icons.checkroom},
      {'key': 'skinColor', 'label': 'Skin', 'icon': Icons.palette},
      {'key': 'hairColor', 'label': 'Hair Color', 'icon': Icons.palette},
      {'key': 'clothesColor', 'label': 'Clothes Color', 'icon': Icons.palette},
    ];
  }

  Widget _buildAvatarOptionsList() {
    return ListenableBuilder(
      listenable: _avatarProvider,
      builder: (context, _) {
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
          default:
            return const Center(child: Text('Select a section'));
        }
      },
    );
  }

  String _formatOptionName(String name) {
    final result = name.replaceAllMapped(RegExp(r'([A-Z])'), (match) => ' ${match.group(0)}');
    return result[0].toUpperCase() + result.substring(1);
  }

  Widget _buildTopOptions() {
    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: AvataaarsTop.values.length,
      itemBuilder: (context, index) {
        final option = AvataaarsTop.values[index];
        final isSelected = _avatarProvider.top == option;
        return ListTile(
          leading: Icon(Icons.check, color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent),
          title: Text(_formatOptionName(option.value)),
          selected: isSelected,
          onTap: () {
            _avatarProvider.setTop(option);
          },
        );
      },
    );
  }

  Widget _buildEyebrowsOptions() {
    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: AvataaarsEyebrows.values.length,
      itemBuilder: (context, index) {
        final option = AvataaarsEyebrows.values[index];
        final isSelected = _avatarProvider.eyebrows == option;
        return ListTile(
          leading: Icon(Icons.check, color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent),
          title: Text(_formatOptionName(option.value)),
          selected: isSelected,
          onTap: () {
            _avatarProvider.setEyebrows(option);
          },
        );
      },
    );
  }

  Widget _buildEyesOptions() {
    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: AvataaarsEyes.values.length,
      itemBuilder: (context, index) {
        final option = AvataaarsEyes.values[index];
        final isSelected = _avatarProvider.eyes == option;
        return ListTile(
          leading: Icon(Icons.check, color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent),
          title: Text(_formatOptionName(option.value)),
          selected: isSelected,
          onTap: () {
            _avatarProvider.setEyes(option);
          },
        );
      },
    );
  }

  Widget _buildAccessoriesOptions() {
    final options = [null, ...AvataaarsAccessories.values];
    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: options.length,
      itemBuilder: (context, index) {
        final option = options[index];
        final isSelected = _avatarProvider.accessories == option;
        return ListTile(
          leading: Icon(Icons.check, color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent),
          title: Text(option == null ? 'None' : _formatOptionName(option.value)),
          selected: isSelected,
          onTap: () {
            _avatarProvider.setAccessories(option);
          },
        );
      },
    );
  }

  Widget _buildMouthOptions() {
    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: AvataaarsMouth.values.length,
      itemBuilder: (context, index) {
        final option = AvataaarsMouth.values[index];
        final isSelected = _avatarProvider.mouth == option;
        return ListTile(
          leading: Icon(Icons.check, color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent),
          title: Text(_formatOptionName(option.value)),
          selected: isSelected,
          onTap: () {
            _avatarProvider.setMouth(option);
          },
        );
      },
    );
  }

  Widget _buildFacialHairOptions() {
    final options = [null, ...AvataarasFacialHair.values];
    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: options.length,
      itemBuilder: (context, index) {
        final option = options[index];
        final isSelected = _avatarProvider.facialHair == option;
        return ListTile(
          leading: Icon(Icons.check, color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent),
          title: Text(option == null ? 'None' : _formatOptionName(option.value)),
          selected: isSelected,
          onTap: () {
            _avatarProvider.setFacialHair(option);
          },
        );
      },
    );
  }

  Widget _buildClothingOptions() {
    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: AvataaarsClothing.values.length,
      itemBuilder: (context, index) {
        final option = AvataaarsClothing.values[index];
        final isSelected = _avatarProvider.clothing == option;
        return ListTile(
          leading: Icon(Icons.check, color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent),
          title: Text(_formatOptionName(option.value)),
          selected: isSelected,
          onTap: () {
            _avatarProvider.setClothing(option);
          },
        );
      },
    );
  }

  Widget _buildColorPicker(Color currentColor, Function(Color) onColorChanged) {
    final predefinedColors = [
      const Color(0xFFFFDBB5), // Light skin
      const Color(0xFFF3D2C1), // Fair skin
      const Color(0xFFE8BEAC), // Medium skin
      const Color(0xFFD08B5B), // Tan skin
      const Color(0xFF8D5524), // Brown skin
      const Color(0xFF4A312C), // Dark brown/hair
      const Color(0xFF2C1B18), // Black/hair
      const Color(0xFFB58143), // Auburn/hair
      const Color(0xFFD6B370), // Blonde/hair
      const Color(0xFFC93305), // Red/hair
      const Color(0xFF65C9FF), // Light blue
      const Color(0xFF3C4F5C), // Dark blue
      const Color(0xFF6BD9E9), // Cyan
      const Color(0xFFFC909F), // Pink
      const Color(0xFFFF488E), // Hot pink
      const Color(0xFFE6E6E6), // Light gray
      const Color(0xFF929598), // Gray
      const Color(0xFF262E33), // Dark gray
      const Color(0xFFA7FFC4), // Light green
      const Color(0xFF77311D), // Brown
    ];

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: GridView.builder(
          padding: const EdgeInsets.all(24),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 8,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
          ),
          itemCount: predefinedColors.length + 1, // +1 for custom color picker
          itemBuilder: (context, index) {
            // Custom color picker tile
            if (index == predefinedColors.length) {
              return InkWell(
                onTap: () => _showCustomColorPicker(context, currentColor, onColorChanged),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Theme.of(context).colorScheme.primary, width: 2),
                    gradient: const LinearGradient(
                      colors: [Colors.red, Colors.yellow, Colors.green, Colors.cyan, Colors.blue, Colors.purple],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Icon(Icons.add, color: Colors.white, size: 20),
                ),
              );
            }

            final color = predefinedColors[index];
            final isSelected = currentColor.value == color.value;

            return InkWell(
              onTap: () => onColorChanged(color),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isSelected ? Theme.of(context).colorScheme.primary : Colors.grey.withOpacity(0.3),
                    width: isSelected ? 2 : 1,
                  ),
                ),
                child: isSelected
                    ? Icon(Icons.check, size: 20, color: color.computeLuminance() > 0.5 ? Colors.black : Colors.white)
                    : null,
              ),
            );
          },
        ),
      ),
    );
  }

  void _showCustomColorPicker(BuildContext context, Color currentColor, Function(Color) onColorChanged) {
    Color selectedColor = currentColor;

    showDialog(
      context: context,
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (context, setState) {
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
                      height: 60,
                      decoration: BoxDecoration(
                        color: selectedColor,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.grey.withOpacity(0.3)),
                      ),
                    ),
                    const SizedBox(height: 24),
                    // Red slider
                    _buildColorSlider('Red', selectedColor.red.toDouble(), Colors.red, (value) {
                      setState(() {
                        selectedColor = Color.fromARGB(255, value.round(), selectedColor.green, selectedColor.blue);
                      });
                    }),
                    const SizedBox(height: 12),
                    // Green slider
                    _buildColorSlider('Green', selectedColor.green.toDouble(), Colors.green, (value) {
                      setState(() {
                        selectedColor = Color.fromARGB(255, selectedColor.red, value.round(), selectedColor.blue);
                      });
                    }),
                    const SizedBox(height: 12),
                    // Blue slider
                    _buildColorSlider('Blue', selectedColor.blue.toDouble(), Colors.blue, (value) {
                      setState(() {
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
        SizedBox(width: 50, child: Text(label, style: const TextStyle(fontSize: 12))),
        Expanded(
          child: Slider(value: value, min: 0, max: 255, divisions: 255, activeColor: color, onChanged: onChanged),
        ),
        SizedBox(width: 35, child: Text(value.round().toString(), style: const TextStyle(fontSize: 12))),
      ],
    );
  }
}
