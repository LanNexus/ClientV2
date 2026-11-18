import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/install_directories_provider.dart';
import '../providers/server_provider.dart';
import '../../data/services/app_settings_service.dart';
import '../../data/services/user_sync_service.dart';
import '../../data/services/auth_service.dart';
import '../../core/utils/app_restart.dart';
import '../bloc/game/game_bloc.dart';
import '../bloc/game/game_event.dart';
import '../../core/utils/developer_tools_state.dart';
import '../../core/utils/app_notification_service.dart';
import '../widgets/update_checker_widget.dart';
import 'settings_audio_section.dart';
import '../../data/repositories/game_repository_impl.dart';
import '../../data/services/game_websocket_service.dart';
import '../../data/services/umu_launcher_service.dart';

enum SettingsSection {
  directories,
  general,
  appearance,
  audio,
  about,
  developer,
}

class SettingsPage extends StatefulWidget {
  final String section;

  const SettingsPage({super.key, this.section = 'general'});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  static const int _developerToolsUnlockTapCount = 7;
  late InstallDirectoriesProvider _provider;
  final AppSettingsService _settingsService = AppSettingsService();
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _umuPathController = TextEditingController();
  final UmuLauncherService _umuLauncherService = UmuLauncherService();
  String _umuMode = 'automatic';
  UmuLauncherResolution? _umuResolution;
  bool _isRefreshingUmu = false;
  bool _closeToTray = true;
  bool _statsTracking = true;
  bool _showInstalledOnly = false;
  bool _sentryErrorReporting = true;
  bool _isLoadingSettings = true;
  int _aboutVersionTapCount = 0;
  late final DeveloperToolsState _devToolsState;
  String _appVersion = '';
  String _buildNumber = '';

  @override
  void initState() {
    super.initState();
    _provider = InstallDirectoriesProvider();
    _provider.initialize();
    _devToolsState = DeveloperToolsState();
    _devToolsState.addListener(_onDevToolsStateChanged);
    _loadSettings();
    PackageInfo.fromPlatform().then((info) {
      if (mounted) {
        setState(() {
          _appVersion = info.version;
          _buildNumber = info.buildNumber;
        });
      }
    });
  }

