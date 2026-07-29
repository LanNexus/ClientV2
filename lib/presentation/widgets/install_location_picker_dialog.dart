import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import '../../data/services/install_requirements_service.dart';
import '../../domain/entities/game.dart';
import '../providers/install_directories_provider.dart';

const Color _storageUsedColor = Color(0xFF7A7A7A);
const Color _storageGameColor = Color(0xFF2EA8FF);
const Color _storageFreeColor = Color(0xFF36C27C);
const Color _storageOverflowColor = Color(0xFFE34B4B);

/// Dialog to select or add an install location for a game
class InstallLocationPickerDialog extends StatefulWidget {
  final InstallDirectoriesProvider provider;
  final String gameName;
  final Game? game;

  const InstallLocationPickerDialog({super.key, required this.provider, required this.gameName, this.game});

  @override
  State<InstallLocationPickerDialog> createState() => _InstallLocationPickerDialogState();

  /// Shows the install location picker dialog
  static Future<String?> show(
    BuildContext context,
    InstallDirectoriesProvider provider,
    String gameName, {
    Game? game,
  }) {
    return showDialog<String>(
      context: context,
      useRootNavigator: false,
      builder: (context) => InstallLocationPickerDialog(provider: provider, gameName: gameName, game: game),
    );
  }
}

class _InstallLocationPickerDialogState extends State<InstallLocationPickerDialog> {
  final InstallRequirementsService _requirementsService = InstallRequirementsService();
  final ScrollController _locationsScrollController = ScrollController();

  String? _selectedPath;
  List<InstallDirectory> _directories = [];
  DownloadEstimate? _downloadEstimate;
  final Map<String, StorageSpaceInfo?> _storageByPath = {};
  bool _isLoadingEstimate = false;
  bool _isLoadingStorage = false;

  StorageSpaceInfo? get _selectedStorage => _selectedPath == null ? null : _storageByPath[_selectedPath!];
  int? get _selectedFreeBytes => _selectedStorage?.freeBytes;

  bool get _isInsufficientStorage {
    final free = _selectedFreeBytes;
    final required = _downloadEstimate?.knownBytes;
    if (free == null || required == null || required <= 0) return false;
    return free < required;
  }

  @override
  void initState() {
    super.initState();
    _directories = widget.provider.currentDirectories;
    // Pre-select the default directory
    final defaultDir = _directories.where((dir) => dir.isDefault).firstOrNull;
    _selectedPath = defaultDir?.path;
    _loadInstallRequirements();
  }

  @override
  void dispose() {
    _locationsScrollController.dispose();
    super.dispose();
  }

