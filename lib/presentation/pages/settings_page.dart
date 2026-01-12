import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import '../providers/install_directories_provider.dart';
import '../../data/services/app_settings_service.dart';

enum SettingsSection { directories, general, appearance, about }

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late InstallDirectoriesProvider _provider;
  final AppSettingsService _settingsService = AppSettingsService();
  bool _closeToTray = true;
  bool _isLoadingSettings = true;
  SettingsSection _selectedSection = SettingsSection.directories;

  @override
  void initState() {
    super.initState();
    _provider = InstallDirectoriesProvider();
    _provider.initialize();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final closeToTray = await _settingsService.getCloseToTray();
    setState(() {
      _closeToTray = closeToTray;
      _isLoadingSettings = false;
    });
  }

  Future<void> _updateCloseToTray(bool value) async {
    await _settingsService.setCloseToTray(value);
    setState(() {
      _closeToTray = value;
    });
  }

  @override
  void dispose() {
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

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Row(
        children: [
          // Sidebar
          Container(
            width: 240,
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLow,
              border: Border(
                right: BorderSide(color: colorScheme.outlineVariant),
              ),
            ),
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 16),
              children: [
                _buildSidebarItem(
                  icon: Icons.tune_rounded,
                  label: 'General',
                  section: SettingsSection.general,
                ),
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
                _buildSidebarItem(
                  icon: Icons.info_rounded,
                  label: 'About',
                  section: SettingsSection.about,
                ),
              ],
            ),
          ),

          // Content Area
          Expanded(child: _buildContent()),
        ],
      ),
    );
  }

  Widget _buildSidebarItem({
    required IconData icon,
    required String label,
    required SettingsSection section,
  }) {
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
                  color: isSelected
                      ? colorScheme.onSecondaryContainer
                      : colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 16),
                Text(
                  label,
                  style: textTheme.bodyMedium?.copyWith(
                    color: isSelected
                        ? colorScheme.onSecondaryContainer
                        : colorScheme.onSurface,
                    fontWeight: isSelected
                        ? FontWeight.w600
                        : FontWeight.normal,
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
                    border: dir.isDefault
                        ? Border.all(color: colorScheme.primary, width: 2)
                        : null,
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
                    title: Text(
                      dir.path,
                      style: textTheme.bodyLarge?.copyWith(
                        fontWeight: dir.isDefault
                            ? FontWeight.w600
                            : FontWeight.normal,
                      ),
                    ),
                    subtitle: dir.isDefault
                        ? Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.check_circle,
                                  size: 16,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Default',
                                  style: textTheme.labelSmall?.copyWith(
                                    color: colorScheme.primary,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : null,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!dir.isDefault)
                          IconButton(
                            icon: const Icon(Icons.favorite_border_rounded),
                            tooltip: 'Set as default',
                            onPressed: () =>
                                _provider.setDefaultDirectory(dir.path),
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
                child: Text(
                  'Version 1.0.0',
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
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
                'A Flutter application for discovering and launching games on your local area network. Built with Clean Architecture and Material Design 3.',
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
