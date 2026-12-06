import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/localization/app_strings.dart';
import '../../core/services/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_shell.dart';
import '../../models/assessment_model.dart';
import '../../models/child_profile.dart';
import '../../providers/app_state_provider.dart';

class PdfReportsScreen extends StatefulWidget {
  const PdfReportsScreen({
    super.key,
    required this.child,
    this.state,
    this.initialAssessmentId,
  });

  final ChildProfile child;
  final AppStateProvider? state;
  final String? initialAssessmentId;

  @override
  State<PdfReportsScreen> createState() => _PdfReportsScreenState();
}

class _PdfReportsScreenState extends State<PdfReportsScreen> {
  String? _selectedAssessmentId;
  bool _loadingMeta = false;
  bool _generating = false;
  bool _downloading = false;
  String? _error;
  Map<String, dynamic>? _reportMetadata;

  @override
  void initState() {
    super.initState();
    final provider = widget.state ?? AppStateProvider.instance;
    final assessments = provider.assessmentsForChild(widget.child.id);
    _selectedAssessmentId = widget.initialAssessmentId ??
        (assessments.isNotEmpty ? assessments.first.id : null);
    if (_selectedAssessmentId != null && _selectedAssessmentId!.isNotEmpty) {
      _reportMetadata =
          provider.reportMetadataForAssessment(_selectedAssessmentId!);
      _loadReportMetadata();
    }
  }

