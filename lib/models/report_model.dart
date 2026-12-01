class GeneratedReportRecord {
  const GeneratedReportRecord({
    required this.id,
    required this.childId,
    required this.reportTitle,
    required this.dateFrom,
    required this.dateTo,
    required this.localFilePath,
    required this.createdAt,
    this.assessmentId,
    this.fileName,
    this.status,
    this.language = 'en',
    this.formatVersion = '1.0',
    this.fileSize,
    this.storagePath,
    this.isPendingSync = false,
  });

  final String id;
  final String childId;
  final String reportTitle;
  final DateTime dateFrom;
  final DateTime dateTo;
  final String localFilePath;
  final DateTime createdAt;
  final String? assessmentId;
  final String? fileName;
  final String? status;
  final String language;
  final String formatVersion;
  final int? fileSize;
  final String? storagePath;
  final bool isPendingSync;

  Map<String, dynamic> toJson() => {
        'id': id,
        'child_id': childId,
        'assessment_id': assessmentId,
        'report_title': reportTitle,
        'file_name': fileName,
        'status': status,
        'language': language,
        'format_version': formatVersion,
        'file_size': fileSize,
        'date_from': dateFrom.toIso8601String().substring(0, 10),
        'date_to': dateTo.toIso8601String().substring(0, 10),
        'local_file_path': localFilePath,
        'storage_path': storagePath,
        'created_at': createdAt.toIso8601String(),
        'is_pending_sync': isPendingSync,
      };

  factory GeneratedReportRecord.fromJson(Map<String, dynamic> json) {
    final created = DateTime.tryParse(
          (json['created_at'] ?? json['generated_at'] ?? '').toString(),
        ) ??
        DateTime.now();
    return GeneratedReportRecord(
      id: (json['report_id'] ?? json['id'] ?? '').toString(),
      childId: (json['child_id'] ?? '').toString(),
      assessmentId: json['assessment_id']?.toString(),
      reportTitle: (json['report_title'] ??
              json['file_name'] ??
              'Assessment Report')
          .toString(),
      fileName: json['file_name']?.toString(),
      status: json['status']?.toString(),
      language: (json['language'] ?? 'en').toString(),
      formatVersion: (json['format_version'] ?? '1.0').toString(),
      fileSize: (json['file_size'] as num?)?.toInt(),
      dateFrom: DateTime.tryParse((json['date_from'] ?? '').toString()) ??
          created,
      dateTo: DateTime.tryParse((json['date_to'] ?? '').toString()) ?? created,
      localFilePath: (json['local_file_path'] ?? '').toString(),
      storagePath: (json['object_path'] ?? json['storage_path'])?.toString(),
      createdAt: created,
      isPendingSync: json['is_pending_sync'] == true,
    );
  }
}
