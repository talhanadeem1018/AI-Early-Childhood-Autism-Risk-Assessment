import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../localization/app_strings.dart';
import 'animated_medical_logo.dart';
import 'interactive_medical_mascot.dart';

class DisclaimerBanner extends StatelessWidget {
  const DisclaimerBanner({
    super.key,
    required this.text,
    this.isWarning = false,
  });

  final String text;
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final bg = isWarning ? const Color(0xFFFFF6EA) : AppTheme.mintSurface;
    final border = isWarning
        ? const Color(0xFFE8C184)
        : AppTheme.primaryTeal.withValues(alpha: 0.28);
    final iconColor = isWarning ? AppTheme.moderateColor : AppTheme.primaryTeal;

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isWarning
                ? Icons.medical_information_rounded
                : Icons.info_outline_rounded,
            color: iconColor,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class AppShellScaffold extends StatelessWidget {
  const AppShellScaffold({
    super.key,
    required this.title,
    required this.body,
    this.actions,
    this.floatingActionButton,
    this.bottomNavigationBar,
    this.pendingSyncCount = 0,
    this.onSyncTap,
    this.showMascot = true,
  });

  final String title;
  final Widget body;
  final List<Widget>? actions;
  final Widget? floatingActionButton;
  final Widget? bottomNavigationBar;
  final int pendingSyncCount;
  final VoidCallback? onSyncTap;
  final bool showMascot;

  @override
  Widget build(BuildContext context) {
    Directionality.of(context);
    return Scaffold(
      appBar: AppBar(
        leadingWidth: 56,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AnimatedMedicalLogo(size: 34),
            const SizedBox(width: 8),
            Flexible(
              child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
        actions: [
          if (pendingSyncCount > 0)
            Tooltip(
              message: NurtureLanguage.t(
                '$pendingSyncCount record(s) pending sync',
                '$pendingSyncCount ریکارڈز کی مطابقت پذیری باقی ہے',
              ),
              child: InkWell(
                onTap: onSyncTap,
                borderRadius: BorderRadius.circular(20),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Chip(
                    visualDensity: VisualDensity.compact,
                    backgroundColor: const Color(0xFFFFF4E3),
                    label: Text(
                      NurtureLanguage.t(
                        '$pendingSyncCount pending',
                        '$pendingSyncCount زیر التوا',
                      ),
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.moderateColor,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ...?actions,
          if (showMascot)
            const Padding(
              padding: EdgeInsetsDirectional.only(end: 12),
              child: Center(
                child: InteractiveMedicalMascot(
                  size: 36,
                  showSpeechBubble: false,
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(child: body),
      floatingActionButton: floatingActionButton,
      bottomNavigationBar: bottomNavigationBar,
    );
  }
}

class EmptyStateWidget extends StatelessWidget {
  const EmptyStateWidget({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: const BoxDecoration(
                  color: AppTheme.mintSurface,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 38, color: AppTheme.primaryTeal),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 16),
                FilledButton(onPressed: onAction, child: Text(actionLabel!)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
