import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/disclaimers.dart';
import '../../core/services/ml_kit_observation_engine.dart';
import '../../core/services/observation_engine.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_shell.dart';
import '../../models/child_profile.dart';
import '../../models/observation_model.dart';
import '../../providers/app_state_provider.dart';
import 'observation_result_screen.dart';

class LiveCameraObservationScreen extends StatefulWidget {
  const LiveCameraObservationScreen({
    super.key,
    required this.child,
    required this.activity,
    this.state,
  });

  final ChildProfile child;
  final GuidedCameraActivity activity;
  final AppStateProvider? state;

  @override
  State<LiveCameraObservationScreen> createState() =>
      _LiveCameraObservationScreenState();
}

class _LiveCameraObservationScreenState
    extends State<LiveCameraObservationScreen> with WidgetsBindingObserver {
  static const int _maxSeconds = 300; // SRDS FR/NFR-P05 hard cap
  static const _uuid = Uuid();

  late final ObservationEngine _engine;
  CameraController? _cameraController;
  CameraDescription? _frontCamera;

  final List<FrameObservationSample> _samples = [];
  DateTime? _sessionStart;
  Timer? _timer;

  bool _initializing = true;
  bool _permissionGranted = false;
  bool _isObserving = false;
  bool _isPaused = false;
  bool _isSaving = false;
  bool _processingFrame = false;
  DateTime _lastInfer = DateTime.fromMillisecondsSinceEpoch(0);
  int _elapsedSeconds = 0;

  bool _liveFaceVisible = false;
  bool _liveLightingOk = true;
  bool _liveFrontFacing = false;
  double? _liveSmileProb;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _engine = MlKitObservationEngine();
    _requestPermissionAndInit();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _stopStreamSafely();
    _cameraController?.dispose();
    _samples.clear(); // Privacy: clear in-memory observation samples
    _engine.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      if (_isObserving && !_isPaused) {
        _pauseObservation('Observation paused because the app moved to background.');
      }
    }
  }

  Future<void> _requestPermissionAndInit() async {
    setState(() {
      _initializing = true;
      _errorMessage = null;
    });

    final status = await Permission.camera.status;
    if (!status.isGranted) {
      if (!mounted) return;
      final agreed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: const Text('Camera Privacy & Permission'),
          content: const Text(
            'NurtureSteps uses the front camera only to analyze face visibility, '
            'head orientation, and expression indicators on your device with Google ML Kit.\n\n'
            '• Raw video and frames are NEVER uploaded or saved.\n'
            '• Temporary buffers are cleared immediately after the session.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Allow Front Camera'),
            ),
          ],
        ),
      );
      if (agreed != true) {
        if (mounted) Navigator.pop(context);
        return;
      }
      final req = await Permission.camera.request();
      if (!req.isGranted) {
        if (!mounted) return;
        setState(() {
          _initializing = false;
          _permissionGranted = false;
          _errorMessage =
              'Camera permission is required to run guided on-device observations.';
        });
        return;
      }
    }

    _permissionGranted = true;
    await _initFrontCamera();
  }

  Future<void> _initFrontCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw Exception('No camera found on this device.');
      }
      _frontCamera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );

      final controller = CameraController(
        _frontCamera!,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.nv21,
      );
      _cameraController = controller;
      await controller.initialize();
      await _startFrameStream();

      if (!mounted) return;
      setState(() => _initializing = false);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _errorMessage = 'Camera could not start safely: $err';
      });
    }
  }

  Future<void> _startFrameStream() async {
    final controller = _cameraController;
    final cam = _frontCamera;
    if (controller == null || cam == null || !controller.value.isInitialized) {
      return;
    }
    if (controller.value.isStreamingImages) return;

    await controller.startImageStream((CameraImage image) async {
      // Throttle inference to ~15 FPS (every 65ms) while discarding all frames immediately
      final now = DateTime.now();
      if (_processingFrame ||
          now.difference(_lastInfer).inMilliseconds < 65) {
        return;
      }
      _processingFrame = true;
      _lastInfer = now;

      try {
        final sample = await _engine.processCameraImage(image, cam);
        if (!mounted) return;
        setState(() {
          _liveFaceVisible = sample.faceDetected;
          _liveLightingOk = sample.lightingAdequate;
          _liveFrontFacing = sample.isFrontFacing;
          _liveSmileProb = sample.smileProbability;
        });
        if (_isObserving && !_isPaused) {
          _samples.add(sample);
        }
      } catch (_) {
        // Keep stream resilient against transient frame errors
      } finally {
        _processingFrame = false;
      }
    });
  }

  Future<void> _stopStreamSafely() async {
    final controller = _cameraController;
    if (controller != null &&
        controller.value.isInitialized &&
        controller.value.isStreamingImages) {
      try {
        await controller.stopImageStream();
      } catch (_) {}
    }
  }

  void _startObservation() {
    if (!_liveFaceVisible || !_liveLightingOk) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Position your child’s face in good lighting until the ready indicator turns green.',
          ),
        ),
      );
      return;
    }
    _samples.clear();
    _sessionStart = DateTime.now();
    _elapsedSeconds = 0;
    setState(() {
      _isObserving = true;
      _isPaused = false;
    });
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      if (_isPaused) return;
      setState(() => _elapsedSeconds++);
      if (_elapsedSeconds >= _maxSeconds) {
        _finishAndSave();
      }
    });
  }

  void _pauseObservation([String? reason]) {
    setState(() => _isPaused = true);
    if (reason != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(reason)));
    }
  }

  void _resumeObservation() {
    setState(() => _isPaused = false);
  }

  void _retryObservation() {
    _timer?.cancel();
    _samples.clear();
    setState(() {
      _isObserving = false;
      _isPaused = false;
      _elapsedSeconds = 0;
    });
  }

  Future<void> _cancelObservation() async {
    _timer?.cancel();
    _samples.clear(); // Discard all metrics when cancelled (UC-05 A4)
    await _stopStreamSafely();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _finishAndSave() async {
    if (_isSaving) return;
    _timer?.cancel();
    setState(() {
      _isObserving = false;
      _isSaving = true;
    });

    await _stopStreamSafely();

    final summary = _engine.summarizeSession(
      samples: List<FrameObservationSample>.from(_samples),
      sessionStart: _sessionStart ?? DateTime.now(),
      activityTitle: widget.activity.title,
    );
    _samples.clear(); // Clear all frame-level buffers immediately

    final duration = _elapsedSeconds.clamp(1, _maxSeconds);
    final record = ObservationSessionRecord(
      id: _uuid.v4(),
      childId: widget.child.id,
      activityCode: widget.activity.activityCode,
      activityTitle: widget.activity.title,
      durationSeconds: duration,
      framesProcessed: summary.framesProcessed,
      faceDetectedFrames: summary.faceDetectedFrames,
      faceVisibilityRatio: summary.faceVisibilityRatio,
      attentionProxyScore: summary.attentionProxyScore,
      engagementLevel: summary.engagementLevel,
      lightingStatus: summary.lightingStatus,
      summaryText: summary.summaryText,
      disclaimer: Disclaimers.observation,
      recordedAt: DateTime.now(),
      metrics: [
        ObservationMetricItem(
          metricName: 'face_visibility_ratio',
          metricValue: summary.faceVisibilityRatio,
          unit: 'percent',
        ),
        ObservationMetricItem(
          metricName: 'front_facing_orientation_ratio',
          metricValue: summary.frontFacingRatio,
          unit: 'percent',
        ),
        ObservationMetricItem(
          metricName: 'mean_head_yaw_abs_deg',
          metricValue: summary.meanYawAbsDeg,
          unit: 'degrees',
        ),
        ObservationMetricItem(
          metricName: 'mean_head_pitch_abs_deg',
          metricValue: summary.meanPitchAbsDeg,
          unit: 'degrees',
        ),
        ObservationMetricItem(
          metricName: 'mean_smile_probability',
          metricValue: summary.meanSmileProbability,
          unit: 'ratio',
        ),
        ObservationMetricItem(
          metricName: 'mean_eyes_open_probability',
          metricValue: summary.meanEyesOpenProbability,
          unit: 'ratio',
        ),
        ObservationMetricItem(
          metricName: 'response_latency_seconds',
          metricValue: summary.responseLatencySeconds,
          unit: 'seconds',
        ),
      ],
    );

    final provider = widget.state ?? AppStateProvider.instance;
    final saved = await provider.saveObservationSession(record);

    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => ObservationResultScreen(
          child: widget.child,
          session: saved,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ready = _liveFaceVisible && _liveLightingOk;
    final mins = (_elapsedSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (_elapsedSeconds % 60).toString().padLeft(2, '0');

    return AppShellScaffold(
      title: widget.activity.title,
      body: _initializing
          ? const Center(child: CircularProgressIndicator())
          : !_permissionGranted || _errorMessage != null
              ? EmptyStateWidget(
                  icon: Icons.videocam_off_rounded,
                  title: 'Camera Unavailable',
                  message: _errorMessage ?? 'Unable to open front camera.',
                  actionLabel: 'Retry Camera',
                  onAction: _requestPermissionAndInit,
                )
              : Column(
                  children: [
                    // Readiness & Timer Bar
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      color: ready ? AppTheme.mintSurface : const Color(0xFFFFF4E3),
                      child: Row(
                        children: [
                          Icon(
                            ready
                                ? Icons.check_circle_rounded
                                : Icons.wb_sunny_outlined,
                            color: ready
                                ? AppTheme.lowColor
                                : AppTheme.moderateColor,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              !_liveLightingOk
                                  ? 'Lighting is dim. Move closer to soft room light.'
                                  : (!_liveFaceVisible
                                      ? 'Face not detected. Center your child’s face.'
                                      : (_liveFrontFacing
                                          ? 'Face & lighting ready (front-facing)'
                                          : 'Face detected (head turned)')),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                          Text(
                            '$mins:$secs / 05:00',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: AppTheme.deepTeal,
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Live Front Camera Preview
                    Expanded(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (_cameraController != null &&
                              _cameraController!.value.isInitialized)
                            CameraPreview(_cameraController!),
                          Positioned(
                            left: 12,
                            right: 12,
                            bottom: 12,
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.62),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'On-Device Only • Smile indicator: ${_liveSmileProb != null ? '${(_liveSmileProb! * 100).toStringAsFixed(0)}%' : '--'}',
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    widget.activity.instructions.first,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Controls
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        alignment: WrapAlignment.center,
                        children: [
                          if (!_isObserving)
                            FilledButton.icon(
                              onPressed: _isSaving ? null : _startObservation,
                              icon: const Icon(Icons.play_arrow_rounded),
                              label: const Text('Start Activity'),
                            )
                          else ...[
                            OutlinedButton.icon(
                              onPressed: _isPaused
                                  ? _resumeObservation
                                  : () => _pauseObservation(),
                              icon: Icon(
                                _isPaused
                                    ? Icons.play_arrow_rounded
                                    : Icons.pause_rounded,
                              ),
                              label: Text(_isPaused ? 'Resume' : 'Pause'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _retryObservation,
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Retry'),
                            ),
                            FilledButton.icon(
                              onPressed: _isSaving ? null : _finishAndSave,
                              icon: const Icon(Icons.stop_circle_outlined),
                              label: const Text('Finish & Review'),
                            ),
                          ],
                          TextButton(
                            onPressed: _isSaving ? null : _cancelObservation,
                            child: const Text(
                              'Cancel',
                              style: TextStyle(color: AppTheme.highColor),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }
}
