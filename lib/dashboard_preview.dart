import 'package:flutter/material.dart';

import 'core/theme/app_theme.dart';
import 'features/analytics/dashboard_screen.dart';

void main() {
  runApp(const GrowStepsDashboardPreview());
}

class GrowStepsDashboardPreview extends StatelessWidget {
  const GrowStepsDashboardPreview({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GrowSteps Dashboard Preview',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: const DashboardScreen(),
    );
  }
}
