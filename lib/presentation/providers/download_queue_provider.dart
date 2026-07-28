import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../domain/entities/game.dart';
import '../../domain/entities/download_queue_item.dart';
import '../../data/services/archive_download_service.dart';
import '../../data/services/auth_service.dart';
import '../../data/services/game_operations_service.dart';
import '../../data/services/game_storage_service.dart';
import '../../data/services/install_requirements_service.dart';
import '../../data/services/js_script_executor_service.dart';
import 'download_state_provider.dart';

/// Singleton provider managing the global download queue.
///
/// One item downloads at a time. The queue can be reordered, stopped,
/// and restarted by the user. Speed samples are accumulated every second
/// for the rolling speed graph.
class DownloadQueueProvider extends ChangeNotifier {
  static final DownloadQueueProvider _instance = DownloadQueueProvider._internal();
  factory DownloadQueueProvider() => _instance;
  DownloadQueueProvider._internal();

  static const int _speedHistoryLength = 60; // 60 one-second samples = 60 s window

  final List<DownloadQueueItem> _queue = [];

  /// Whether a stop has been requested for the active item.
  bool _cancelActive = false;

  /// Guard so we don't start two concurrent downloads.
  bool _isProcessing = false;

  // Speed tracking state (reset each time a new item starts)
  int _prevBytesSnapshot = 0;
  int _prevExtractBytesSnapshot = 0;
  int _prevPackageBytesSnapshot = 0;
  DateTime? _prevSampleTime;
  Timer? _speedTimer;

  /// Throttle: minimum ms between progress-driven notifyListeners calls.
  static const int _progressThrottleMs = 250;
  DateTime _lastProgressUpdate = DateTime(0);

  // ── Public accessors ────────────────────────────────────────────────────────

  List<DownloadQueueItem> get queue => List.unmodifiable(_queue);

  bool get hasActive => _queue.any((i) => i.isActive);

  /// The item currently being downloaded/extracted (null if none).
  DownloadQueueItem? get activeItem =>
      _queue.cast<DownloadQueueItem?>().firstWhere((i) => i!.isActive, orElse: () => null);

  /// Count of items waiting (not yet started / not finished).
  int get pendingCount => _queue.where((i) => i.status == DownloadStatus.queued).length;

  /// Visible badge count: active + queued (so sidebar badge reflects work remaining).
  int get badgeCount => _queue.where((i) => i.isActive || i.status == DownloadStatus.queued).length;

  // ── Queue operations ────────────────────────────────────────────────────────

  /// Add a game to the download queue.
  /// If the game is already queued/active, this is a no-op.
  void enqueue(Game game, String installDirectory) {
    final alreadyPresent = _queue.any(
      (i) =>
          i.game.id == game.id &&
          (i.status == DownloadStatus.queued ||
              i.status == DownloadStatus.downloading ||
              i.status == DownloadStatus.extracting),
    );
    if (alreadyPresent) return;

    _queue.add(
      DownloadQueueItem(
        id: '${game.id}_${DateTime.now().millisecondsSinceEpoch}',
        game: game,
        installDirectory: installDirectory,
        enqueuedAt: DateTime.now(),
      ),
    );
    notifyListeners();
    _processQueue();
  }

  /// Remove a queue entry.  Active downloads are stopped first.
  void remove(String itemId) {
    final idx = _queue.indexWhere((i) => i.id == itemId);
    if (idx == -1) return;

    if (_queue[idx].isActive) {
      // Signal cancellation; the processing loop will transition it to stopped.
      _cancelActive = true;
      // Replace with a sentinel so we can remove it after the future resolves.
      _queue[idx] = _queue[idx].copyWith(status: DownloadStatus.stopped, statusMessage: 'Cancelled');
    } else {
      _queue.removeAt(idx);
    }
    notifyListeners();
  }

  /// Request the active download to stop (does nothing if no active download).
  void stopActive() {
    if (!hasActive) return;
    _cancelActive = true;
    notifyListeners();
  }

  /// Re-queue a stopped or errored item from the beginning.
  void restart(String itemId) {
    final idx = _queue.indexWhere((i) => i.id == itemId);
    if (idx == -1) return;
    final item = _queue[idx];
    if (item.status != DownloadStatus.stopped && item.status != DownloadStatus.error) return;

    _queue[idx] = item.copyWith(
      status: DownloadStatus.queued,
      progress: 0.0,
      bytesReceived: 0,
      totalBytes: 0,
      extractedBytes: 0,
      statusMessage: 'Queued',
      currentSpeedBps: 0,
      speedSamples: [],
      extractSamples: [],
      clearErrorMessage: true,
      isInstallingPackages: false,
      packageProgress: 0.0,
      packageStatusMessage: '',
      packageSpeedBps: 0,
      packageSpeedSamples: [],
      packageBytesReceived: 0,
      packageTotalBytes: 0,
      clearCurrentPackageName: true,
    );
    notifyListeners();
    _processQueue();
  }