  Future<void> _loadInstallRequirements() async {
    setState(() {
      _isLoadingEstimate = true;
      _isLoadingStorage = true;
    });

    try {
      final estimateFuture = widget.game != null
          ? _requirementsService.estimateDownloadBytes(widget.game!)
          : Future<DownloadEstimate?>.value(null);

      final storageFutures = _directories.map((d) async {
        final storage = await _requirementsService.getStorageInfo(d.path);
        return MapEntry(d.path, storage);
      });

      final estimate = await estimateFuture;
      final freeSpaceEntries = await Future.wait(storageFutures);

      if (!mounted) return;

      setState(() {
        _downloadEstimate = estimate;
        for (final entry in freeSpaceEntries) {
          _storageByPath[entry.key] = entry.value;
        }
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingEstimate = false;
          _isLoadingStorage = false;
        });
      }
    }
  }

  Future<void> _addNewLocation() async {
    String? selectedDirectory = await FilePicker.getDirectoryPath(dialogTitle: 'Select Install Location');

    if (selectedDirectory != null && mounted) {
      widget.provider.addDirectory(selectedDirectory);
      final storage = await _requirementsService.getStorageInfo(selectedDirectory);
      if (!mounted) return;
      setState(() {
        _directories = widget.provider.currentDirectories;
        _selectedPath = selectedDirectory;
        _storageByPath[selectedDirectory] = storage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final dialogMaxHeight = MediaQuery.of(context).size.height * 0.72;
    const scrollbarGutter = 20.0;

    return AlertDialog(
      title: Padding(
        padding: const EdgeInsets.only(left: scrollbarGutter),
        child: Text('Select Install Location', style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
      ),
      content: Padding(
        padding: const EdgeInsets.only(left: scrollbarGutter),
        child: SizedBox(
          width: 500 + scrollbarGutter,
          height: dialogMaxHeight,
          child: Column(
            mainAxisSize: MainAxisSize.max,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Choose where to install ${widget.gameName}',
                style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              _buildRequirementsSummary(context),
              const SizedBox(height: 24),
              Expanded(
                child: _directories.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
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
                    : Scrollbar(
                        controller: _locationsScrollController,
                        thumbVisibility: true,
                        child: ListView.builder(
                          controller: _locationsScrollController,
                          padding: const EdgeInsets.only(right: scrollbarGutter),
                          itemCount: _directories.length,
                          itemBuilder: (context, index) {
                            final directory = _directories[index];
                            final isSelected = _selectedPath == directory.path;
                            final storage = _storageByPath[directory.path];
                            final freeBytes = storage?.freeBytes;
                            final requiredBytes = _downloadEstimate?.knownBytes;
                            final canFit = freeBytes != null && requiredBytes != null && requiredBytes > 0
                                ? freeBytes >= requiredBytes
                                : true;

                            String freeSpaceLabel;
                            if (_isLoadingStorage && storage == null) {
                              freeSpaceLabel = 'Checking storage...';
                            } else if (storage == null || freeBytes == null) {
                              freeSpaceLabel = 'Free storage: Not available';
                            } else {
                              freeSpaceLabel = 'Free storage: ${InstallRequirementsService.formatBytes(freeBytes)}';
                            }

                            return Card(
                              margin: const EdgeInsets.only(bottom: 6),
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
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  child: Row(
                                    children: [
                                      Icon(
                                        size: 20,
                                        Icons.folder,
                                        color: isSelected
                                            ? colorScheme.onPrimaryContainer
                                            : colorScheme.onSurfaceVariant,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    directory.path,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: textTheme.bodyMedium?.copyWith(
                                                      fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                                                      color: isSelected
                                                          ? colorScheme.onPrimaryContainer
                                                          : colorScheme.onSurface,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Text(
                                                  freeSpaceLabel,
                                                  textAlign: TextAlign.right,
                                                  style: textTheme.labelSmall?.copyWith(
                                                    color: isSelected
                                                        ? colorScheme.onPrimaryContainer.withValues(alpha: 0.9)
                                                        : colorScheme.onSurfaceVariant,
                                                  ),
                                                ),
                                              ],
                                            ),
                                            if (!canFit) ...[
                                              const SizedBox(height: 3),
                                              Row(
                                                children: [
                                                  const Spacer(),
                                                  Container(
                                                    margin: const EdgeInsets.only(left: 8),
                                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                    decoration: BoxDecoration(
                                                      color: colorScheme.errorContainer,
                                                      borderRadius: BorderRadius.circular(4),
                                                    ),
                                                    child: Text(
                                                      'Too small',
                                                      style: textTheme.labelSmall?.copyWith(
                                                        color: colorScheme.onErrorContainer,
                                                        fontWeight: FontWeight.w700,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                            if (storage != null && requiredBytes != null && requiredBytes > 0) ...[
                                              const SizedBox(height: 4),
                                              _buildStorageProgressBar(
                                                context,
                                                usedBytes: storage.usedBytes,
                                                totalBytes: storage.totalBytes,
                                                requiredBytes: requiredBytes,
                                                isSelected: isSelected,
                                                showDefaultTag: directory.isDefault,
                                                compact: true,
                                              ),
                                            ],
                                            if (directory.isDefault &&
                                                !(storage != null && requiredBytes != null && requiredBytes > 0)) ...[
                                              const SizedBox(height: 3),
                                              Row(
                                                children: [
                                                  const Spacer(),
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
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(null), child: const Text('Cancel')),
        FilledButton(
          onPressed: (_selectedPath != null && !_isInsufficientStorage)
              ? () => Navigator.of(context).pop(_selectedPath)
              : null,
          child: const Text('Install Here'),
        ),
      ],
    );
  }

  Widget _buildRequirementsSummary(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final estimate = _downloadEstimate;
    final hasUnknownParts = estimate?.hasUnknownItems ?? false;

    String downloadText;
    if (_isLoadingEstimate) {
      downloadText = 'Checking download size...';
    } else if (estimate == null || estimate.itemCount == 0) {
      downloadText = 'Download size: Not available';
    } else if (estimate.knownBytes <= 0 && hasUnknownParts) {
      downloadText = 'Download size: Unknown';
    } else if (hasUnknownParts) {
      downloadText =
          'Download size: at least ${InstallRequirementsService.formatBytes(estimate.knownBytes)} '
          '(${estimate.unknownItemCount} unknown item${estimate.unknownItemCount == 1 ? '' : 's'})';
    } else {
      downloadText = 'Download size: ${InstallRequirementsService.formatBytes(estimate.knownBytes)}';
    }

    return Container(
      width: 500,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: _isInsufficientStorage
              ? colorScheme.error.withValues(alpha: 0.5)
              : colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(downloadText, style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant)),
          if (_isInsufficientStorage) ...[
            const SizedBox(height: 8),
            Text(
              'Not enough storage in this location for the required download.',
              style: textTheme.bodySmall?.copyWith(color: colorScheme.error, fontWeight: FontWeight.w600),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStorageProgressBar(
    BuildContext context, {
    required int usedBytes,
    required int totalBytes,
    required int requiredBytes,
    required bool isSelected,
    bool showDefaultTag = false,
    bool compact = false,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    if (totalBytes <= 0) {
      return const SizedBox.shrink();
    }

    final freeBytes = (totalBytes - usedBytes).clamp(0, totalBytes);
    final existingUsedFraction = (usedBytes / totalBytes).clamp(0.0, 1.0);
    final installFractionRaw = (requiredBytes / totalBytes).clamp(0.0, 1.0);
    final maxInstallFraction = (1.0 - existingUsedFraction).clamp(0.0, 1.0);
    final selectedInstallFraction = installFractionRaw.clamp(0.0, maxInstallFraction);
    final canFit = freeBytes >= requiredBytes;
    final overflowBytes = canFit ? 0 : (requiredBytes - freeBytes);

    // Tone 1 = already used, tone 2 = projected game usage, tone 3 = remaining free.
    final existingUsedColor = _storageUsedColor;
    final installUsedColor = canFit ? _storageGameColor : _storageOverflowColor;
    final remainingColor = _storageFreeColor;
    final animationDuration = defaultTargetPlatform == TargetPlatform.windows
        ? Duration.zero
        : const Duration(milliseconds: 380);

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: isSelected ? selectedInstallFraction : 0.0),
      duration: animationDuration,
      curve: Curves.easeInOutCubic,
      builder: (context, animatedInstallFraction, _) {
        final remainingFraction = (1.0 - existingUsedFraction - animatedInstallFraction).clamp(0.0, 1.0);
        String pctLabel(double fraction) {
          final pct = fraction * 100;
          if (pct > 0 && pct < 1) return '<1%';
          if (pct < 10) return '${pct.toStringAsFixed(1)}%';
          return '${pct.toStringAsFixed(0)}%';
        }

        final usedPct = pctLabel(existingUsedFraction);
        final gamePct = pctLabel(animatedInstallFraction);
        final freePct = pctLabel(remainingFraction);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.9)),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: SizedBox(
                  height: compact ? 10 : 14,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final totalWidth = constraints.maxWidth;
                      final usedWidth = (totalWidth * existingUsedFraction).clamp(0.0, totalWidth);
                      final installWidth = (totalWidth * animatedInstallFraction).clamp(0.0, totalWidth - usedWidth);

                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          DecoratedBox(decoration: BoxDecoration(color: remainingColor)),
                          if (usedWidth > 0)
                            Positioned(
                              left: 0,
                              top: 0,
                              bottom: 0,
                              width: usedWidth,
                              child: DecoratedBox(decoration: BoxDecoration(color: existingUsedColor)),
                            ),
                          if (installWidth > 0)
                            Positioned(
                              left: usedWidth,
                              top: 0,
                              bottom: 0,
                              width: installWidth,
                              child: DecoratedBox(decoration: BoxDecoration(color: installUsedColor)),
                            ),
                          if (usedWidth > 1 && usedWidth < totalWidth)
                            Positioned(
                              left: usedWidth - 0.5,
                              top: 0,
                              bottom: 0,
                              width: 1,
                              child: DecoratedBox(
                                decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.25)),
                              ),
                            ),
                          if (installWidth > 1 && (usedWidth + installWidth) < totalWidth)
                            Positioned(
                              left: (usedWidth + installWidth) - 0.5,
                              top: 0,
                              bottom: 0,
                              width: 1,
                              child: DecoratedBox(
                                decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.25)),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text(
                    isSelected
                        ? (canFit
                              ? 'Used $usedPct + Game $gamePct (${InstallRequirementsService.formatBytes(requiredBytes)}) + Free $freePct '
                                    '(${InstallRequirementsService.formatBytes(totalBytes)} total)'
                              : 'Need ${InstallRequirementsService.formatBytes(overflowBytes)} more '
                                    '(Used $usedPct + Game $gamePct (${InstallRequirementsService.formatBytes(requiredBytes)}) + Free $freePct)')
                        : 'Used $usedPct + Free $freePct '
                              '(${InstallRequirementsService.formatBytes(totalBytes)} total)',
                    style: textTheme.labelSmall?.copyWith(
                      color: isSelected && !canFit ? colorScheme.error : colorScheme.onSurfaceVariant,
                      fontWeight: isSelected && !canFit ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
                if (showDefaultTag) ...[
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Container(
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
                  ),
                ],
              ],
            ),
          ],
        );
      },
    );
  }
}
