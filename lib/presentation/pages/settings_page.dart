import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../providers/install_directories_provider.dart';
import '../../data/services/app_settings_service.dart';
import '../../data/services/user_sync_service.dart';
import '../../core/utils/app_restart.dart';
import '../bloc/game/game_bloc.dart';
import '../bloc/game/game_event.dart';
import 'licenses_page.dart';
import '../widgets/update_checker_widget.dart';

enum SettingsSection { directories, general, appearance, about }

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  static const int _developerToolsUnlockTapCount = 7;
  late InstallDirectoriesProvider _provider;
  final AppSettingsService _settingsService = AppSettingsService();
  final TextEditingController _usernameController = TextEditingController();
  bool _closeToTray = true;
  bool _statsTracking = true;
  bool _showInstalledOnly = false;
  bool _sentryErrorReporting = true;
  bool _isLoadingSettings = true;
  int _aboutVersionTapCount = 0;
  bool _developerToolsUnlocked = false;
  SettingsSection _selectedSection = SettingsSection.general;

  @override
  void initState() {
    super.initState();
    _provider = InstallDirectoriesProvider();
    _provider.initialize();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final closeToTray = await _settingsService.getCloseToTray();
    final statsTracking = await _settingsService.getStatsTracking();
    final showInstalledOnly = await _settingsService.getShowInstalledOnly();
    final sentryErrorReporting = await _settingsService.getSentryErrorReporting();

    // Load username
    final prefs = await SharedPreferences.getInstance();
    final username = prefs.getString('user_name') ?? '';

    setState(() {
      _closeToTray = closeToTray;
      _statsTracking = statsTracking;
      _showInstalledOnly = showInstalledOnly;
      _sentryErrorReporting = sentryErrorReporting;
      _usernameController.text = username;
      _isLoadingSettings = false;
    });
  }

  Future<void> _updateCloseToTray(bool value) async {
    await _settingsService.setCloseToTray(value);
    setState(() {
      _closeToTray = value;
    });
  }

  Future<void> _updateStatsTracking(bool value) async {
    await _settingsService.setStatsTracking(value);
    setState(() {
      _statsTracking = value;
    });
  }

  Future<void> _updateUsername(String value) async {
    final trimmedValue = value.trim();
    if (trimmedValue.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Username cannot be empty')));
      }
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('user_name', trimmedValue);

    // Sync username to server if connected
    final userSyncService = UserSyncService();
    final synced = await userSyncService.pushUsernameToServer();

    if (mounted) {
      final message = synced ? 'Username updated and synced to server' : 'Username updated locally';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 2)));
    }
  }

  Future<void> _updateShowInstalledOnly(bool value) async {
    await _settingsService.setShowInstalledOnly(value);
    setState(() {
      _showInstalledOnly = value;
    });
    // Reload games with new filter
    if (mounted) {
      context.read<GameBloc>().add(const LoadGames());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(value ? 'Showing installed games only' : 'Showing all games'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _updateSentryErrorReporting(bool value) async {
    await _settingsService.setSentryErrorReporting(value);
    setState(() {
      _sentryErrorReporting = value;
    });
    if (mounted) {
      // Show restart dialog
      final shouldRestart = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (context) => AlertDialog(
          title: const Text('Restart Required'),
          content: Text(
            value
                ? 'Error reporting has been enabled. The app needs to restart for this change to take effect.\n\nRestart now?'
                : 'Error reporting has been disabled. The app needs to restart for this change to take effect.\n\nRestart now?',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Later')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Restart Now')),
          ],
        ),
      );

      if (shouldRestart == true) {
        // Restart the app
        await restartApp();
      }
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _provider.dispose();
    super.dispose();
  }

  Future<void> _addDirectory() async {
    String? selectedDirectory = await FilePicker.platform.getDirectoryPath();

    if (selectedDirectory != null) {
      _provider.addDirectory(selectedDirectory);
    }
  }

  void _removeDirectory(String directory) {
    showDialog(
      context: context,
      useRootNavigator: false,
      builder: (context) => AlertDialog(
        title: const Text('Remove Directory'),
        content: Text('Are you sure you want to remove this directory?\n\n$directory'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              _provider.removeDirectory(directory);
              Navigator.pop(context);
            },
            child: const Text('Remove'),
          ),
        ],
      ),
    );
  }

  void _handleAboutVersionTap() {
    if (_developerToolsUnlocked) {
      return;
    }

    final messenger = ScaffoldMessenger.of(context);

    final nextTapCount = _aboutVersionTapCount + 1;
    final tapsRemaining = _developerToolsUnlockTapCount - nextTapCount;

    if (tapsRemaining <= 0 || kDebugMode) {
      setState(() {
        _developerToolsUnlocked = true;
        _aboutVersionTapCount = 0;
      });

      messenger
        ..removeCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Developer tools unlocked')));
      return;
    }

    setState(() {
      _aboutVersionTapCount = nextTapCount;
    });

    if (tapsRemaining <= 3) {
      final tapLabel = tapsRemaining == 1 ? 'tap' : 'taps';
      messenger
        ..removeCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('$tapsRemaining more $tapLabel to unlock developer tools'),
            duration: const Duration(milliseconds: 1200),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Row(
      children: [
        // Sidebar
        Container(
          width: 240,
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            border: Border(right: BorderSide(color: colorScheme.outlineVariant)),
          ),
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 16),
            children: [
              _buildSidebarItem(icon: Icons.tune_rounded, label: 'General', section: SettingsSection.general),
              _buildSidebarItem(
                icon: Icons.folder_rounded,
                label: 'Install Directories',
                section: SettingsSection.directories,
              ),

              // _buildSidebarItem(
              //   icon: Icons.palette_rounded,
              //   label: 'Appearance',
              //   section: SettingsSection.appearance,
              // ),
              _buildSidebarItem(icon: Icons.info_rounded, label: 'About', section: SettingsSection.about),
            ],
          ),
        ),

        // Content Area
        Expanded(
          child: Container(color: colorScheme.surface, child: _buildContent()),
        ),
      ],
    );
  }

  Widget _buildSidebarItem({required IconData icon, required String label, required SettingsSection section}) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isSelected = _selectedSection == section;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Material(
        color: isSelected ? colorScheme.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: () => setState(() => _selectedSection = section),
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: isSelected ? colorScheme.onSecondaryContainer : colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 16),
                Text(
                  label,
                  style: textTheme.bodyMedium?.copyWith(
                    color: isSelected ? colorScheme.onSecondaryContainer : colorScheme.onSurface,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildContent() {
    return switch (_selectedSection) {
      SettingsSection.directories => _buildDirectoriesSection(),
      SettingsSection.general => _buildGeneralSection(),
      SettingsSection.appearance => _buildAppearanceSection(),
      SettingsSection.about => _buildAboutSection(),
    };
  }

  Widget _buildDirectoriesSection() {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return StreamBuilder<List<InstallDirectory>>(
      stream: _provider.directories,
      initialData: _provider.currentDirectories,
      builder: (context, snapshot) {
        final directories = snapshot.data ?? [];

        return ListView(
          padding: const EdgeInsets.all(32),
          children: [
            Row(
              children: [
                Icon(Icons.folder_rounded, size: 32, color: colorScheme.primary),
                const SizedBox(width: 16),
                Text('Install Directories', style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Manage where games are installed. The default directory will be used for new game installations.',
              style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 32),

            // Directory List
            ...directories.map(
              (dir) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Container(
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: dir.isDefault ? colorScheme.primary : Colors.transparent, width: 2),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    leading: Icon(
                      Icons.folder_rounded,
                      color: dir.isDefault ? colorScheme.primary : colorScheme.onSurfaceVariant,
                    ),
                    title: Text(dir.path, style: textTheme.bodyLarge),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        children: [
                          Icon(
                            Icons.check_circle,
                            size: 16,
                            color: dir.isDefault ? colorScheme.primary : Colors.transparent,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            dir.isDefault ? 'Default' : '',
                            style: textTheme.labelSmall?.copyWith(color: colorScheme.primary),
                          ),
                        ],
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: Icon(
                            dir.isDefault ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                            color: dir.isDefault ? colorScheme.primary : null,
                          ),
                          tooltip: dir.isDefault ? 'Default directory' : 'Set as default',
                          onPressed: dir.isDefault ? null : () => _provider.setDefaultDirectory(dir.path),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline_rounded),
                          tooltip: 'Remove',
                          onPressed: () => _removeDirectory(dir.path),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Add Directory Button
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _addDirectory,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add Directory'),
              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
            ),
          ],
        );
      },
    );
  }

  Widget _buildGeneralSection() {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return ListView(
      padding: const EdgeInsets.all(32),
      children: [
        Row(
          children: [
            Icon(Icons.tune_rounded, size: 32, color: colorScheme.primary),
            const SizedBox(width: 16),
            Text('General', style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
          ],
        ),
        const SizedBox(height: 32),
        // Username Setting
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.person, color: colorScheme.primary),
                  const SizedBox(width: 16),
                  Text('Username', style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _usernameController,
                      decoration: InputDecoration(
                        hintText: 'Enter your username',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        filled: true,
                        fillColor: colorScheme.surfaceContainerHighest,
                      ),
                      onSubmitted: _updateUsername,
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    icon: const Icon(Icons.save),
                    onPressed: () => _updateUsername(_usernameController.text),
                    tooltip: 'Save username',
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'This name will be displayed to other players on your network',
                style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        // Close to Tray Setting
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
          child: _isLoadingSettings
              ? const Center(
                  child: Padding(padding: EdgeInsets.all(8.0), child: CircularProgressIndicator()),
                )
              : SwitchListTile(
                  value: _closeToTray,
                  onChanged: _updateCloseToTray,
                  title: const Text('Close to System Tray'),
                  subtitle: Text(
                    'When enabled, closing the window will minimize to the system tray instead of exiting the application. Right-click the tray icon to access the menu.',
                    style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                  secondary: Icon(Icons.minimize_rounded, color: colorScheme.primary),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                ),
        ),
        const SizedBox(height: 16),

        // Stats Tracking Setting
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
          child: _isLoadingSettings
              ? const Center(
                  child: Padding(padding: EdgeInsets.all(8.0), child: CircularProgressIndicator()),
                )
              : SwitchListTile(
                  value: _statsTracking,
                  onChanged: _updateStatsTracking,
                  title: const Text('Game Session Tracking'),
                  subtitle: Text(
                    'Automatically track when games are running and send playtime statistics to the connected server (local LAN or cloud).',
                    style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                  secondary: Icon(Icons.analytics_outlined, color: colorScheme.primary),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                ),
        ),
        const SizedBox(height: 16),

        // Show Installed Only Setting
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
          child: _isLoadingSettings
              ? const Center(
                  child: Padding(padding: EdgeInsets.all(8.0), child: CircularProgressIndicator()),
                )
              : SwitchListTile(
                  value: _showInstalledOnly,
                  onChanged: _updateShowInstalledOnly,
                  title: const Text('Show Installed Games Only'),
                  subtitle: Text(
                    'Filter the game library to show only games you have installed.',
                    style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                  secondary: Icon(Icons.filter_alt_rounded, color: colorScheme.primary),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                ),
        ),
        const SizedBox(height: 16),

        // Sentry Error Reporting Setting
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
          child: _isLoadingSettings
              ? const Center(
                  child: Padding(padding: EdgeInsets.all(8.0), child: CircularProgressIndicator()),
                )
              : SwitchListTile(
                  value: _sentryErrorReporting,
                  onChanged: _updateSentryErrorReporting,
                  title: const Text('Error Reporting'),
                  subtitle: Text(
                    'Send error reports and crash data to help improve the app. Requires app restart to take effect.',
                    style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                  secondary: Icon(Icons.bug_report_outlined, color: colorScheme.primary),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                ),
        ),
        if (_developerToolsUnlocked || kDebugMode) ...[
          const SizedBox(height: 32),

          // Developer Tools Section
          Row(
            children: [
              Icon(Icons.developer_mode, size: 28, color: colorScheme.secondary),
              const SizedBox(width: 16),
              Text('Developer Tools', style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
            ],
          ),
          const SizedBox(height: 16),

          // SIP UA Test Page
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
            child: ListTile(
              leading: Icon(Icons.phone_in_talk, color: colorScheme.primary),
              title: const Text('SIP UA Test'),
              subtitle: Text(
                'Test SIP (Session Initiation Protocol) User Agent functionality',
                style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
              trailing: FilledButton.icon(
                onPressed: () {
                  context.go('/sip-test');
                },
                icon: const Icon(Icons.arrow_forward),
                label: const Text('Open'),
              ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildAppearanceSection() {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return ListView(
      padding: const EdgeInsets.all(32),
      children: [
        Row(
          children: [
            Icon(Icons.palette_rounded, size: 32, color: colorScheme.primary),
            const SizedBox(width: 16),
            Text('Appearance', style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Customize the look and feel of the application.',
          style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 32),
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(color: colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
          child: Center(
            child: Column(
              children: [
                Icon(Icons.palette_outlined, size: 48, color: colorScheme.onSurfaceVariant),
                const SizedBox(height: 16),
                Text('Theme Settings', style: textTheme.titleMedium?.copyWith(color: colorScheme.onSurfaceVariant)),
                const SizedBox(height: 8),
                Text(
                  'Theme customization options coming soon',
                  style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAboutSection() {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return ListView(
      padding: const EdgeInsets.all(32),
      children: [
        Row(
          children: [
            Icon(Icons.info_rounded, size: 32, color: colorScheme.primary),
            const SizedBox(width: 16),
            Text('About', style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
          ],
        ),
        const SizedBox(height: 32),
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(color: colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(child: Image.asset('assets/logo.png', width: 200, height: 100)),
              Center(
                child: GestureDetector(
                  onTap: _handleAboutVersionTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Text(
                      'Version 1.0.0',
                      style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              const Divider(),
              const SizedBox(height: 24),
              Text('About LAN Nexus', style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Text(
                'The ultimate launcher for LAN parties and retro multiplayer gaming. Automatically discovers game servers on your network and lets you join multiplayer games instantly - perfect for playing classic titles with friends locally.',
                style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 24),
              Center(
                child: FilledButton.tonal(
                  onPressed: () {
                    Navigator.push(context, MaterialPageRoute(builder: (context) => const LicensesPage()));
                  },
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [Icon(Icons.description_outlined, size: 18), SizedBox(width: 8), Text('View Licenses')],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        // Update Checker Widget
        const UpdateCheckerWidget(),
      ],
    );
  }
}