  /// Reorder queue items by item reference rather than list index.
  /// Use this when the drag-and-drop list is a filtered subset of the full queue.
  void reorderItems(DownloadQueueItem from, DownloadQueueItem to) {
    final oldIndex = _queue.indexOf(from);
    final newIndex = _queue.indexOf(to);
    if (oldIndex == -1 || newIndex == -1 || oldIndex == newIndex) return;
    final activeIdx = _findActiveIndex();
    if (oldIndex == activeIdx || newIndex == activeIdx) return;
    final item = _queue.removeAt(oldIndex);
    _queue.insert(newIndex, item);
    notifyListeners();
  }

  /// Reorder queue items via drag-and-drop indices.
  /// The active item (if any) cannot be moved and cannot be the target.
  void reorder(int oldIndex, int newIndex) {
    if (oldIndex == newIndex) return;
    // Clamp newIndex (ReorderableListView passes the post-removal index when
    // dragging downward, so we subtract 1 in that case).
    if (oldIndex < newIndex) newIndex -= 1;

    final activeIdx = _findActiveIndex();
    if (oldIndex == activeIdx || newIndex == activeIdx) return;

    final item = _queue.removeAt(oldIndex);
    _queue.insert(newIndex, item);
    notifyListeners();
  }

  /// Remove all completed / stopped / errored items.
  void clearFinished() {
    _queue.removeWhere(
      (i) =>
          i.status == DownloadStatus.complete || i.status == DownloadStatus.stopped || i.status == DownloadStatus.error,
    );
    notifyListeners();
  }

  // ── Internal download logic ─────────────────────────────────────────────────