  void _onDevToolsStateChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _loadSettings() async {
    final closeToTray = await _settingsService.getCloseToTray();
    final statsTracking = await _settingsService.getStatsTracking();
    final showInstalledOnly = await _settingsService.getShowInstalledOnly();
    final sentryErrorReporting = await _settingsService
        .getSentryErrorReporting();
    final umuMode = Platform.isLinux
        ? await _settingsService.getUmuLauncherMode()
        : 'automatic';
    final umuPath = Platform.isLinux
        ? await _settingsService.getUmuLauncherPath()
        : null;
    final umuResolution = Platform.isLinux
        ? await _umuLauncherService.resolve(downloadIfMissing: false)
        : null;

    // Load username
    final prefs = await SharedPreferences.getInstance();
    final username = prefs.getString('user_name') ?? '';

    setState(() {
      _closeToTray = closeToTray;
      _statsTracking = statsTracking;
      _showInstalledOnly = showInstalledOnly;
      _sentryErrorReporting = sentryErrorReporting;
      _usernameController.text = username;
      _umuMode = umuMode;
      _umuPathController.text = umuPath ?? '';
      _umuResolution = umuResolution;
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
        context.showBanner('Username cannot be empty');
      }
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('user_name', trimmedValue);

    // Sync username to server if connected
    final userSyncService = UserSyncService();
    final synced = await userSyncService.pushUsernameToServer();

    if (mounted) {
      final message = synced
          ? 'Username updated and synced to server'
          : 'Username updated locally';
      context.showBanner(message, autoDismiss: const Duration(seconds: 2));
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
      context.showBanner(
        value ? 'Showing installed games only' : 'Showing all games',
        autoDismiss: const Duration(seconds: 2),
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
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Later'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Restart Now'),
            ),
          ],
        ),
      );

      if (shouldRestart == true) {
        // Restart the app
        restartApp();
      }
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _umuPathController.dispose();
    _provider.dispose();
    _devToolsState.removeListener(_onDevToolsStateChanged);
    super.dispose();
  }

  Future<void> _addDirectory() async {
    String? selectedDirectory = await FilePicker.getDirectoryPath();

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
        content: Text(
          'Are you sure you want to remove this directory?\n\n$directory',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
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
    if (_devToolsState.isUnlocked) {
      return;
    }

    final nextTapCount = _aboutVersionTapCount + 1;
    final tapsRemaining = _developerToolsUnlockTapCount - nextTapCount;

    if (tapsRemaining <= 0 || kDebugMode) {
      setState(() {
        _aboutVersionTapCount = 0;
      });
      _devToolsState.unlock();
      context.showBanner('Developer tools unlocked');
      return;
    }

    setState(() {
      _aboutVersionTapCount = nextTapCount;
    });

    if (tapsRemaining <= 3) {
      final tapLabel = tapsRemaining == 1 ? 'tap' : 'taps';
      context.showBanner(
        '$tapsRemaining more $tapLabel to unlock developer tools',
        autoDismiss: const Duration(milliseconds: 1200),
      );
    }
  }

  void _lockDeveloperTools() {
    setState(() {
      _aboutVersionTapCount = 0;
    });
    _devToolsState.lock();
    context.showBanner('Developer tools locked');
  }

  Future<void> _refreshUmuResolution({bool downloadIfMissing = false}) async {
    if (_isRefreshingUmu || !mounted) return;
    setState(() => _isRefreshingUmu = true);
    try {
      final resolution = await _umuLauncherService.resolve(
        downloadIfMissing: downloadIfMissing,
      );
      if (mounted) setState(() => _umuResolution = resolution);
    } finally {
      if (mounted) setState(() => _isRefreshingUmu = false);
    }
  }

  Future<void> _setUmuMode(String mode) async {
    await _settingsService.setUmuLauncherMode(mode);
    if (!mounted) return;
    setState(() => _umuMode = mode);
    await _refreshUmuResolution();
  }

  Future<void> _saveCustomUmuPath(String path) async {
    final normalized = path.trim();
    if (normalized.isEmpty) return;
    await _settingsService.setUmuLauncherPath(normalized);
    if (!mounted) return;
    _umuPathController.text = normalized;
    await _setUmuMode('custom');
  }

  Future<void> _pickCustomUmuPath() async {
    final result = await FilePicker.pickFiles(
      dialogTitle: 'Select umu-run executable',
      type: FileType.any,
    );
    final path = result.singleOrNull?.path;
    if (path != null) await _saveCustomUmuPath(path);
  }

  Widget _buildUmuLauncherSection(
    ColorScheme colorScheme,
    TextTheme textTheme,
  ) {
    final resolution = _umuResolution;
    final activePath = resolution?.path;
    final statusColor = resolution?.isAvailable == true
        ? colorScheme.primary
        : colorScheme.error;

    return Container(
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
              Icon(Icons.rocket_launch_outlined, color: colorScheme.primary),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  'Windows Game Launcher (umu)',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Refresh launcher location',
                onPressed: _isRefreshingUmu
                    ? null
                    : () => _refreshUmuResolution(),
                icon: _isRefreshingUmu
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh),
              ),
            ],
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _umuMode,
            decoration: const InputDecoration(
              labelText: 'Launcher source',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(
                value: 'automatic',
                child: Text('Automatic (bundled, local, or system)'),
              ),
              DropdownMenuItem(
                value: 'local',
                child: Text('Managed local download'),
              ),
              DropdownMenuItem(value: 'system', child: Text('System / PATH')),
              DropdownMenuItem(
                value: 'custom',
                child: Text('Custom executable path'),
              ),
            ],
            onChanged: (value) {
              if (value != null) _setUmuMode(value);
            },
          ),
          const SizedBox(height: 16),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              resolution?.isAvailable == true
                  ? Icons.check_circle
                  : Icons.error_outline,
              color: statusColor,
            ),
            title: Text(
              resolution?.isAvailable == true
                  ? 'Active launcher'
                  : 'Launcher unavailable',
            ),
            subtitle: SelectableText(
              activePath != null
                  ? '${resolution?.source ?? 'Selected source'}\n$activePath'
                  : resolution?.error ?? 'No launcher has been resolved.',
            ),
          ),
          if (_umuMode == 'custom') ...[
            TextField(
              controller: _umuPathController,
              decoration: const InputDecoration(
                labelText: 'umu-run executable path',
                border: OutlineInputBorder(),
              ),
              onSubmitted: _saveCustomUmuPath,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _pickCustomUmuPath,
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Browse'),
                ),
                FilledButton.icon(
                  onPressed: () => _saveCustomUmuPath(_umuPathController.text),
                  icon: const Icon(Icons.save),
                  label: const Text('Use Path'),
                ),
              ],
            ),
          ],
          if (_umuMode == 'local' || _umuMode == 'automatic') ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _isRefreshingUmu
                  ? null
                  : () => _refreshUmuResolution(downloadIfMissing: true),
              icon: const Icon(Icons.download),
              label: Text(
                activePath == null ? 'Download umu launcher' : 'Check launcher',
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'Changing this affects Windows .exe games on Linux. The selected executable runs with your user permissions.',
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Theme.of(context).colorScheme.surface,
      child: _buildContent(),
    );
  }

  Widget _buildContent() {
    final section = switch (widget.section) {
      'directories' => SettingsSection.directories,
      'appearance' => SettingsSection.appearance,
      'audio' => SettingsSection.audio,
      'about' => SettingsSection.about,
      'developer' => SettingsSection.developer,
      _ => SettingsSection.general,
    };

    return switch (section) {
      SettingsSection.directories => _buildDirectoriesSection(),
      SettingsSection.general => _buildGeneralSection(),
      SettingsSection.appearance => _buildAppearanceSection(),
      SettingsSection.audio => const SettingsAudioSection(),
      SettingsSection.about => _buildAboutSection(),
      SettingsSection.developer => _buildDeveloperSection(),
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
                Icon(
                  Icons.folder_rounded,
                  size: 32,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 16),
                Text(
                  'Install Directories',
                  style: textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Manage where games are installed. The default directory will be used for new game installations.',
              style: textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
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
                    border: Border.all(
                      color: dir.isDefault
                          ? colorScheme.primary
                          : Colors.transparent,
                      width: 2,
                    ),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    leading: Icon(
                      Icons.folder_rounded,
                      color: dir.isDefault
                          ? colorScheme.primary
                          : colorScheme.onSurfaceVariant,
                    ),
                    title: Text(dir.path, style: textTheme.bodyLarge),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        children: [
                          Icon(
                            Icons.check_circle,
                            size: 16,
                            color: dir.isDefault
                                ? colorScheme.primary
                                : Colors.transparent,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            dir.isDefault ? 'Default' : '',
                            style: textTheme.labelSmall?.copyWith(
                              color: colorScheme.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: Icon(
                            dir.isDefault
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            color: dir.isDefault ? colorScheme.primary : null,
                          ),
                          tooltip: dir.isDefault
                              ? 'Default directory'
                              : 'Set as default',
                          onPressed: dir.isDefault
                              ? null
                              : () => _provider.setDefaultDirectory(dir.path),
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
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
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
            Text(
              'General',
              style: textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        const SizedBox(height: 32),
        if (Platform.isLinux) ...[
          _buildUmuLauncherSection(colorScheme, textTheme),
          const SizedBox(height: 16),
        ],
        // Username Setting
        if (AuthService().isDesktopSession)
          Card(
            child: ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Forget server sign-in'),
              subtitle: const Text(
                'Revoke this session and saved reconnect credential. Disconnect alone keeps them.',
              ),
              onTap: () async {
                final accepted = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Forget server sign-in?'),
                    content: const Text(
                      'This removes saved credentials from your operating system keychain. Your local name and avatar are kept.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Forget'),
                      ),
                    ],
                  ),
                );
                if (accepted != true) return;
                String? failure;
                try {
                  await AuthService().forget();
                } catch (error) {
                  failure = error.toString();
                }
                SelectedServer.server = null;
                if (!mounted) return;
                if (failure != null) {
                  await showDialog<void>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('Server revocation not confirmed'),
                      content: Text(failure!),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Close'),
                        ),
                      ],
                    ),
                  );
                }
                if (mounted) context.go('/');
              },
            ),
          ),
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
                  Icon(Icons.person, color: colorScheme.primary),
                  const SizedBox(width: 16),
                  Text(
                    'Username',
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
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
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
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
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        // Close to Tray Setting
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
          ),
          child: _isLoadingSettings
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(8.0),
                    child: CircularProgressIndicator(),
                  ),
                )
              : SwitchListTile(
                  value: _closeToTray,
                  onChanged: _updateCloseToTray,
                  title: const Text('Close to System Tray'),
                  subtitle: Text(
                    'When enabled, closing the window will minimize to the system tray instead of exiting the application. Right-click the tray icon to access the menu.',
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  secondary: Icon(
                    Icons.minimize_rounded,
                    color: colorScheme.primary,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                ),
        ),
        const SizedBox(height: 16),

        // Stats Tracking Setting
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
          ),
          child: _isLoadingSettings
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(8.0),
                    child: CircularProgressIndicator(),
                  ),
                )
              : SwitchListTile(
                  value: _statsTracking,
                  onChanged: _updateStatsTracking,
                  title: const Text('Game Session Tracking'),
                  subtitle: Text(
                    'Automatically track when games are running and send playtime statistics to the connected server (local LAN or cloud).',
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  secondary: Icon(
                    Icons.analytics_outlined,
                    color: colorScheme.primary,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                ),
        ),
        const SizedBox(height: 16),

        // Show Installed Only Setting
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
          ),
          child: _isLoadingSettings
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(8.0),
                    child: CircularProgressIndicator(),
                  ),
                )
              : SwitchListTile(
                  value: _showInstalledOnly,
                  onChanged: _updateShowInstalledOnly,
                  title: const Text('Show Installed Games Only'),
                  subtitle: Text(
                    'Filter the game library to show only games you have installed.',
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  secondary: Icon(
                    Icons.filter_alt_rounded,
                    color: colorScheme.primary,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                ),
        ),
        const SizedBox(height: 16),

        // Sentry Error Reporting Setting
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
          ),
          child: _isLoadingSettings
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(8.0),
                    child: CircularProgressIndicator(),
                  ),
                )
              : SwitchListTile(
                  value: _sentryErrorReporting,
                  onChanged: _updateSentryErrorReporting,
                  title: const Text('Error Reporting'),
                  subtitle: Text(
                    'Send error reports and crash data to help improve the app. Requires app restart to take effect.',
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  secondary: Icon(
                    Icons.bug_report_outlined,
                    color: colorScheme.primary,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _buildDeveloperSection() {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final server = SelectedServer.server;
    final user = AuthService().currentUser;

    final gameBloc = context.read<GameBloc>();
    GameWebSocketService? gameSocketService;
    if (gameBloc.repository is GameRepositoryImpl) {
      gameSocketService = (gameBloc.repository as GameRepositoryImpl)
          .apiDataSource
          ?.webSocketService;
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.developer_board, size: 32, color: colorScheme.primary),
              const SizedBox(width: 16),
              Text(
                'Developer Tools',
                style: textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              IconButton.filledTonal(
                icon: const Icon(Icons.lock_outline),
                tooltip: 'Lock developer tools',
                onPressed: _lockDeveloperTools,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Advanced tools for developers and debugging.',
            style: textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 32),

          // ── Server Details ────────────────────────────────────────────────
          _debugCard(
            colorScheme: colorScheme,
            textTheme: textTheme,
            icon: Icons.dns_rounded,
            title: 'Server',
            children: server == null
                ? [
                    _debugRow(
                      'Status',
                      'No server selected',
                      colorScheme,
                      textTheme,
                    ),
                  ]
                : [
                    _debugRow(
                      'Name',
                      server.serverName,
                      colorScheme,
                      textTheme,
                    ),
                    _debugRow(
                      'IP Address',
                      server.ipAddress,
                      colorScheme,
                      textTheme,
                    ),
                    _debugRow(
                      'Resolved IP',
                      server.resolvedIp ?? '—',
                      colorScheme,
                      textTheme,
                    ),
                    _debugRow(
                      'Protocol',
                      server.protocol,
                      colorScheme,
                      textTheme,
                    ),
                    _debugRow(
                      'Port',
                      server.port.toString(),
                      colorScheme,
                      textTheme,
                    ),
                    _debugRow(
                      'Server Version',
                      server.version,
                      colorScheme,
                      textTheme,
                    ),
                    _debugRow(
                      'Type',
                      server.isLan ? 'LAN' : 'Cloud',
                      colorScheme,
                      textTheme,
                    ),
                    _debugRow(
                      'Maintenance',
                      server.maintenance ? 'Yes' : 'No',
                      colorScheme,
                      textTheme,
                    ),
                    _debugRow(
                      'Last Seen',
                      server.lastSeen
                          .toLocal()
                          .toIso8601String()
                          .replaceFirst('T', ' ')
                          .substring(0, 19),
                      colorScheme,
                      textTheme,
                    ),
                  ],
          ),
          const SizedBox(height: 16),

          _GameSocketStatusCard(
            service: gameSocketService,
            colorScheme: colorScheme,
            textTheme: textTheme,
          ),
          const SizedBox(height: 16),

          // ── OS & Build ───────────────────────────────────────────────────
          _debugCard(
            colorScheme: colorScheme,
            textTheme: textTheme,
            icon: Icons.computer_rounded,
            title: 'OS & Build',
            children: [
              _debugRow('OS', Platform.operatingSystem, colorScheme, textTheme),
              _debugRow(
                'OS Version',
                Platform.operatingSystemVersion,
                colorScheme,
                textTheme,
              ),
              _debugRow(
                'Hostname',
                Platform.localHostname,
                colorScheme,
                textTheme,
              ),
              _debugRow(
                'App Version',
                _appVersion.isNotEmpty ? _appVersion : '—',
                colorScheme,
                textTheme,
              ),
              _debugRow(
                'Build Number',
                _buildNumber.isNotEmpty ? _buildNumber : '—',
                colorScheme,
                textTheme,
              ),
            ],
          ),
          const SizedBox(height: 16),

          // ── User Details ─────────────────────────────────────────────────
          _debugCard(
            colorScheme: colorScheme,
            textTheme: textTheme,
            icon: Icons.person_rounded,
            title: 'User',
            children: user == null
                ? [
                    _debugRow(
                      'Status',
                      'Not authenticated',
                      colorScheme,
                      textTheme,
                    ),
                  ]
                : [
                    _debugRow('ID', user.id.toString(), colorScheme, textTheme),
                    _debugRow('Username', user.name, colorScheme, textTheme),
                    _debugRow(
                      'Email',
                      user.email.isNotEmpty ? user.email : '—',
                      colorScheme,
                      textTheme,
                    ),
                    _debugRow(
                      'Admin',
                      user.isAdmin ? 'Yes' : 'No',
                      colorScheme,
                      textTheme,
                    ),
                    _debugRow(
                      'Machine ID',
                      user.machineId,
                      colorScheme,
                      textTheme,
                    ),
                  ],
          ),
          const SizedBox(height: 16),

          // ── SharedPreferences ────────────────────────────────────────────
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
            ),
            child: ListTile(
              leading: Icon(Icons.storage_rounded, color: colorScheme.primary),
              title: const Text('SharedPreferences'),
              subtitle: Text(
                'Inspect stored key-value pairs and file location',
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              trailing: FilledButton.icon(
                onPressed: () => context.push('/debug-shared-prefs'),
                icon: const Icon(Icons.arrow_forward),
                label: const Text('Open'),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 8,
              ),
            ),
          ),
          const SizedBox(height: 12),

          // ── Avatar Config ────────────────────────────────────────────────
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
            ),
            child: ListTile(
              leading: Icon(Icons.face_rounded, color: colorScheme.primary),
              title: const Text('Avatar Config'),
              subtitle: Text(
                'View the decoded avatar configuration from the local URL',
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              trailing: FilledButton.icon(
                onPressed: () => context.push('/debug-avatar-config'),
                icon: const Icon(Icons.arrow_forward),
                label: const Text('Open'),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 8,
              ),
            ),
          ),
          const SizedBox(height: 12),

          // ── Memory Leaks ─────────────────────────────────────────────────
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
            ),
            child: ListTile(
              leading: Icon(Icons.memory_rounded, color: colorScheme.primary),
              title: const Text('Memory Leaks'),
              subtitle: Text(
                'Collect and inspect live leak tracking data',
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              trailing: FilledButton.icon(
                onPressed: () => context.push('/debug-leak-tracker'),
                icon: const Icon(Icons.arrow_forward),
                label: const Text('Open'),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 8,
              ),
            ),
          ),
          const SizedBox(height: 32),

          // ── SIP UA Test ──────────────────────────────────────────────────
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
            ),
            child: ListTile(
              leading: Icon(Icons.phone_in_talk, color: colorScheme.primary),
              title: const Text('SIP UA Test'),
              subtitle: Text(
                'Test SIP (Session Initiation Protocol) User Agent functionality',
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              trailing: FilledButton.icon(
                onPressed: () {
                  context.push('/sip-test');
                },
                icon: const Icon(Icons.arrow_forward),
                label: const Text('Open'),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 8,
              ),
            ),
          ),
          const SizedBox(height: 12),

          // ── UI Kit ───────────────────────────────────────────────────────
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
            ),
            child: ListTile(
              leading: Icon(Icons.palette_outlined, color: colorScheme.primary),
              title: const Text('UI Kit'),
              subtitle: Text(
                'Browse example cards, containers, colours, typography and controls',
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              trailing: FilledButton.icon(
                onPressed: () => context.push('/debug-ui-kit'),
                icon: const Icon(Icons.arrow_forward),
                label: const Text('Open'),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 8,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _debugCard({
    required ColorScheme colorScheme,
    required TextTheme textTheme,
    required IconData icon,
    required String title,
    required List<Widget> children,
  }) {
    return Container(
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
              Icon(icon, size: 18, color: colorScheme.primary),
              const SizedBox(width: 8),
              Text(
                title,
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  Widget _debugRow(
    String label,
    String value,
    ColorScheme colorScheme,
    TextTheme textTheme,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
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
            Text(
              'Appearance',
              style: textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Customize the look and feel of the application.',
          style: textTheme.bodyMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 32),
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Center(
            child: Column(
              children: [
                Icon(
                  Icons.palette_outlined,
                  size: 48,
                  color: colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 16),
                Text(
                  'Theme Settings',
                  style: textTheme.titleMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Theme customization options coming soon',
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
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
            Text(
              'About',
              style: textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        const SizedBox(height: 32),
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Image.asset('assets/logo.png', width: 200, height: 100),
              ),
              Center(
                child: GestureDetector(
                  onTap: _handleAboutVersionTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Text(
                      _appVersion.isNotEmpty ? 'Version $_appVersion' : '',
                      style: textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              const Divider(),
              const SizedBox(height: 24),
              Text(
                'About LAN Nexus',
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'The ultimate launcher for LAN parties and retro multiplayer gaming. Automatically discovers game servers on your network and lets you join multiplayer games instantly - perfect for playing classic titles with friends locally.',
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 24),
              Center(
                child: FilledButton.tonal(
                  onPressed: () {
                    context.push('/licenses');
                  },
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.description_outlined, size: 18),
                      SizedBox(width: 8),
                      Text('View Licenses'),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        // Update Checker Widget
        const UpdateCheckerWidget(
          cloudManifestUrl: 'https://deploy.lannexus.cloud/app-archive.json',
        ),
      ],
    );
  }
}

class _GameSocketStatusCard extends StatefulWidget {
  final GameWebSocketService? service;
  final ColorScheme colorScheme;
  final TextTheme textTheme;

  const _GameSocketStatusCard({
    required this.service,
    required this.colorScheme,
    required this.textTheme,
  });

  @override
  State<_GameSocketStatusCard> createState() => _GameSocketStatusCardState();
}

class _GameSocketStatusCardState extends State<_GameSocketStatusCard> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    if (h > 0) return '${h}h ${m}m ${s}s';
    if (m > 0) return '${m}m ${s}s';
    return '${s}s';
  }

  @override
  Widget build(BuildContext context) {
    final cs = widget.colorScheme;
    final tt = widget.textTheme;
    final svc = widget.service;

    final isConnected = svc?.isConnected ?? false;
    final isConnecting = svc?.isConnecting ?? false;
    final connectedAt = svc?.connectedAt;
    final lastDisconnectedAt = svc?.lastDisconnectedAt;

    final Color dotColor;
    final String statusLabel;
    if (isConnected) {
      dotColor = Colors.green;
      statusLabel = 'Connected';
    } else if (isConnecting) {
      dotColor = cs.primary;
      statusLabel = 'Connecting…';
    } else {
      dotColor = cs.error;
      statusLabel = 'Disconnected';
    }

    String? timingLine;
    final lastDisconnectReason = svc?.lastDisconnectReason;

    if (isConnected && connectedAt != null) {
      timingLine =
          'Connected for ${_formatDuration(DateTime.now().difference(connectedAt))}';
    } else if (!isConnected && lastDisconnectedAt != null) {
      timingLine =
          'Last connected ${_formatDuration(DateTime.now().difference(lastDisconnectedAt))} ago';
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.swap_horiz_rounded, size: 18, color: cs.primary),
              const SizedBox(width: 8),
              Text(
                'Game updates WebSocket',
                style: tt.titleSmall?.copyWith(fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  statusLabel,
                  style: tt.bodySmall?.copyWith(
                    color: dotColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (svc != null)
                isConnected
                    ? OutlinedButton.icon(
                        onPressed: () async {
                          await svc.disconnect();
                          if (mounted) setState(() {});
                        },
                        icon: const Icon(Icons.link_off, size: 16),
                        label: const Text('Disconnect'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: cs.error,
                          side: BorderSide(color: cs.error),
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                        ),
                      )
                    : FilledButton.tonalIcon(
                        onPressed: isConnecting
                            ? null
                            : () async {
                                await svc.connect();
                                if (mounted) setState(() {});
                              },
                        icon: const Icon(Icons.link, size: 16),
                        label: Text(isConnecting ? 'Connecting…' : 'Connect'),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                        ),
                      ),
            ],
          ),
          if (svc != null) ...[
            const SizedBox(height: 4),
            Text(
              svc.baseUrl,
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
          ],
          if (timingLine != null) ...[
            const SizedBox(height: 4),
            Text(
              timingLine,
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
          if (!isConnected && lastDisconnectReason != null) ...[
            const SizedBox(height: 4),
            Text(
              lastDisconnectReason,
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
          ],
          if (svc == null) ...[
            const SizedBox(height: 4),
            Text(
              'No server selected',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}
