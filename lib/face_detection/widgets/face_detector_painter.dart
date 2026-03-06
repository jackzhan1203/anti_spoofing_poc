import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:camera/camera.dart';

/// 人臉追蹤框繪製器
class FaceDetectorPainter extends CustomPainter {
  final List<Face> faces;
  final Size imageSize;
  final Size widgetSize;
  final InputImageRotation rotation;
  final CameraLensDirection lensDirection;

  FaceDetectorPainter({
    required this.faces,
    required this.imageSize,
    required this.widgetSize,
    required this.rotation,
    required this.lensDirection,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final Paint borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..color = Colors.green;

    for (final Face face in faces) {
      // 轉換座標
      final rect = _scaleRect(
        rect: face.boundingBox,
        imageSize: imageSize,
        widgetSize: widgetSize,
        rotation: rotation,
      );

      // 繪製圓角邊框
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(12)),
        borderPaint,
      );
    }
  }

  /// 縮放並轉換矩形座標
  Rect _scaleRect({
    required Rect rect,
    required Size imageSize,
    required Size widgetSize,
    required InputImageRotation rotation,
  }) {
    // 計算 BoxFit.cover 的縮放比例（取較大的比例，確保填滿）
    final double scaleX = widgetSize.width / imageSize.width;
    final double scaleY = widgetSize.height / imageSize.height;
    final double scale = scaleX > scaleY ? scaleX : scaleY;

    // 計算縮放後的相機尺寸
    final double scaledWidth = imageSize.width * scale;
    final double scaledHeight = imageSize.height * scale;

    // 計算相機在容器中的偏移（居中對齊）
    final double offsetX = (scaledWidth - widgetSize.width) / 2;
    final double offsetY = (scaledHeight - widgetSize.height) / 2;

    // 判斷是否需要水平翻轉
    // Android: 前置鏡頭需要翻轉（ML Kit 返回的是鏡像座標）
    // iOS: 前置鏡頭不需要翻轉（ML Kit 已經處理過座標）
    final bool needsHorizontalFlip =
        Platform.isAndroid && lensDirection == CameraLensDirection.front;

    // 轉換座標
    if (needsHorizontalFlip) {
      // Android 前置鏡頭：進行水平翻轉
      return Rect.fromLTRB(
        (imageSize.width - rect.right) * scale - offsetX,
        rect.top * scale - offsetY,
        (imageSize.width - rect.left) * scale - offsetX,
        rect.bottom * scale - offsetY,
      );
    } else {
      // iOS 或後置鏡頭：不翻轉
      return Rect.fromLTRB(
        rect.left * scale - offsetX,
        rect.top * scale - offsetY,
        rect.right * scale - offsetX,
        rect.bottom * scale - offsetY,
      );
    }
  }

  @override
  bool shouldRepaint(FaceDetectorPainter oldDelegate) {
    return oldDelegate.faces != faces;
  }
}
