import 'dart:ui';

import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

/// 人臉偵測數據
class FaceDetectionData {
  final List<Face> faces;
  final Size imageSize;
  final DateTime timestamp;

  FaceDetectionData({
    required this.faces,
    required this.imageSize,
    required this.timestamp,
  });
}