import 'dart:io';
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

import 'observation_engine.dart';

/// On-device Google ML Kit Face Detection engine.
///
/// Processes camera frames strictly in memory and immediately discards raw
/// buffers. Measures observable face visibility, head orientation, landmarks,
/// and available expression probabilities (never claims clinical eye contact
/// or autism diagnosis).
class MlKitObservationEngine implements ObservationEngine {
  MlKitObservationEngine()
      : _detector = FaceDetector(
          options: FaceDetectorOptions(
            enableClassification: true,
            enableLandmarks: true,
            enableTracking: true,
            performanceMode: FaceDetectorMode.fast,
            minFaceSize: 0.18,
          ),
        );

  final FaceDetector _detector;
  bool _disposed = false;

  @override
  Future<FrameObservationSample> processCameraImage(
    CameraImage image,
    CameraDescription camera,
  ) async {
    final lightingAdequate = _estimateLightingAdequate(image);
    if (_disposed) {
      return FrameObservationSample(
        timestamp: DateTime.now(),
        faceDetected: false,
        isFrontFacing: false,
        headYawAbsDeg: 0,
        headPitchAbsDeg: 0,
        lightingAdequate: lightingAdequate,
      );
    }

    final inputImage = _toInputImage(image, camera);
    if (inputImage == null) {
      return FrameObservationSample(
        timestamp: DateTime.now(),
        faceDetected: false,
        isFrontFacing: false,
        headYawAbsDeg: 0,
        headPitchAbsDeg: 0,
        lightingAdequate: lightingAdequate,
      );
    }

    final faces = await _detector.processImage(inputImage);
    if (faces.isEmpty) {
      return FrameObservationSample(
        timestamp: DateTime.now(),
        faceDetected: false,
        isFrontFacing: false,
        headYawAbsDeg: 0,
        headPitchAbsDeg: 0,
        lightingAdequate: lightingAdequate,
      );
    }

    // Track largest detected face in view
    faces.sort(
      (a, b) => (b.boundingBox.width * b.boundingBox.height)
          .compareTo(a.boundingBox.width * a.boundingBox.height),
    );
    final face = faces.first;
    final yaw = (face.headEulerAngleY ?? 0).abs();
    final pitch = (face.headEulerAngleX ?? 0).abs();
    final isFrontFacing = yaw <= 20.0 && pitch <= 20.0;

    final leftEye = face.leftEyeOpenProbability;
    final rightEye = face.rightEyeOpenProbability;
    double? eyesOpen;
    if (leftEye != null && rightEye != null) {
      eyesOpen = (leftEye + rightEye) / 2.0;
    }

    final landmarkCount =
        face.landmarks.values.where((element) => element != null).length;

    return FrameObservationSample(
      timestamp: DateTime.now(),
      faceDetected: true,
      isFrontFacing: isFrontFacing,
      headYawAbsDeg: yaw,
      headPitchAbsDeg: pitch,
      lightingAdequate: lightingAdequate,
      smileProbability: face.smilingProbability,
      eyesOpenProbability: eyesOpen,
      landmarkCount: landmarkCount,
    );
  }

  /// Samples average Y-plane luma (YUV420 / NV21) to detect overly dark frames.
  bool _estimateLightingAdequate(CameraImage image) {
    if (image.planes.isEmpty) return true;
    final bytes = image.planes.first.bytes;
    if (bytes.isEmpty) return true;
    final step = (bytes.length ~/ 200).clamp(1, bytes.length);
    var sum = 0;
    var count = 0;
    for (var i = 0; i < bytes.length; i += step) {
      sum += bytes[i];
      count++;
    }
    final avgLuma = count == 0 ? 128.0 : sum / count;
    return avgLuma >= 38.0;
  }