  Future<void> _processQueue() async {
    if (_isProcessing) return;

    final nextIdx = _queue.indexWhere((i) => i.status == DownloadStatus.queued);
    if (nextIdx == -1) return;

    _isProcessing = true;
    _cancelActive = false;

    // Capture item identity so we can always find it (index may shift if the
    // user reorders the queue while we're running).
    final itemId = _queue[nextIdx].id;

    _updateItem(
      itemId,
      (i) => i.copyWith(
        status: DownloadStatus.downloading,
        statusMessage: 'Checking storage...',
        startedAt: DateTime.now(),
        speedSamples: [],
        extractSamples: [],
        extractedBytes: 0,
        currentSpeedBps: 0,
      ),
    );

    final game = _itemById(itemId)!.game;
    final installDir = _itemById(itemId)!.installDirectory;

    // Preflight storage check so queued jobs also fail fast when the selected
    // location does not have enough free space.
    final requirementsService = InstallRequirementsService();
    final estimate = await requirementsService.estimateDownloadBytes(game);
    final freeBytes = await requirementsService.getAvailableBytes(installDir);

    if (freeBytes != null && estimate.knownBytes > 0 && freeBytes < estimate.knownBytes) {
      _updateItem(
        itemId,
        (i) => i.copyWith(
          status: DownloadStatus.error,
          statusMessage:
              'Insufficient storage: ${InstallRequirementsService.formatBytes(freeBytes)} free, '
              '${InstallRequirementsService.formatBytes(estimate.knownBytes)} required',
          errorMessage: 'Insufficient storage in install location',
          completedAt: DateTime.now(),
          currentSpeedBps: 0,
        ),
      );
      _isProcessing = false;
      _cancelActive = false;
      _processQueue();
      return;
    }

    // Register with the window-close guard after preflight passes.
    DownloadStateProvider().startDownload(game.id, game.name);

    // Reset speed tracking.
    _prevBytesSnapshot = 0;
    _prevExtractBytesSnapshot = 0;
    _prevPackageBytesSnapshot = 0;
    _prevSampleTime = DateTime.now();
    _lastProgressUpdate = DateTime(0); // reset throttle for new item
    _speedTimer?.cancel();
    _speedTimer = Timer.periodic(const Duration(seconds: 1), (_) => _sampleSpeed(itemId));

    try {
      final archiveService = ArchiveDownloadService(AuthService());
      final opsService = GameOperationsService(JsScriptExecutorService(), archiveDownloader: archiveService);

      final result = await opsService.installGame(
        game,
        installDir,
        isCancelled: () => _cancelActive,
        onPackageProgress: (received, total, packageName, packageIndex, totalPackages) {
          final combinedProgress = totalPackages > 0
              ? (packageIndex + (total > 0 ? received / total : 0.0)) / totalPackages
              : 0.0;
          _updateItem(
            itemId,
            (i) => i.copyWith(
              isInstallingPackages: true,
              packageBytesReceived: received,
              packageTotalBytes: total,
              packageProgress: combinedProgress.clamp(0.0, 1.0),
              currentPackageName: packageName,
              packageStatusMessage:
                  '$packageName${totalPackages > 1 ? " (${packageIndex + 1}/$totalPackages)" : ""}'
                  '${total > 0 ? "  ${(received / (1024 * 1024)).toStringAsFixed(1)} / ${(total / (1024 * 1024)).toStringAsFixed(1)} MB" : ""}',
            ),
          );
        },
        onDownloadProgress: (received, total) {
          final isFinal = total > 0 && received >= total;
          final now = DateTime.now();
          if (!isFinal && now.difference(_lastProgressUpdate).inMilliseconds < _progressThrottleMs) {
            return;
          }
          _lastProgressUpdate = now;

          // When extraction is running alongside download (streaming tar),
          // the entire 0–98 % range maps to download progress (there is no
          // separate extraction phase). Otherwise use 0–80 % for download.
          final item = _itemById(itemId);
          final isStreamingExtract = item != null && item.extractedBytes > 0;
          final progressCap = isStreamingExtract ? 0.98 : 0.80;
          final progress = total > 0 ? (received / total) * progressCap : 0.0;
          final mbR = received / (1024 * 1024);
          final mbT = total / (1024 * 1024);
          final statusMsg = isStreamingExtract
              ? 'Downloading & extracting  ${mbR.toStringAsFixed(1)} / ${mbT.toStringAsFixed(1)} MB'
              : 'Downloading  ${mbR.toStringAsFixed(1)} MB / ${mbT.toStringAsFixed(1)} MB';
          _updateItem(
            itemId,
            (i) => i.copyWith(
              status: DownloadStatus.downloading,
              progress: progress,
              bytesReceived: received,
              totalBytes: total,
              statusMessage: statusMsg,
            ),
          );
        },
        onExtractProgress: (processed, total) {
          // During streaming tar the status is still `downloading` and
          // extraction runs in a background isolate. We silently update
          // extractedBytes so the speed sampler can build the extraction
          // graph — but we don't change status / progress (download
          // progress already drives 0–98 %).
          final idx = _queue.indexWhere((i) => i.id == itemId);
          if (idx == -1) return;
          if (_queue[idx].status == DownloadStatus.downloading) {
            _queue[idx] = _queue[idx].copyWith(extractedBytes: processed);
            return;
          }

          // Sequential extraction (ZIP): full UI update, 80–98 %.
          final isFinal = total > 0 && processed >= total;
          final now = DateTime.now();
          if (!isFinal && now.difference(_lastProgressUpdate).inMilliseconds < _progressThrottleMs) {
            return;
          }
          _lastProgressUpdate = now;
          final extractFrac = total > 0 ? processed / total : 0.0;
          final uiProgress = 0.80 + extractFrac * 0.18; // 80–98 %
          final mbP = processed / (1024 * 1024);
          final mbT = total / (1024 * 1024);
          _updateItem(
            itemId,
            (i) => i.copyWith(
              status: DownloadStatus.extracting,
              progress: uiProgress,
              extractedBytes: processed,
              statusMessage: 'Extracting  ${mbP.toStringAsFixed(1)} MB / ${mbT.toStringAsFixed(1)} MB',
            ),
          );
        },
        onStatusUpdate: (msg) {
          _updateItem(itemId, (i) => i.copyWith(statusMessage: msg));
        },
      );

      _updateItem(
        itemId,
        (i) => i.copyWith(
          status: result.success ? DownloadStatus.complete : DownloadStatus.error,
          progress: result.success ? 1.0 : i.progress,
          statusMessage: result.success ? 'Complete' : result.message,
          errorMessage: result.success ? null : result.message,
          completedAt: DateTime.now(),
          currentSpeedBps: 0,
          isInstallingPackages: false,
          packageSpeedBps: 0,
          clearCurrentPackageName: true,
        ),
      );

      // Persist the install path so the game detail page detects it as installed.
      if (result.success && result.installPath != null) {
        final storageService = GameStorageService();
        await storageService.saveGameInstallPath(game.id, result.installPath!);
      }
    } on DownloadCancelledException {
      _updateItem(
        itemId,
        (i) => i.copyWith(status: DownloadStatus.stopped, statusMessage: 'Stopped', currentSpeedBps: 0),
      );
    } catch (e) {
      _updateItem(
        itemId,
        (i) => i.copyWith(
          status: DownloadStatus.error,
          statusMessage: 'Error: $e',
          errorMessage: e.toString(),
          completedAt: DateTime.now(),
          currentSpeedBps: 0,
        ),
      );
    } finally {
      _speedTimer?.cancel();
      _isProcessing = false;
      _cancelActive = false;
      DownloadStateProvider().completeDownload(game.id);
      notifyListeners();
      // Kick off the next item (if any).
      _processQueue();
    }
  }

