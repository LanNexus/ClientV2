import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../data/services/app_settings_service.dart';
import '../providers/avatar_config_provider.dart';
import '../widgets/custom_title_bar.dart';
import '../widgets/network_background.dart';
import '../widgets/avatar_editor_widget.dart';
import '../../core/utils/app_notification_service.dart';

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
  final String _selectedSection = 'top';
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
      context.showBanner('Please enter a username', type: AppNotificationType.warning);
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
        context.go('/?transition=slow');
      }
    } catch (e) {
      if (mounted) {
        context.showBanner('Error completing setup: $e', type: AppNotificationType.error);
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
                  BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 8, offset: const Offset(0, -2)),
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
            color: colorScheme.primary.withValues(alpha: 0.1),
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
                  textAlign: TextAlign.left,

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
    return AvatarEditorWidget(
      avatarProvider: _avatarProvider,
      seed: _usernameController.text.trim().isEmpty ? 'default-avatar' : _usernameController.text.trim(),
    );
  }
}