  Future<void> _loadReportMetadata() async {
    final assessmentId = _selectedAssessmentId;
    if (assessmentId == null || assessmentId.isEmpty) return;

    setState(() {
      _loadingMeta = true;
      _error = null;
    });
    try {
      final provider = widget.state ?? AppStateProvider.instance;
      final meta = await provider.getAssessmentReportMetadata(assessmentId);
      if (!mounted) return;
      setState(() {
        _reportMetadata = meta;
        _loadingMeta = false;
      });
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.message;
        _loadingMeta = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.toString();
        _loadingMeta = false;
      });
    }
  }

  Future<void> _generateAndPreview() async {
    final assessmentId = _selectedAssessmentId;
    if (_generating || assessmentId == null || assessmentId.isEmpty) return;

    setState(() {
      _generating = true;
      _error = null;
    });
    try {
      final provider = widget.state ?? AppStateProvider.instance;
      final res = await provider.generateAssessmentReport(assessmentId);
      if (!mounted) return;
      final report = res['report'] is Map
          ? Map<String, dynamic>.from(res['report'] as Map)
          : res;
      setState(() {
        _reportMetadata = {
          'assessment_id': assessmentId,
          'status': report['status'] ?? 'ready',
          'report': report,
        };
        _generating = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            NurtureLanguage.t(
              'Official English PDF report ready.',
              'باضابطہ انگریزی پی ڈی ایف رپورٹ تیار ہے۔',
            ),
          ),
        ),
      );
      final reportId = (report['id'] ?? report['report_id'] ?? '').toString();
      if (reportId.isNotEmpty) {
        await _downloadAndPreview(reportId);
      }
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.message;
        _generating = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.toString();
        _generating = false;
      });
    }
  }

  Future<void> _downloadAndPreview(String reportId) async {
    if (_downloading) return;
    setState(() {
      _downloading = true;
      _error = null;
    });
    try {
      final provider = widget.state ?? AppStateProvider.instance;
      final linkData = await provider.getAssessmentReportDownloadLink(reportId);
      final url = (linkData['download_url'] ?? '').toString();
      final fileName =
          (linkData['file_name'] ?? 'Assessment_Report.pdf').toString();
      if (url.isEmpty) {
        throw const ApiException(502, 'Download link was empty.');
      }
      final Uint8List bytes = await provider.downloadAssessmentReportBytes(url);
      if (!mounted) return;
      setState(() => _downloading = false);

      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: AppBar(
              title: Text(fileName),
              actions: [
                IconButton(
                  tooltip: NurtureLanguage.t('Share PDF', 'پی ڈی ایف شیئر کریں'),
                  icon: const Icon(Icons.share_rounded),
                  onPressed: () => _shareBytes(bytes, fileName),
                ),
              ],
            ),
            body: PdfPreview(build: (_) async => bytes),
          ),
        ),
      );
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.message;
        _downloading = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.toString();
        _downloading = false;
      });
    }
  }

  Future<void> _shareBytes(Uint8List bytes, String fileName) async {
    try {
      if (!kIsWeb) {
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/$fileName');
        await file.writeAsBytes(bytes, flush: true);
        await Share.shareXFiles([XFile(file.path)]);
      } else {
        await Share.shareXFiles([
          XFile.fromData(bytes, mimeType: 'application/pdf', name: fileName),
        ]);
      }
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to share PDF: $err')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = widget.state ?? AppStateProvider.instance;
    final assessments = provider.assessmentsForChild(widget.child.id);
    final report = _reportMetadata?['report'] is Map
        ? Map<String, dynamic>.from(_reportMetadata!['report'] as Map)
        : null;
    final reportStatus = (_reportMetadata?['status'] ?? 'not_generated').toString();
    final reportId = (report?['id'] ?? report?['report_id'] ?? '').toString();

    return AnimatedBuilder(
      animation: Listenable.merge([provider, NurtureLanguage.localeNotifier]),
      builder: (context, _) {
        return AppShellScaffold(
          title: NurtureLanguage.t('Official PDF Reports', 'باضابطہ پی ڈی ایف رپورٹس'),
          body: assessments.isEmpty
              ? EmptyStateWidget(
                  icon: Icons.picture_as_pdf_outlined,
                  title: NurtureLanguage.t(
                    'No Completed Assessments',
                    'کوئی مکمل شدہ اسیسمنٹ نہیں',
                  ),
                  message: NurtureLanguage.t(
                    'Complete a developmental assessment for ${widget.child.childName} first to generate an official English PDF report.',
                    'باضابطہ انگریزی پی ڈی ایف رپورٹ بنانے کے لیے پہلے ${widget.child.childName} کی اسیسمنٹ مکمل کریں۔',
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    DisclaimerBanner(text: NurtureLanguage.disclaimer),
                    const SizedBox(height: 12),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              NurtureLanguage.t(
                                'Select Completed Assessment',
                                'مکمل شدہ اسیسمنٹ منتخب کریں',
                              ),
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 10),
                            DropdownButtonFormField<String>(
                              initialValue: assessments.any(
                                      (a) => a.id == _selectedAssessmentId)
                                  ? _selectedAssessmentId
                                  : assessments.first.id,
                              decoration: InputDecoration(
                                labelText: NurtureLanguage.t(
                                  'Assessment',
                                  'اسیسمنٹ',
                                ),
                              ),
                              items: [
                                for (final AssessmentRecord a in assessments)
                                  DropdownMenuItem(
                                    value: a.id,
                                    child: Text(
                                      '${DateFormat.yMMMd().format(a.createdAt.toLocal())} • ${a.concernLevel.toUpperCase()}',
                                    ),
                                  ),
                              ],
                              onChanged: (val) {
                                if (val == null) return;
                                setState(() {
                                  _selectedAssessmentId = val;
                                  _reportMetadata = null;
                                });
                                _loadReportMetadata();
                              },
                            ),
                            const SizedBox(height: 10),
                            Text(
                              NurtureLanguage.t(
                                'Official reports are generated by the backend in English.',
                                'باضابطہ رپورٹس بیک اینڈ کے ذریعے انگریزی میں تیار کی جاتی ہیں۔',
                              ),
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppTheme.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_error != null) ...[
                      Card(
                        color: AppTheme.highColor.withValues(alpha: 0.08),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _error!,
                                style: const TextStyle(color: AppTheme.highColor),
                              ),
                              const SizedBox(height: 8),
                              TextButton.icon(
                                onPressed: _loadReportMetadata,
                                icon: const Icon(Icons.refresh_rounded),
                                label: Text(NurtureLanguage.retry),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (_loadingMeta)
                      const Center(
                        child: Padding(
                          padding: EdgeInsets.all(20),
                          child: CircularProgressIndicator(),
                        ),
                      )
                    else
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.picture_as_pdf_rounded,
                                      color: AppTheme.primaryTeal),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      reportStatus == 'ready'
                                          ? (report?['file_name'] ??
                                                  'Assessment Report (Ready)')
                                              .toString()
                                          : NurtureLanguage.t(
                                              'Report not generated yet',
                                              'رپورٹ ابھی تیار نہیں کی گئی',
                                            ),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              if (reportStatus == 'ready' && reportId.isNotEmpty)
                                FilledButton.icon(
                                  onPressed: _downloading
                                      ? null
                                      : () => _downloadAndPreview(reportId),
                                  icon: _downloading
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white,
                                          ),
                                        )
                                      : const Icon(Icons.visibility_rounded),
                                  label: Text(
                                    NurtureLanguage.t(
                                      'Download & Preview PDF',
                                      'پی ڈی ایف ڈاؤن لوڈ اور پیش نظارہ کریں',
                                    ),
                                  ),
                                )
                              else
                                FilledButton.icon(
                                  onPressed:
                                      _generating ? null : _generateAndPreview,
                                  icon: _generating
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white,
                                          ),
                                        )
                                      : const Icon(Icons.picture_as_pdf_rounded),
                                  label: Text(
                                    NurtureLanguage.t(
                                      'Generate Official PDF Report',
                                      'باضابطہ پی ڈی ایف رپورٹ بنائیں',
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
        );
      },
    );
  }
}
