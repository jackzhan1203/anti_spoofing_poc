import 'package:flutter/material.dart';

class FaceOverlayPainter extends CustomPainter {
  final Color borderColor;
  final double borderWidth;
  final Color overlayColor;
  final double borderRadius;
  final double borderLength;
  final double cutOutSize;

  FaceOverlayPainter({
    required this.borderColor,
    required this.borderWidth,
    required this.overlayColor,
    required this.borderRadius,
    required this.borderLength,
    required this.cutOutSize,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width;
    final height = size.height;

    final cutOutRect = Rect.fromCenter(
      center: Offset(width / 2, height / 2),
      width: cutOutSize,
      height: cutOutSize,
    );

    // 創建遮罩路徑（挖空中間）
    final outerPath = Path()..addRect(Rect.fromLTWH(0, 0, width, height));
    final innerPath = Path()
      ..addRRect(
        RRect.fromRectAndRadius(cutOutRect, Radius.circular(borderRadius)),
      );

    final overlayPath = Path.combine(
      PathOperation.difference,
      outerPath,
      innerPath,
    );

    // 繪製半透明背景（挖空中間）
    final backgroundPaint = Paint()
      ..color = overlayColor
      ..style = PaintingStyle.fill;
    canvas.drawPath(overlayPath, backgroundPaint);

    // 繪製邊框
    final borderPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = borderWidth
      ..strokeCap = StrokeCap.round;

    // 繪製四個角的邊框線條（只顯示角落部分）
    _drawCornerBorders(canvas, cutOutRect, borderPaint);
  }

  void _drawCornerBorders(Canvas canvas, Rect cutOutRect, Paint borderPaint) {
    // Top Left Corner
    Path topLeftPath = Path()
      ..moveTo(cutOutRect.left, cutOutRect.top + borderLength)
      ..lineTo(cutOutRect.left, cutOutRect.top + borderRadius)
      ..arcToPoint(
        Offset(cutOutRect.left + borderRadius, cutOutRect.top),
        radius: Radius.circular(borderRadius),
      )
      ..lineTo(cutOutRect.left + borderLength, cutOutRect.top);

    // Top Right Corner
    Path topRightPath = Path()
      ..moveTo(cutOutRect.right - borderLength, cutOutRect.top)
      ..lineTo(cutOutRect.right - borderRadius, cutOutRect.top)
      ..arcToPoint(
        Offset(cutOutRect.right, cutOutRect.top + borderRadius),
        radius: Radius.circular(borderRadius),
      )
      ..lineTo(cutOutRect.right, cutOutRect.top + borderLength);

    // Bottom Left Corner - 修正圓弧方向
    Path bottomLeftPath = Path()
      ..moveTo(cutOutRect.left, cutOutRect.bottom - borderLength)
      ..lineTo(cutOutRect.left, cutOutRect.bottom - borderRadius)
      ..arcToPoint(
        Offset(cutOutRect.left + borderRadius, cutOutRect.bottom),
        radius: Radius.circular(borderRadius),
        clockwise: false, // 修正：逆時針繪製
      )
      ..lineTo(cutOutRect.left + borderLength, cutOutRect.bottom);

    // Bottom Right Corner - 修正圓弧方向
    Path bottomRightPath = Path()
      ..moveTo(cutOutRect.right - borderLength, cutOutRect.bottom)
      ..lineTo(cutOutRect.right - borderRadius, cutOutRect.bottom)
      ..arcToPoint(
        Offset(cutOutRect.right, cutOutRect.bottom - borderRadius),
        radius: Radius.circular(borderRadius),
        clockwise: false, // 修正：逆時針繪製
      )
      ..lineTo(cutOutRect.right, cutOutRect.bottom - borderLength);

    // 繪製四個角
    canvas.drawPath(topLeftPath, borderPaint);
    canvas.drawPath(topRightPath, borderPaint);
    canvas.drawPath(bottomLeftPath, borderPaint);
    canvas.drawPath(bottomRightPath, borderPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}