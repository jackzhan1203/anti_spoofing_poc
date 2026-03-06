import 'package:anti_spoofing_poc/face_detection/widgets/face_detection_widget.dart';
import 'package:flutter/material.dart';


class TestPage extends StatelessWidget {
  TestPage({super.key});
  final FaceDetectionController faceDetectionController =
      FaceDetectionController();
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('測試頁面')),
      body: FaceDetectionWidget(
        autoCapture: false,
        controller: faceDetectionController,
        onDetect: (face) {}),
    );
  }
}
