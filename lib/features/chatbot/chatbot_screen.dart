import 'dart:convert';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/app_config.dart';
import '../../core/localization/app_strings.dart';
import '../../core/services/session_service.dart';
import '../../core/theme/app_theme.dart';
import '../../models/child_profile.dart';
import '../../providers/app_state_provider.dart';

class ChatActivity {
  ChatActivity({
    required this.activityId,
    this.title = '',
    this.purpose = '',
    this.domain,
    this.instructions = const [],
    this.materials = const [],
    this.durationMinutes,
    this.safetyGuidance = '',
    this.link,
    this.nonTherapyNotice = '',
  });

  final String activityId;
  final String title;
  final String purpose;
  final String? domain;
  final List<String> instructions;
  final List<String> materials;
  final int? durationMinutes;
  final String safetyGuidance;
  final String? link;
  final String nonTherapyNotice;

  factory ChatActivity.fromJson(Map<String, dynamic> json) {
    return ChatActivity(
      activityId: (json['activity_id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      purpose: (json['purpose'] ?? '').toString(),
      domain: json['domain']?.toString(),
      instructions: _stringList(json['instructions']),
      materials: _stringList(json['materials']),
      durationMinutes: json['duration_minutes'] is int
          ? json['duration_minutes'] as int
          : int.tryParse('${json['duration_minutes']}'),
      safetyGuidance: (json['safety_guidance'] ?? '').toString(),
      link: (json['link'] as String?)?.trim(),
      nonTherapyNotice: (json['non_therapy_notice'] ?? '').toString(),
    );
  }

  static List<String> _stringList(dynamic value) {
    if (value is! List) return const [];
    return value.map((e) => e.toString()).where((e) => e.trim().isNotEmpty).toList();
  }
}

class ChatMessage {
  ChatMessage({
    required this.role,
    required this.content,
    required this.timestamp,
    this.language = 'en',
    this.activities = const [],
    this.followUpQuestion,
    this.assessmentSummary = false,
    this.isError = false,
  });

  final String role; // 'user' or 'assistant'
  final String content;
  final DateTime timestamp;
  final String language;
  final List<ChatActivity> activities;
  final String? followUpQuestion;
  final bool assessmentSummary;
  final bool isError;
}

class ChatbotScreen extends StatefulWidget {
  const ChatbotScreen({
    super.key,
    this.session,
    this.child,
    this.state,
    this.httpClient,
    this.children,
  });

  final SessionService? session;
  final ChildProfile? child;
  final AppStateProvider? state;
  final http.Client? httpClient;
  final List<ChildProfile>? children;

  @override
  State<ChatbotScreen> createState() => _ChatbotScreenState();
}

class _ChatbotScreenState extends State<ChatbotScreen> {
  final List<ChatMessage> _messages = [];
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final Uuid _uuid = const Uuid();

  late final FlutterTts _tts;
  late final stt.SpeechToText _speech;

  bool _isListening = false;
  bool _isSpeaking = false;
  bool _voiceMode = false;
  bool _isSending = false;
  String? _error;
  String? _lastFailedText;
  String? _lastFailedRequestId;

  ChildProfile? _child;
  List<ChildProfile> _children = const [];

  http.Client? _http;
  bool _ownsHttpClient = false;

  /// Incremented whenever the selected child changes. A response whose
  /// generation is stale is discarded so switching children never shows the
  /// previous child's answer (Feature 12).
  int _generation = 0;

  String get _language => NurtureLanguage.current == 'ur' ? 'ur' : 'en';

  @override
  void initState() {
    super.initState();
    _initTts();
    _speech = stt.SpeechToText();
    if (widget.httpClient != null) {
      _http = widget.httpClient;
    } else {
      _http = http.Client();
      _ownsHttpClient = true;
    }
    final provider = widget.state ?? AppStateProvider.instance;
    _children = widget.children ?? provider.children;
    _child = widget.child ?? provider.activeChild;
    _addInitialGreeting();
  }

  void _initTts() {
    _tts = FlutterTts();
    _tts.setStartHandler(() {
      if (mounted) setState(() => _isSpeaking = true);
    });
    _tts.setCompletionHandler(() {
      if (mounted) setState(() => _isSpeaking = false);
    });
    _tts.setErrorHandler((_) {
      if (mounted) setState(() => _isSpeaking = false);
    });
  }

  void _addInitialGreeting() {
    _messages.add(
      ChatMessage(
        role: 'assistant',
        content: NurtureLanguage.t(
          'Welcome! I am the GrowSteps AI Assistant. Ask me about your child\'s assessment results, developmental milestones (0–5 years) or suitable home activities.',
          'خوش آمدید! میں GrowSteps AI Assistant ہوں۔ اپنے بچے کے نتائج، نشوونما کے مراحل (۰–۵ سال) یا گھریلو سرگرمیوں کے بارے میں پوچھیں۔',
        ),
        timestamp: DateTime.now(),
        language: _language,
      ),
    );
  }

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    _tts.stop();
    _speech.stop();
    if (_ownsHttpClient) {
      _http?.close();
    }
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Child switching
  // ---------------------------------------------------------------------------

  void _switchChild(ChildProfile child) {
    if (child.id == _child?.id) return;
    _tts.stop();
    if (mounted) setState(() => _isSpeaking = false);
    _generation++;
    setState(() {
      _child = child;
      _messages.clear();
      _error = null;
      _lastFailedText = null;
      _lastFailedRequestId = null;
      _isSending = false;
    });
    _addInitialGreeting();
  }

  // ---------------------------------------------------------------------------
  // Sending
  // ---------------------------------------------------------------------------

  Future<void> _toggleListening() async {
    if (_isListening) {
      await _speech.stop();
      setState(() => _isListening = false);
      return;
    }
    final status = await Permission.microphone.request();
    if (status != PermissionStatus.granted) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            NurtureLanguage.t(
              'Microphone permission is required for voice input.',
              'آواز کے ذریعے پیغام بھیجنے کے لیے مائیکروفون کی اجازت درکار ہے۔',
            ),
          ),
        ),
      );
      return;
    }
    final available = await _speech.initialize(
      onError: (_) => setState(() => _isListening = false),
      onStatus: (status) {
        if (status == 'done' || status == 'notListening') {
          setState(() => _isListening = false);
        }
      },
    );
    if (available) {
      setState(() => _isListening = true);
      final localeId = _language == 'ur' ? 'ur_PK' : 'en_US';
      await _speech.listen(
        listenOptions: stt.SpeechListenOptions(localeId: localeId),
        onResult: (result) {
          setState(() => _textController.text = result.recognizedWords);
        },
      );
    }
  }

  Future<void> _copyResponse(ChatMessage msg) async {
    final buffer = StringBuffer(msg.content.trim());
    if (msg.followUpQuestion != null &&
        msg.followUpQuestion!.trim().isNotEmpty) {
      buffer.write('\n\n${msg.followUpQuestion!.trim()}');
    }
    for (final activity in msg.activities) {
      buffer.write('\n\n${activity.title}');
      if (activity.purpose.trim().isNotEmpty) {
        buffer.write('\n${activity.purpose.trim()}');
      }
      if (activity.link != null && activity.link!.trim().isNotEmpty) {
        buffer.write('\n${activity.link!.trim()}');
      }
    }
    try {
      await Clipboard.setData(ClipboardData(text: buffer.toString()));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            NurtureLanguage.t('Response copied', 'جواب کاپی ہو گیا'),
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            NurtureLanguage.t(
              'Could not copy the response',
              'جواب کاپی نہیں ہو سکا',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _speak(String text, String lang) async {
    if (_isSpeaking) {
      await _tts.stop();
      setState(() => _isSpeaking = false);
      return;
    }
    await _tts.setLanguage(lang == 'ur' ? 'ur-PK' : 'en-US');
    await _tts.setSpeechRate(0.5);
    await _tts.speak(text);
  }

  Future<void> _sendMessage([String? preset, String? retryId]) async {
    final text = (preset ?? _textController.text).trim();
    if (text.isEmpty || _isSending) return;
    final child = _child;
    if (child == null) {
      setState(() {
        _error = NurtureLanguage.t(
          'Please select a child profile first.',
          'پہلے بچے کا پروفائل منتخب کریں۔',
        );
      });
      return;
    }

    final requestId = retryId ?? _uuid.v4();
    if (retryId == null) _textController.clear();
    final userMsg = ChatMessage(
      role: 'user',
      content: text,
      timestamp: DateTime.now(),
      language: _language,
    );

    final gen = _generation;
    setState(() {
      if (retryId == null) _messages.add(userMsg);
      _lastFailedText = null;
      _lastFailedRequestId = null;
      _isSending = true;
      _error = null;
    });
    _scrollToBottom();

    try {
      final session = widget.session ?? SessionService.instance;
      final token = await session.readAccessToken();
      final url = Uri.parse('${AppConfig.apiBaseUrl}/api/v1/chatbot/message');
      final headers = <String, String>{'Content-Type': 'application/json'};
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }

      final response = await _http!
          .post(
            url,
            headers: headers,
            body: jsonEncode({
              'message': text,
              'language': _language,
              'child_id': child.id,
              'request_id': requestId,
            }),
          )
          .timeout(const Duration(seconds: 30));

      if (!mounted || gen != _generation) return;

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final replyLang = (data['language'] ?? _language).toString();
        final activities = (data['recommended_activities'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => ChatActivity.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        final botMsg = ChatMessage(
          role: 'assistant',
          content: (data['reply'] ?? '').toString(),
          timestamp: DateTime.now(),
          language: replyLang,
          activities: activities,
          followUpQuestion: data['follow_up_question']?.toString(),
        );
        setState(() {
          _messages.add(botMsg);
          _isSending = false;
        });
        _scrollToBottom();
        if (_voiceMode) {
          try {
            await _speak(botMsg.content, replyLang);
          } catch (_) {
            // The reply has arrived. Audio failure does not retry the message.
          }
        }
      } else {
        _handleFailure(gen, text, requestId, response.statusCode);
      }
    } catch (_) {
      if (!mounted || gen != _generation) return;
      _handleFailure(gen, text, requestId, 0);
    }
  }

  void _handleFailure(int gen, String text, String requestId, int status) {
    if (!mounted || gen != _generation) return;
    final retryable = status == 0 || status == 408 || status == 429 || status >= 500;
    setState(() {
      _isSending = false;
      _lastFailedText = retryable ? text : null;
      _lastFailedRequestId = retryable ? requestId : null;
      _error = switch (status) {
        0 => NurtureLanguage.t(
            'Could not reach the assistant. Check your connection and retry.',
            'معاون تک رسائی نہیں ہو سکی۔ اپنا کنکشن چیک کریں اور دوبارہ کوشش کریں۔',
          ),
        401 => NurtureLanguage.t('Please sign in again.', 'براہ کرم دوبارہ سائن ان کریں۔'),
        403 || 404 => NurtureLanguage.t(
            'This child profile is unavailable to this account.',
            'یہ پروفائل اس اکاؤنٹ کے لیے دستیاب نہیں ہے۔',
          ),
        _ when retryable => NurtureLanguage.t(
            'The assistant is temporarily unavailable. Please retry.',
            'معاون اس وقت دستیاب نہیں۔ براہ کرم دوبارہ کوشش کریں۔',
          ),
        _ => NurtureLanguage.t(
            'This message could not be accepted. Please enter it again.',
            'یہ پیغام قبول نہیں ہو سکا۔ براہ کرم اسے دوبارہ لکھیں۔',
          ),
      };
    });
  }

  void _retryLast() {
    final text = _lastFailedText;
    final id = _lastFailedRequestId;
    if (text == null || id == null) return;
    _sendMessage(text, id);
  }

  Future<void> _openLink(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            NurtureLanguage.t(
              'Could not open the link: $url',
              'لنک نہیں کھل سکا: $url',
            ),
          ),
        ),
      );
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent + 60,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  String _ageText(ChildProfile child) {
    final now = DateTime.now();
    var months = (now.year - child.dateOfBirth.year) * 12 +
        now.month -
        child.dateOfBirth.month;
    if (now.day < child.dateOfBirth.day) months--;
    if (months < 0) months = 0;
    final years = months ~/ 12;
    final rem = months % 12;
    if (_language == 'ur') {
      return '$years سال، $rem ماہ';
    }
    return '$years yr $rem mo';
  }

  @override
  Widget build(BuildContext context) {
    final isUrdu = _language == 'ur';
    final child = _child;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          NurtureLanguage.t('GrowSteps AI Assistant', 'GrowSteps AI Assistant'),
        ),
        actions: [
          IconButton(
            icon: Icon(
              _voiceMode ? Icons.volume_up : Icons.volume_off,
              color: _voiceMode ? AppTheme.primaryTeal : Colors.grey,
            ),
            tooltip: _voiceMode ? 'Voice Mode: ON' : 'Voice Mode: OFF (Silent)',
            onPressed: () {
              setState(() {
                _voiceMode = !_voiceMode;
                if (!_voiceMode && _isSpeaking) {
                  _tts.stop();
                  _isSpeaking = false;
                }
              });
            },
          ),
        ],
      ),
      body: Column(
        children: [
          if (_children.length > 1)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  const Icon(Icons.child_care, size: 20, color: AppTheme.primaryTeal),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButton<String>(
                      value: child?.id,
                      isExpanded: true,
                      underline: const SizedBox.shrink(),
                      items: _children
                          .map(
                            (c) => DropdownMenuItem<String>(
                              value: c.id,
                              child: Text(c.childName),
                            ),
                          )
                          .toList(),
                      onChanged: (id) {
                        for (final c in _children) {
                          if (c.id == id) {
                            _switchChild(c);
                            break;
                          }
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
          if (child != null)
            Container(
              width: double.infinity,
              color: AppTheme.primaryTeal.withValues(alpha: 0.08),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Text(
                NurtureLanguage.t(
                  '${child.childName} • ${_ageText(child)}',
                  '${child.childName} • ${_ageText(child)}',
                ),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppTheme.primaryTeal,
                ),
              ),
            ),
          Container(
            color: Colors.amber.shade50,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                const Icon(Icons.info_outline, size: 18, color: Colors.orange),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isUrdu
                        ? 'رہنمائی: یہ چیٹ بوٹ صرف آگاہی کے لیے ہے۔ یہ کوئی طبی تشخیص نہیں کرتا۔'
                        : 'Notice: Screening & awareness only. Not a substitute for clinical diagnosis.',
                    style: TextStyle(fontSize: 11, color: Colors.amber.shade900),
                  ),
                ),
              ],
            ),
          ),
          if (_error != null)
            Container(
              width: double.infinity,
              color: Colors.red.shade50,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  const Icon(Icons.error_outline, size: 18, color: Colors.red),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_error!, style: const TextStyle(fontSize: 12))),
                  if (_lastFailedText != null)
                    TextButton(onPressed: _retryLast, child: Text(NurtureLanguage.t('Retry', 'دوبارہ'))),
                ],
              ),
            ),
          Expanded(
            child: ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(16),
                    itemCount: _messages.length,
                    itemBuilder: (context, index) {
                      final msg = _messages[index];
                      final isUser = msg.role == 'user';
                      final isMsgUrdu = msg.language == 'ur';
                      return Align(
                        alignment:
                            isUser ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.of(context).size.width * 0.82,
                          ),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: isUser
                                ? AppTheme.primaryTeal
                                : msg.assessmentSummary
                                    ? AppTheme.mintSurface
                                    : Colors.grey.shade100,
                            borderRadius: BorderRadius.only(
                              topLeft: const Radius.circular(16),
                              topRight: const Radius.circular(16),
                              bottomLeft: Radius.circular(isUser ? 16 : 4),
                              bottomRight: Radius.circular(isUser ? 4 : 16),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.04),
                                blurRadius: 4,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: isUser
                                ? CrossAxisAlignment.end
                                : CrossAxisAlignment.start,
                            children: [
                              if (msg.assessmentSummary)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.assignment_turned_in_outlined,
                                          size: 16, color: AppTheme.primaryTeal),
                                      const SizedBox(width: 6),
                                      Text(
                                        NurtureLanguage.t(
                                          'Assessment Summary',
                                          'اسیسمنٹ کا خلاصہ',
                                        ),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12.5,
                                          color: AppTheme.primaryTeal,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              Directionality(
                                textDirection:
                                    isMsgUrdu ? TextDirection.rtl : TextDirection.ltr,
                                child: Text(
                                  msg.content,
                                  style: TextStyle(
                                    fontSize: 14,
                                    height: 1.4,
                                    color: isUser ? Colors.white : Colors.black87,
                                  ),
                                ),
                              ),
                              for (final activity in msg.activities) ...[
                                const SizedBox(height: 10),
                                _ActivityCard(
                                  activity: activity,
                                  onOpenLink: _openLink,
                                ),
                              ],
                              if (msg.followUpQuestion != null &&
                                  msg.followUpQuestion!.trim().isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Directionality(
                                  textDirection: isMsgUrdu
                                      ? TextDirection.rtl
                                      : TextDirection.ltr,
                                  child: Text(
                                    msg.followUpQuestion!,
                                    style: const TextStyle(
                                      fontStyle: FontStyle.italic,
                                      fontSize: 13,
                                      color: AppTheme.primaryTeal,
                                    ),
                                  ),
                                ),
                              ],
                              if (!isUser) ...[
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    InkWell(
                                      onTap: () =>
                                          _speak(msg.content, msg.language),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 4, vertical: 2),
                                        child: Icon(
                                          _isSpeaking
                                              ? Icons.stop
                                              : Icons.volume_up,
                                          size: 16,
                                          color: Colors.grey.shade600,
                                        ),
                                      ),
                                    ),
                                    Tooltip(
                                      message: NurtureLanguage.t(
                                        'Copy response',
                                        'جواب کاپی کریں',
                                      ),
                                      child: InkWell(
                                        key: const Key('copy-response'),
                                        onTap: () => _copyResponse(msg),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 4, vertical: 2),
                                          child: Icon(
                                            Icons.copy,
                                            size: 16,
                                            color: Colors.grey.shade600,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          if (_isSending)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    isUrdu ? 'اے آئی جواب تیار کر رہا ہے...' : 'AI is thinking...',
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
            ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: Colors.grey.shade200)),
            ),
            child: SafeArea(
              child: Row(
                children: [
                  IconButton(
                    icon: Icon(
                      _isListening ? Icons.mic : Icons.mic_none,
                      color: _isListening ? Colors.red : AppTheme.primaryTeal,
                    ),
                    tooltip: isUrdu ? 'آواز کے ذریعے بولیں' : 'Speak via microphone',
                    onPressed: _toggleListening,
                  ),
                  Expanded(
                    child: TextField(
                      controller: _textController,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                      decoration: InputDecoration(
                        hintText: isUrdu
                            ? 'سوال لکھیں یا مائیک دبائیں...'
                            : 'Ask a question or tap mic...',
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide(color: Colors.grey.shade300),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    icon: const Icon(Icons.send, color: AppTheme.primaryTeal),
                    onPressed: _isSending ? null : () => _sendMessage(),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({required this.activity, required this.onOpenLink});

  final ChatActivity activity;
  final Future<void> Function(String) onOpenLink;

  @override
  Widget build(BuildContext context) {
    final hasLink = activity.link != null && activity.link!.isNotEmpty;
    return Card(
      elevation: 1,
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.lightbulb_outline,
                    size: 18, color: AppTheme.primaryTeal),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    activity.title.isEmpty
                        ? NurtureLanguage.t('Home Activity', 'گھریلو سرگرمی')
                        : activity.title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                    ),
                  ),
                ),
              ],
            ),
            if (activity.purpose.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(activity.purpose, style: const TextStyle(fontSize: 12.5)),
            ],
            if (activity.domain != null || activity.durationMinutes != null) ...[
              const SizedBox(height: 4),
              Text(
                [
                  if (activity.domain != null) activity.domain!,
                  if (activity.durationMinutes != null)
                    '${activity.durationMinutes} min',
                ].join(' • '),
                style: const TextStyle(fontSize: 11.5, color: AppTheme.textMuted),
              ),
            ],
            if (activity.materials.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                '${NurtureLanguage.t('Materials', 'سامان')}: ${activity.materials.join(', ')}',
                style: const TextStyle(fontSize: 12),
              ),
            ],
            if (activity.instructions.isNotEmpty) ...[
              const SizedBox(height: 6),
              for (var i = 0; i < activity.instructions.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    '${i + 1}. ${activity.instructions[i]}',
                    style: const TextStyle(fontSize: 12, height: 1.3),
                  ),
                ),
            ],
            if (activity.safetyGuidance.isNotEmpty) ...[
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.shield_outlined,
                      size: 14, color: AppTheme.moderateColor),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      activity.safetyGuidance,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                ],
              ),
            ],
            if (hasLink) ...[
              const SizedBox(height: 8),
              InkWell(
                onTap: () => onOpenLink(activity.link!),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.open_in_new, size: 14, color: AppTheme.primaryTeal),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        NurtureLanguage.t('Approved reference', 'منظور شدہ حوالہ'),
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.primaryTeal,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
