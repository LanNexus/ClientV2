import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import '../providers/install_directories_provider.dart';

/// Dialog to select or add an install location for a game
class InstallLocationPickerDialog extends StatefulWidget {
  final InstallDirectoriesProvider provider;
  final String gameName;

  const InstallLocationPickerDialog({super.key, required this.provider, required this.gameName});

  @override
  State<InstallLocationPickerDialog> createState() => _InstallLocationPickerDialogState();

  /// Shows the install location picker dialog
  static Future<String?> show(BuildContext context, InstallDirectoriesProvider provider, String gameName) {
    return showDialog<String>(
      context: context,
      useRootNavigator: false,
      builder: (context) => InstallLocationPickerDialog(provider: provider, gameName: gameName),
    );
  }
}

class _InstallLocationPickerDialogState extends State<InstallLocationPickerDialog> {
  String? _selectedPath;
  List<InstallDirectory> _directories = [];

  @override
  void initState() {
    super.initState();
    _directories = widget.provider.currentDirectories;
    // Pre-select the default directory
    final defaultDir = _directories.where((dir) => dir.isDefault).firstOrNull;
    _selectedPath = defaultDir?.path;
  }

  Future<void> _addNewLocation() async {
    String? selectedDirectory = await FilePicker.platform.getDirectoryPath(dialogTitle: 'Select Install Location');

    if (selectedDirectory != null && mounted) {
      widget.provider.addDirectory(selectedDirectory);
      setState(() {
        _directories = widget.provider.currentDirectories;
        _selectedPath = selectedDirectory;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      title: Text('Select Install Location', style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
      content: SizedBox(
        width: 500,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Choose where to install ${widget.gameName}',
              style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
            if (_directories.isEmpty)
              Center(
                child: Column(
                  children: [
                    Icon(Icons.folder_off_outlined, size: 48, color: colorScheme.onSurfaceVariant),
                    const SizedBox(height: 16),
                    Text(
                      'No install locations configured',
                      style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 300),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _directories.length,
                  itemBuilder: (context, index) {
                    final directory = _directories[index];
                    final isSelected = _selectedPath == directory.path;

                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      color: isSelected ? colorScheme.primaryContainer : colorScheme.surfaceContainerLow,
                      elevation: isSelected ? 2 : 0,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          setState(() {
                            _selectedPath = directory.path;
                          });
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            children: [
                              Radio<String>(
                                activeColor: colorScheme.onPrimaryContainer,
                                value: directory.path,
                                groupValue: _selectedPath,
                                onChanged: (value) {
                                  setState(() {
                                    _selectedPath = value;
                                  });
                                },
                              ),
                              const SizedBox(width: 12),
                              Icon(
                                Icons.folder,
                                color: isSelected ? colorScheme.onPrimaryContainer : colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      directory.path,
                                      style: textTheme.bodyMedium?.copyWith(
                                        fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                                        color: isSelected ? colorScheme.onPrimaryContainer : colorScheme.onSurface,
                                      ),
                                    ),
                                    if (directory.isDefault) ...[
                                      const SizedBox(height: 4),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: colorScheme.secondaryContainer,
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          'Default',
                                          style: textTheme.labelSmall?.copyWith(
                                            color: colorScheme.onSecondaryContainer,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _addNewLocation,
              icon: const Icon(Icons.add),
              label: const Text('Add New Location'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(double.infinity, 48)),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(null), child: const Text('Cancel')),
        FilledButton(
          onPressed: _selectedPath != null ? () => Navigator.of(context).pop(_selectedPath) : null,
          child: const Text('Install Here'),
        ),
      ],
    );
  }
}
