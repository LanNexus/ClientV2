import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Widget that displays an image from cache or network
///
/// Uses local cached file path if available, otherwise falls back to network URL
class CachedNetworkImage extends StatelessWidget {
  final String? networkUrl;
  final String? cachedPath;
  final BoxFit? fit;
  final double? width;
  final double? height;
  final Widget? placeholder;
  final Widget? errorWidget;
  final AlignmentGeometry alignment;

  const CachedNetworkImage({
    super.key,
    this.networkUrl,
    this.cachedPath,
    this.fit,
    this.width,
    this.height,
    this.placeholder,
    this.errorWidget,
    this.alignment = Alignment.center,
  });

  @override
  Widget build(BuildContext context) {
    // Priority: cached path > network URL > error widget

    // Try cached path first
    if (cachedPath != null && cachedPath!.isNotEmpty) {
      final file = File(cachedPath!);
      if (file.existsSync()) {
        return Image.file(
          file,
          fit: fit,
          width: width,
          height: height,
          alignment: alignment,
          errorBuilder: (context, error, stackTrace) {
            // If cached file fails, try network
            return _buildNetworkImage(context);
          },
        );
      }
    }

    // Fall back to network
    return _buildNetworkImage(context);
  }

  Widget _buildNetworkImage(BuildContext context) {
    if (networkUrl != null && networkUrl!.isNotEmpty) {
      return Image.network(
        networkUrl!,
        fit: fit,
        width: width,
        height: height,
        alignment: alignment,
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) return child;

          return placeholder ??
              Center(
                child: CircularProgressIndicator(
                  value: loadingProgress.expectedTotalBytes != null
                      ? loadingProgress.cumulativeBytesLoaded / loadingProgress.expectedTotalBytes!
                      : null,
                ),
              );
        },
        errorBuilder: (context, error, stackTrace) {
          return errorWidget ?? _buildDefaultError(context);
        },
      );
    }

    // No URL available
    return errorWidget ?? _buildDefaultError(context);
  }

  Widget _buildDefaultError(BuildContext context) {
    return Container(
      width: width,
      height: height,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Icon(Icons.image_not_supported_outlined, color: Theme.of(context).colorScheme.onSurfaceVariant, size: 48),
    );
  }
}

/// ImageProvider that uses cached file or network
class CachedNetworkImageProvider extends ImageProvider<CachedNetworkImageProvider> {
  final String? networkUrl;
  final String? cachedPath;

  const CachedNetworkImageProvider({this.networkUrl, this.cachedPath});

  @override
  Future<CachedNetworkImageProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<CachedNetworkImageProvider>(this);
  }

  @override
  ImageStreamCompleter loadImage(CachedNetworkImageProvider key, ImageDecoderCallback decode) {
    // Try cached path first
    if (cachedPath != null && cachedPath!.isNotEmpty) {
      final file = File(cachedPath!);
      if (file.existsSync()) {
        final fileImage = FileImage(file);
        return fileImage.loadImage(fileImage, decode);
      }
    }

    // Fall back to network
    if (networkUrl != null && networkUrl!.isNotEmpty) {
      final networkImage = NetworkImage(networkUrl!);
      return networkImage.loadImage(networkImage, decode);
    }

    // No image available - return error
    return OneFrameImageStreamCompleter(Future.error('No image URL or cached path provided'));
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CachedNetworkImageProvider && other.networkUrl == networkUrl && other.cachedPath == cachedPath;
  }

  @override
  int get hashCode => Object.hash(networkUrl, cachedPath);
}
