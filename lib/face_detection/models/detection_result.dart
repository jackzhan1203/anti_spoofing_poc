import 'dart:io';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

/// 人臉偵測結果模型
class DetectionResult {
  final File originalImage;
  final File? croppedFace;
  final Face face;
  final DateTime timestamp;

  DetectionResult({
    required this.originalImage,
    this.croppedFace,
    required this.face,
    required this.timestamp,
  });
}