  void _sampleSpeed(String activeItemId) {
    final idx = _findActiveIndex();
    if (idx == -1) return;

    final now = DateTime.now();
    final elapsed = _prevSampleTime != null ? now.difference(_prevSampleTime!).inMilliseconds / 1000.0 : 1.0;

    final item = _queue[idx];

    if (item.status == DownloadStatus.downloading) {
      // ── Download speed ────────────────────────────────────────────────
      final deltaBytes = item.bytesReceived - _prevBytesSnapshot;
      final speedBps = (elapsed > 0 && deltaBytes >= 0) ? deltaBytes / elapsed : 0.0;
      final speedMBps = speedBps / (1024 * 1024);

      final newSamples = List<double>.from(item.speedSamples)..add(speedMBps.clamp(0, double.infinity));
      if (newSamples.length > _speedHistoryLength) newSamples.removeAt(0);

      _prevBytesSnapshot = item.bytesReceived;
      _prevSampleTime = now;

      _queue[idx] = item.copyWith(currentSpeedBps: speedBps.clamp(0, double.infinity), speedSamples: newSamples);

      // ── Extraction speed (streaming tar: runs alongside download) ───
      if (item.extractedBytes > 0) {
        final deltaExtract = item.extractedBytes - _prevExtractBytesSnapshot;
        final extractSpeedBps = (elapsed > 0 && deltaExtract >= 0) ? deltaExtract / elapsed : 0.0;
        final extractSpeedMBps = extractSpeedBps / (1024 * 1024);

        final newExtractSamples = List<double>.from(_queue[idx].extractSamples)
          ..add(extractSpeedMBps.clamp(0, double.infinity));
        if (newExtractSamples.length > _speedHistoryLength) newExtractSamples.removeAt(0);

        _prevExtractBytesSnapshot = item.extractedBytes;
        _queue[idx] = _queue[idx].copyWith(extractSamples: newExtractSamples);
      }
    } else if (item.status == DownloadStatus.extracting) {
      // ── Extraction speed (sequential, e.g. ZIP) ───────────────────────
      final deltaBytes = item.extractedBytes - _prevExtractBytesSnapshot;
      final speedBps = (elapsed > 0 && deltaBytes >= 0) ? deltaBytes / elapsed : 0.0;
      final speedMBps = speedBps / (1024 * 1024);

      final newExtractSamples = List<double>.from(item.extractSamples)..add(speedMBps.clamp(0, double.infinity));
      if (newExtractSamples.length > _speedHistoryLength) newExtractSamples.removeAt(0);

      _prevExtractBytesSnapshot = item.extractedBytes;
      _prevSampleTime = now;

      _queue[idx] = item.copyWith(
        currentSpeedBps: speedBps.clamp(0, double.infinity),
        extractSamples: newExtractSamples,
      );
    }

    // ── Package download speed (sampled independently) ────────────────────
    if (item.isInstallingPackages && item.packageBytesReceived > 0) {
      final pkgDeltaBytes = item.packageBytesReceived - _prevPackageBytesSnapshot;
      final pkgSpeedBps = (elapsed > 0 && pkgDeltaBytes >= 0) ? pkgDeltaBytes / elapsed : 0.0;
      final pkgSpeedMBps = pkgSpeedBps / (1024 * 1024);

      final newPkgSamples = List<double>.from(_queue[idx].packageSpeedSamples)
        ..add(pkgSpeedMBps.clamp(0, double.infinity));
      if (newPkgSamples.length > _speedHistoryLength) newPkgSamples.removeAt(0);

      _prevPackageBytesSnapshot = item.packageBytesReceived;

      _queue[idx] = _queue[idx].copyWith(
        packageSpeedBps: pkgSpeedBps.clamp(0, double.infinity),
        packageSpeedSamples: newPkgSamples,
      );
    }

    notifyListeners();
  }

  // ── Helpers ─────────────────────────────────────────────────────────────────

  int _findActiveIndex() => _queue.indexWhere((i) => i.isActive);

  DownloadQueueItem? _itemById(String id) =>
      _queue.cast<DownloadQueueItem?>().firstWhere((i) => i!.id == id, orElse: () => null);

  void _updateItem(String id, DownloadQueueItem Function(DownloadQueueItem) updater) {
    final idx = _queue.indexWhere((i) => i.id == id);
    if (idx == -1) return;
    _queue[idx] = updater(_queue[idx]);
    notifyListeners();
  }
}