  InputImage? _toInputImage(CameraImage image, CameraDescription camera) {
    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    if (format == null) return null;
    if (Platform.isAndroid &&
        format != InputImageFormat.nv21 &&
        format != InputImageFormat.yuv_420_888) {
      return null;
    }

    final rotation =
        InputImageRotationValue.fromRawValue(camera.sensorOrientation) ??
            InputImageRotation.rotation0deg;

    final WriteBuffer allBytes = WriteBuffer();
    for (final plane in image.planes) {
      allBytes.putUint8List(plane.bytes);
    }
    final bytes = allBytes.done().buffer.asUint8List();

    return InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: Platform.isAndroid ? InputImageFormat.nv21 : format,
        bytesPerRow: image.planes.first.bytesPerRow,
      ),
    );
  }

  @override
  ObservationEngineSummary summarizeSession({
    required List<FrameObservationSample> samples,
    required DateTime sessionStart,
    required String activityTitle,
  }) {
    final total = samples.length;
    if (total == 0) {
      return const ObservationEngineSummary(
        framesProcessed: 0,
        faceDetectedFrames: 0,
        faceVisibilityRatio: 0,
        frontFacingRatio: 0,
        meanYawAbsDeg: 0,
        meanPitchAbsDeg: 0,
        meanSmileProbability: 0,
        meanEyesOpenProbability: 0,
        responseLatencySeconds: 0,
        attentionProxyScore: 0,
        engagementLevel: 'inconclusive',
        lightingStatus: 'insufficient_frames',
        summaryText:
            'No frames were analyzed. Please check camera lighting and position.',
      );
    }

    final detected = samples.where((s) => s.faceDetected).toList();
    final detectedCount = detected.length;
    final visibilityRatio = (detectedCount / total) * 100.0;

    final adequateLightCount = samples.where((s) => s.lightingAdequate).length;
    final lightingStatus =
        (adequateLightCount / total) >= 0.7 ? 'adequate' : 'low_lighting';

    if (detectedCount == 0) {
      return ObservationEngineSummary(
        framesProcessed: total,
        faceDetectedFrames: 0,
        faceVisibilityRatio: 0,
        frontFacingRatio: 0,
        meanYawAbsDeg: 0,
        meanPitchAbsDeg: 0,
        meanSmileProbability: 0,
        meanEyesOpenProbability: 0,
        responseLatencySeconds: 0,
        attentionProxyScore: 0,
        engagementLevel: 'inconclusive',
        lightingStatus: lightingStatus,
        summaryText:
            'No face was clearly detected during "$activityTitle". Try brighter front lighting and keep your child within the frame.',
      );
    }

    final frontCount = detected.where((s) => s.isFrontFacing).length;
    final frontRatio = (frontCount / detectedCount) * 100.0;
    final meanYaw =
        detected.fold<double>(0, (s, e) => s + e.headYawAbsDeg) / detectedCount;
    final meanPitch =
        detected.fold<double>(0, (s, e) => s + e.headPitchAbsDeg) /
            detectedCount;

    final smileSamples =
        detected.where((s) => s.smileProbability != null).toList();
    final meanSmile = smileSamples.isEmpty
        ? 0.0
        : smileSamples.fold<double>(0, (s, e) => s + e.smileProbability!) /
            smileSamples.length;

    final eyeSamples =
        detected.where((s) => s.eyesOpenProbability != null).toList();
    final meanEyes = eyeSamples.isEmpty
        ? 0.75
        : eyeSamples.fold<double>(0, (s, e) => s + e.eyesOpenProbability!) /
            eyeSamples.length;

    final firstFront = detected.cast<FrameObservationSample?>().firstWhere(
          (s) => s!.isFrontFacing,
          orElse: () => null,
        );
    final latency = firstFront == null
        ? 0.0
        : firstFront.timestamp.difference(sessionStart).inMilliseconds / 1000.0;

    final proxy = (visibilityRatio * 0.45 +
            frontRatio * 0.40 +
            (meanEyes * 100.0) * 0.15)
        .clamp(0.0, 100.0);

    final String engagement;
    if (visibilityRatio < 20.0) {
      engagement = 'inconclusive';
    } else if (proxy >= 70.0) {
      engagement = 'high';
    } else if (proxy >= 45.0) {
      engagement = 'moderate';
    } else {
      engagement = 'limited';
    }

    final summaryText =
        'During "$activityTitle", face visibility was ${visibilityRatio.toStringAsFixed(0)}% '
        'and front-facing head orientation was ${frontRatio.toStringAsFixed(0)}%, yielding a '
        '$engagement engagement indicator (${proxy.toStringAsFixed(0)}%).';

    return ObservationEngineSummary(
      framesProcessed: total,
      faceDetectedFrames: detectedCount,
      faceVisibilityRatio: double.parse(visibilityRatio.toStringAsFixed(2)),
      frontFacingRatio: double.parse(frontRatio.toStringAsFixed(2)),
      meanYawAbsDeg: double.parse(meanYaw.toStringAsFixed(2)),
      meanPitchAbsDeg: double.parse(meanPitch.toStringAsFixed(2)),
      meanSmileProbability: double.parse(meanSmile.toStringAsFixed(3)),
      meanEyesOpenProbability: double.parse(meanEyes.toStringAsFixed(3)),
      responseLatencySeconds: double.parse(latency.toStringAsFixed(2)),
      attentionProxyScore: double.parse(proxy.toStringAsFixed(2)),
      engagementLevel: engagement,
      lightingStatus: lightingStatus,
      summaryText: summaryText,
    );
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    await _detector.close();
  }
}
