import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Displays predefined animal avatars on all platforms.
class ChildAvatar extends StatelessWidget {
  const ChildAvatar({
    super.key,
    this.avatarId,
    this.photoUrlOrPath,
    this.imageBytes,
    this.radius = 28,
    this.defaultIcon = Icons.child_care_rounded,
    this.backgroundColor,
    this.showBorder = true,
  });

  final String? avatarId;

  // Temporarily retained for existing screen compatibility.
  final String? photoUrlOrPath;
  final Uint8List? imageBytes;

  final double radius;
  final IconData defaultIcon;
  final Color? backgroundColor;
  final bool showBorder;

  static const Set<String> validAvatars = {
    'bear',
    'deer',
    'elephant',
    'fox',
    'giraffe',
    'koala',
    'lion',
    'monkey',
    'owl',
    'panda',
    'penguin',
  };

  String get _resolvedAvatar {
    final id = avatarId?.trim();

    if (id != null && validAvatars.contains(id)) {
      return id;
    }

    return 'panda';
  }

  Widget _fallbackIcon() {
    return Icon(
      defaultIcon,
      color: AppTheme.primaryTeal,
      size: widgetRadiusIconSize(radius),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bg = backgroundColor ?? AppTheme.primaryTeal.withValues(alpha: 0.12);

    final avatar = CircleAvatar(
      radius: radius,
      backgroundColor: bg,
      child: ClipOval(
        child: Image.asset(
          'assets/avatars/$_resolvedAvatar.png',
          width: radius * 2,
          height: radius * 2,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) {
            return _fallbackIcon();
          },
        ),
      ),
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
