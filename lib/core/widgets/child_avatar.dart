import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Multi-platform local-only avatar that safely displays:
/// 1. Direct memory bytes ([imageBytes])
/// 2. Base64 data URLs (`data:image/...;base64,...` or raw base64)
/// 3. Local device files (mobile/desktop only)
/// 4. Gentle fallback icon
class ChildAvatar extends StatelessWidget {
  const ChildAvatar({
    super.key,
    this.photoUrlOrPath,
    this.imageBytes,
    this.radius = 28,
    this.defaultIcon = Icons.child_care_rounded,
    this.backgroundColor,
    this.showBorder = true,
  });

  final String? photoUrlOrPath;
  final Uint8List? imageBytes;
  final double radius;
  final IconData defaultIcon;
  final Color? backgroundColor;
  final bool showBorder;

  ImageProvider? _resolveImage() {
    if (imageBytes != null && imageBytes!.isNotEmpty) {
      return MemoryImage(imageBytes!);
    }

    final raw = photoUrlOrPath?.trim();
    if (raw == null || raw.isEmpty) return null;

    // Base64 data URL
    if (raw.startsWith('data:image') && raw.contains(',')) {
      try {
        final b64 = raw.split(',').last;
        final bytes = base64Decode(b64);
        return MemoryImage(bytes);
      } catch (_) {
        return null;
      }
    }

    // Raw base64 string
    if (raw.length > 100 &&
        !raw.startsWith('/') &&
        !raw.contains('://') &&
        !raw.contains(r'\')) {
      try {
        final bytes = base64Decode(raw);
        return MemoryImage(bytes);
      } catch (_) {
        // Not base64
      }
    }

    // Local file path (only supported on non-web platforms)
    if (!kIsWeb) {
      try {
        final f = io.File(raw);
        if (f.existsSync()) {
          return FileImage(f);
        }
      } catch (_) {
        return null;
      }
    }

    return null;
  }

  @override
  Widget build(BuildContext context) {
    final provider = _resolveImage();
    final bg = backgroundColor ??
        AppTheme.primaryTeal.withValues(alpha: 0.12);

    final avatar = CircleAvatar(
      radius: radius,
      backgroundColor: bg,
      backgroundImage: provider,
      child: provider == null
          ? Icon(
              defaultIcon,
              color: AppTheme.primaryTeal,
              size: widgetRadiusIconSize(radius),
            )
          : null,
    );

    if (!showBorder) return avatar;

    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: AppTheme.primaryTeal.withValues(alpha: 0.25),
          width: 2,
        ),
        boxShadow: [
          BoxShadow(
            color: AppTheme.primaryTeal.withValues(alpha: 0.12),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: avatar,
    );
  }

  double widgetRadiusIconSize(double r) => r * 1.05;
}
