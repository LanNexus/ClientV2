import 'game.dart';

/// Status of a download queue entry
enum DownloadStatus { queued, downloading, extracting, complete, error, stopped }

/// Represents one entry in the global download queue
class DownloadQueueItem {
  final String id;
  final Game game;
  final String installDirectory;
  final DownloadStatus status;
  final double progress; // 0.0–1.0
  final int bytesReceived;
  final int totalBytes;
  final double currentSpeedBps; // bytes per second
  final List<double> speedSamples; // rolling MB/s samples for the download graph
  final int extractedBytes; // bytes extracted so far
  final List<double> extractSamples; // rolling MB/s samples for the extraction graph
  final String statusMessage;
  final DateTime enqueuedAt;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final String? errorMessage;

  // ── Package installation tracking ─────────────────────────────────────────
  /// Whether prerequisite packages are currently being downloaded/installed.
  final bool isInstallingPackages;

  /// Combined progress across all packages (0.0–1.0).
  final double packageProgress;

  /// Human-readable status for the current package step.
  final String packageStatusMessage;

  /// Current download speed for the active package in bytes/second.
  final double packageSpeedBps;

  /// Rolling MB/s samples for the package speed graph.
  final List<double> packageSpeedSamples;

  /// Bytes received for the current package download.
  final int packageBytesReceived;

  /// Total bytes for the current package download.
  final int packageTotalBytes;

  /// Name of the package currently being processed.
  final String? currentPackageName;

  const DownloadQueueItem({
    required this.id,
    required this.game,
    required this.installDirectory,
    this.status = DownloadStatus.queued,
    this.progress = 0.0,
    this.bytesReceived = 0,
    this.totalBytes = 0,
    this.currentSpeedBps = 0,
    this.speedSamples = const [],
    this.extractedBytes = 0,
    this.extractSamples = const [],
    this.statusMessage = 'Queued',
    required this.enqueuedAt,
    this.startedAt,
    this.completedAt,
    this.errorMessage,
    this.isInstallingPackages = false,
    this.packageProgress = 0.0,
    this.packageStatusMessage = '',
    this.packageSpeedBps = 0,
    this.packageSpeedSamples = const [],
    this.packageBytesReceived = 0,
    this.packageTotalBytes = 0,
    this.currentPackageName,
  });

  /// Whether the item is actively transferring data
  bool get isActive => status == DownloadStatus.downloading || status == DownloadStatus.extracting;

  /// Human-readable current speed string, e.g. "12.3 MB/s"
  String get speedLabel {
    if (currentSpeedBps <= 0) return '';
    if (currentSpeedBps < 1024) return '${currentSpeedBps.toStringAsFixed(0)} B/s';
    if (currentSpeedBps < 1024 * 1024) {
      return '${(currentSpeedBps / 1024).toStringAsFixed(1)} KB/s';
    }
    return '${(currentSpeedBps / (1024 * 1024)).toStringAsFixed(1)} MB/s';
  }

  /// Human-readable total size
  String get totalSizeLabel {
    if (totalBytes <= 0) return '';
    if (totalBytes < 1024 * 1024) return '${(totalBytes / 1024).toStringAsFixed(1)} KB';
    if (totalBytes < 1024 * 1024 * 1024) return '${(totalBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(totalBytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  DownloadQueueItem copyWith({
    DownloadStatus? status,
    double? progress,
    int? bytesReceived,
    int? totalBytes,
    double? currentSpeedBps,
    List<double>? speedSamples,
    int? extractedBytes,
    List<double>? extractSamples,
    String? statusMessage,
    DateTime? startedAt,
    DateTime? completedAt,
    String? errorMessage,
    bool clearErrorMessage = false,
    bool? isInstallingPackages,
    double? packageProgress,
    String? packageStatusMessage,
    double? packageSpeedBps,
    List<double>? packageSpeedSamples,
    int? packageBytesReceived,
    int? packageTotalBytes,
    String? currentPackageName,
    bool clearCurrentPackageName = false,
  }) {
    return DownloadQueueItem(
      id: id,
      game: game,
      installDirectory: installDirectory,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      bytesReceived: bytesReceived ?? this.bytesReceived,
      totalBytes: totalBytes ?? this.totalBytes,
      currentSpeedBps: currentSpeedBps ?? this.currentSpeedBps,
      speedSamples: speedSamples ?? this.speedSamples,
      extractedBytes: extractedBytes ?? this.extractedBytes,
      extractSamples: extractSamples ?? this.extractSamples,
      statusMessage: statusMessage ?? this.statusMessage,
      enqueuedAt: enqueuedAt,
      startedAt: startedAt ?? this.startedAt,
      completedAt: completedAt ?? this.completedAt,
      errorMessage: clearErrorMessage ? null : (errorMessage ?? this.errorMessage),
      isInstallingPackages: isInstallingPackages ?? this.isInstallingPackages,
      packageProgress: packageProgress ?? this.packageProgress,
      packageStatusMessage: packageStatusMessage ?? this.packageStatusMessage,
      packageSpeedBps: packageSpeedBps ?? this.packageSpeedBps,
      packageSpeedSamples: packageSpeedSamples ?? this.packageSpeedSamples,
      packageBytesReceived: packageBytesReceived ?? this.packageBytesReceived,
      packageTotalBytes: packageTotalBytes ?? this.packageTotalBytes,
      currentPackageName: clearCurrentPackageName ? null : (currentPackageName ?? this.currentPackageName),
    );
  }
}
