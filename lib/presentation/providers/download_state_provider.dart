import 'package:flutter/foundation.dart';

/// Global provider to track active downloads/installations
/// Used to prevent window closing during active operations
class DownloadStateProvider extends ChangeNotifier {
  static final DownloadStateProvider _instance = DownloadStateProvider._internal();

  factory DownloadStateProvider() => _instance;

  DownloadStateProvider._internal();

  final Map<String, String> _activeDownloads = {}; // gameId -> gameName

  /// Check if any downloads are active
  bool get hasActiveDownloads => _activeDownloads.isNotEmpty;

  /// Get count of active downloads
  int get activeDownloadCount => _activeDownloads.length;

  /// Get list of game names being downloaded
  List<String> get activeGameNames => _activeDownloads.values.toList();

  /// Register a download as active
  void startDownload(String gameId, String gameName) {
    _activeDownloads[gameId] = gameName;
    notifyListeners();
  }

  /// Mark a download as complete
  void completeDownload(String gameId) {
    _activeDownloads.remove(gameId);
    notifyListeners();
  }

  /// Clear all downloads (force cleanup)
  void clearAll() {
    _activeDownloads.clear();
    notifyListeners();
  }
}
