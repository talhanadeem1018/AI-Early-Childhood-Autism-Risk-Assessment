import 'package:camera/camera.dart';

class FrameObservationSample {
  const FrameObservationSample({
    required this.timestamp,
    required this.faceDetected,
    required this.isFrontFacing,
    required this.headYawAbsDeg,
    required this.headPitchAbsDeg,
    required this.lightingAdequate,
    this.smileProbability,
    this.eyesOpenProbability,
    this.landmarkCount = 0,
  });

  final DateTime timestamp;
  final bool faceDetected;
  final bool isFrontFacing;
  final double headYawAbsDeg;
  final double headPitchAbsDeg;
  final bool lightingAdequate;
  final double? smileProbability;
  final double? eyesOpenProbability;
  final int landmarkCount;
}

class ObservationEngineSummary {
  const ObservationEngineSummary({
    required this.framesProcessed,
    required this.faceDetectedFrames,
    required this.faceVisibilityRatio,
    required this.frontFacingRatio,
    required this.meanYawAbsDeg,
    required this.meanPitchAbsDeg,
    required this.meanSmileProbability,
    required this.meanEyesOpenProbability,
    required this.responseLatencySeconds,
    required this.attentionProxyScore,
    required this.engagementLevel,
    required this.lightingStatus,
    required this.summaryText,
  });

  final int framesProcessed;
  final int faceDetectedFrames;
  final double faceVisibilityRatio;
  final double frontFacingRatio;
  final double meanYawAbsDeg;
  final double meanPitchAbsDeg;
  final double meanSmileProbability;
  final double meanEyesOpenProbability;
  final double responseLatencySeconds;
  final double attentionProxyScore;
  final String engagementLevel;
  final String lightingStatus;
  final String summaryText;
}

/// Replaceable abstraction for the on-device computer vision engine.
abstract class ObservationEngine {
  Future<FrameObservationSample> processCameraImage(
    CameraImage image,
    CameraDescription camera,
  );

  ObservationEngineSummary summarizeSession({
    required List<FrameObservationSample> samples,
    required DateTime sessionStart,
    required String activityTitle,
  });

  Future<void> dispose();
}
