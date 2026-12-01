import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/activity_model.dart';
import '../../models/assessment_model.dart';
import '../../models/child_profile.dart';
import '../../models/observation_model.dart';
import '../../models/screen_time_model.dart';
import '../constants/disclaimers.dart';
import '../utils/age_utils.dart';

class PdfReportService {
  PdfReportService._();
  static final PdfReportService instance = PdfReportService._();

  Future<File> generateChildReport({
    required ChildProfile child,
    required DateTime dateFrom,
    required DateTime dateTo,
    required List<AssessmentRecord> assessments,
    required List<ObservationSessionRecord> observations,
    required List<ScreenTimeEntry> screenTimeEntries,
    required List<DevelopmentalActivity> activities,
  }) async {
    final doc = pw.Document();
    final fromDay = DateTime(dateFrom.year, dateFrom.month, dateFrom.day);
    final toDay = DateTime(dateTo.year, dateTo.month, dateTo.day, 23, 59, 59);

    final filteredAssessments = assessments
        .where((a) => !a.createdAt.isBefore(fromDay) && !a.createdAt.isAfter(toDay))
        .toList();
    final filteredObs = observations
        .where(
          (o) => !o.recordedAt.isBefore(fromDay) && !o.recordedAt.isAfter(toDay),
        )
        .toList();
    final filteredScreen = screenTimeEntries
        .where((s) => !s.entryDate.isBefore(fromDay) && !s.entryDate.isAfter(toDay))
        .toList();

    final totalScreenMins =
        filteredScreen.fold<int>(0, (s, e) => s + e.durationMinutes);
    final eduMins = filteredScreen
        .where((e) => e.category == 'educational')
        .fold<int>(0, (s, e) => s + e.durationMinutes);
    final entMins = filteredScreen
        .where((e) => e.category == 'entertainment')
        .fold<int>(0, (s, e) => s + e.durationMinutes);
    final gamMins = filteredScreen
        .where((e) => e.category == 'gaming_video')
        .fold<int>(0, (s, e) => s + e.durationMinutes);

    final completedCount =
        activities.where((a) => a.progressStatus == 'completed').length;
    final inProgressCount =
        activities.where((a) => a.progressStatus == 'in_progress').length;
    final pendingCount =
        activities.where((a) => a.progressStatus == 'pending').length;

    final teal = PdfColor.fromHex('#2E868A');
    final lightTeal = PdfColor.fromHex('#EAF5F4');
    final slate = PdfColor.fromHex('#1E363D');

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (context) => [
          // Header banner
          pw.Container(
            padding: const pw.EdgeInsets.all(16),
            decoration: pw.BoxDecoration(
              color: teal,
              borderRadius: pw.BorderRadius.circular(10),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'NurtureSteps',
                      style: pw.TextStyle(
                        color: PdfColors.white,
                        fontSize: 20,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.SizedBox(height: 3),
                    pw.Text(
                      'Early Childhood Developmental Monitoring Report',
                      style: const pw.TextStyle(
                        color: PdfColors.white,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      'Generated: ${DateTime.now().toIso8601String().substring(0, 10)}',
                      style: const pw.TextStyle(
                        color: PdfColors.white,
                        fontSize: 10,
                      ),
                    ),
                    pw.Text(
                      'Range: ${fromDay.toIso8601String().substring(0, 10)} to ${dateTo.toIso8601String().substring(0, 10)}',
                      style: const pw.TextStyle(
                        color: PdfColors.white,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 14),

          // Child summary
          pw.Container(
            padding: const pw.EdgeInsets.all(12),
            decoration: pw.BoxDecoration(
              color: lightTeal,
              borderRadius: pw.BorderRadius.circular(8),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'Child: ${child.childName}',
                      style: pw.TextStyle(
                        color: slate,
                        fontSize: 13,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.Text(
                      'Age: ${AgeUtils.formatAgeLabel(child.dateOfBirth)} (${AgeUtils.ageBandForMonths(AgeUtils.calculateAgeInMonths(child.dateOfBirth))})',
                      style: pw.TextStyle(color: slate, fontSize: 10),
                    ),
                  ],
                ),
                pw.Text(
                  'DOB: ${child.dateOfBirth.toIso8601String().substring(0, 10)}',
                  style: pw.TextStyle(color: slate, fontSize: 10),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 16),

          // Assessment History
          pw.Text(
            '1. Developmental Assessment Summary (${filteredAssessments.length})',
            style: pw.TextStyle(
              color: teal,
              fontSize: 14,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.SizedBox(height: 6),
          if (filteredAssessments.isEmpty)
            pw.Text('No assessments recorded in the selected date range.')
          else ...[
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
                fontSize: 9,
              ),
              headerDecoration: pw.BoxDecoration(color: teal),
              cellStyle: const pw.TextStyle(fontSize: 9),
              headers: ['Date', 'Age Group', 'Concern Level', 'Score %', 'Flagged Domains'],
              data: filteredAssessments.map((a) {
                return [
                  a.createdAt.toIso8601String().substring(0, 10),
                  a.ageGroup,
                  a.concernLevel.toUpperCase(),
                  a.concernPercentage != null
                      ? '${a.concernPercentage!.toStringAsFixed(1)}%'
                      : 'Insufficient',
                  a.flaggedDomains.isEmpty
                      ? 'None'
                      : a.flaggedDomains.join(', '),
                ];
              }).toList(),
            ),
            pw.SizedBox(height: 8),
            if (filteredAssessments.first.domains.isNotEmpty)
              pw.Wrap(
                spacing: 8,
                runSpacing: 6,
                children: filteredAssessments.first.domains.map((d) {
                  return pw.Container(
                    padding: const pw.EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: pw.BoxDecoration(
                      border: pw.Border.all(color: teal),
                      borderRadius: pw.BorderRadius.circular(6),
                    ),
                    child: pw.Text(
                      '${d.domain}: ${d.concernPercentage != null ? '${d.concernPercentage!.toStringAsFixed(0)}%' : 'N/A'}',
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                  );
                }).toList(),
              ),
          ],
          pw.SizedBox(height: 16),

          // Camera Observations
          pw.Text(
            '2. Guided Camera Observation Metrics (${filteredObs.length})',
            style: pw.TextStyle(
              color: teal,
              fontSize: 14,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.SizedBox(height: 6),
          if (filteredObs.isEmpty)
            pw.Text('No camera observation sessions in the selected date range.')
          else
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
                fontSize: 9,
              ),
              headerDecoration: pw.BoxDecoration(color: teal),
              cellStyle: const pw.TextStyle(fontSize: 9),
              headers: [
                'Date',
                'Activity',
                'Duration',
                'Face Vis %',
                'Engagement',
              ],
              data: filteredObs.map((o) {
                return [
                  o.recordedAt.toIso8601String().substring(0, 10),
                  o.activityTitle,
                  '${o.durationSeconds}s',
                  '${o.faceVisibilityRatio.toStringAsFixed(0)}%',
                  '${o.engagementLevel.toUpperCase()} (${o.attentionProxyScore.toStringAsFixed(0)}%)',
                ];
              }).toList(),
            ),
          pw.SizedBox(height: 16),

          // Screen-Time Summary
          pw.Text(
            '3. Screen-Time Monitoring Summary',
            style: pw.TextStyle(
              color: teal,
              fontSize: 14,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.SizedBox(height: 6),
          pw.Text(
            'Entries: ${filteredScreen.length} | Total Usage: $totalScreenMins min '
            '(Educational: $eduMins min, Entertainment: $entMins min, Gaming/Video: $gamMins min)',
            style: const pw.TextStyle(fontSize: 10),
          ),
          pw.SizedBox(height: 16),

          // Home Activity Completion
          pw.Text(
            '4. Home Development Activity Completion',
            style: pw.TextStyle(
              color: teal,
              fontSize: 14,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.SizedBox(height: 6),
          pw.Text(
            'Completed: $completedCount | In Progress: $inProgressCount | Pending: $pendingCount',
            style: const pw.TextStyle(fontSize: 10),
          ),
          pw.SizedBox(height: 18),

          // Medical Disclaimer
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              color: PdfColor.fromHex('#FFF7E8'),
              border: pw.Border.all(color: PdfColor.fromHex('#E6B86A')),
              borderRadius: pw.BorderRadius.circular(6),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'Important Medical & Privacy Disclaimer',
                  style: pw.TextStyle(
                    fontWeight: pw.FontWeight.bold,
                    fontSize: 10,
                  ),
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  '${Disclaimers.medical} ${Disclaimers.observation} ${Disclaimers.screenTime}',
                  style: const pw.TextStyle(fontSize: 9),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final dir = await getApplicationDocumentsDirectory();
    final reportsDir = Directory('${dir.path}/nurturesteps_reports');
    if (!await reportsDir.exists()) {
      await reportsDir.create(recursive: true);
    }
    final ts = DateTime.now().millisecondsSinceEpoch;
    final safeName = child.childName.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
    final file = File('${reportsDir.path}/NurtureSteps_${safeName}_$ts.pdf');
    await file.writeAsBytes(await doc.save(), flush: true);
    return file;
  }
}
