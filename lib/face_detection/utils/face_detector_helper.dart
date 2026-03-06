import 'dart:io';
import 'dart:ui' as ui;
import 'dart:ui';
import 'package:anti_spoofing_poc/face_anti_detector.dart' as anti;
import 'package:anti_spoofing_poc/face_detection/utils/native_image_processor.dart';
import 'package:camera/camera.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:flutter/foundation.dart';

/// 人臉偵測輔助類
class FaceDetectorHelper {
  FaceDetector? _faceDetector;
  anti.FaceLivenessDetector? _faceLivenessDetector;
  bool _isProcessing = false;

  /// 是否正在處理中
  bool get isProcessing => _isProcessing;

  /// 初始化人臉偵測器
  Future<void> initialize() async {
    try {
      final options = FaceDetectorOptions(
        enableContours: false,
        enableClassification: false,
        enableTracking: false,
        minFaceSize: 0.15, // 最小人臉大小
        performanceMode: FaceDetectorMode.fast,
      );
      _faceDetector = FaceDetector(options: options);
      _faceLivenessDetector = anti.FaceLivenessDetector();
      await _faceLivenessDetector?.initialize();
  
    } catch (e) {
      throw Exception('人臉偵測器初始化失敗: $e');
    }
  }

  /// 從相機圖像偵測人臉
  Future<List<Face>> detectFromCameraImage(
    CameraImage cameraImage,
    CameraDescription camera,
  ) async {
    if (_faceDetector == null) {
      throw Exception('人臉偵測器尚未初始化');
    }
    if (_isProcessing) {
      return [];
    }

    _isProcessing = true;

    try {
      final inputImage = _inputImageFromCameraImage(cameraImage, camera);
      if (inputImage == null) {
        return [];
      }

      final faces = await _faceDetector!.processImage(inputImage);
      if (faces.isNotEmpty) {
        final face = faces.first;

        // 依平台取得 imageBytes 與格式
        final anti.ImageFormat imageFormat;
        if (Platform.isAndroid) {
          imageFormat = anti.ImageFormat.nv21;
        } else {
          // iOS：BGRA8888，直接取第一個 plan
          imageFormat = anti.ImageFormat.bgra8888;
        }

        final result = await _faceLivenessDetector?.detect(
          imageBytes: cameraImage.planes[0].bytes,
          format: imageFormat,
          width: cameraImage.width,
          height: cameraImage.height,
          orientation: anti.ImageOrientation.rotation90,
          faceRect: anti.FaceRect(
            left: face.boundingBox.left.toInt(),
            top: face.boundingBox.top.toInt(),
            right: face.boundingBox.right.toInt(),
            bottom: face.boundingBox.bottom.toInt(),
          ),
        );
        debugPrint('活體檢測結果: $result');
        if (result != null && !result.isReal) {
          debugPrint('偵測到非活體，忽略此人臉');
          return [];
        }
      }
      return faces;
    } catch (e) {
      debugPrint('人臉偵測錯誤: $e');
      return [];
    } finally {
      _isProcessing = false;
    }
  }

  static Uint8List convertBGRA8888ToNV21(CameraImage image) {
    final int width = image.width;
    final int height = image.height;
    final Uint8List src = image.planes[0].bytes;
    final int stride = image.planes[0].bytesPerRow; // 通常 = width * 4

    final Uint8List nv21 = Uint8List(width * height * 3 ~/ 2);

    // ---- Y 平面 ----
    int yOffset = 0;
    for (int row = 0; row < height; row++) {
      for (int col = 0; col < width; col++) {
        final int px = row * stride + col * 4;
        final int b = src[px];
        final int g = src[px + 1];
        final int r = src[px + 2];
        // A (src[px + 3]) 忽略
        nv21[yOffset++] = (0.299 * r + 0.587 * g + 0.114 * b).round().clamp(
          0,
          255,
        );
      }
    }

    // ---- UV 平面（NV21：V U 交錯，每 2x2 像素取一個 UV 值）----
    int uvOffset = width * height;
    for (int row = 0; row < height; row += 2) {
      for (int col = 0; col < width; col += 2) {
        final int px = row * stride + col * 4;
        final int b = src[px];
        final int g = src[px + 1];
        final int r = src[px + 2];
        final int v = (-0.147 * r - 0.289 * g + 0.436 * b + 128).round().clamp(
          0,
          255,
        );
        final int u = (0.615 * r - 0.515 * g - 0.100 * b + 128).round().clamp(
          0,
          255,
        );
        nv21[uvOffset++] = v; // NV21：V 先
        nv21[uvOffset++] = u; // NV21：U 後
      }
    }

    return nv21;
  }

  static Uint8List _convertNV21Direct(CameraImage image, {bool debug = true}) {
    final int width = image.width;
    final int height = image.height;
    final Uint8List src = image.planes[0].bytes;
    final int stride = image.planes[0].bytesPerRow;

    final Uint8List yuvBytes = Uint8List(width * height * 3 ~/ 2);
    int offset = 0;

    // 拆解 Y 平面（每行去除填充，只取有效的 width 個 bytes）
    for (int row = 0; row < height; row++) {
      final int rowStart = row * stride;
      yuvBytes.setRange(offset, offset + width, src, rowStart);
      offset += width;
    }

    // 拆解 UV 平面（緊接在 Y 之後，height * stride 的位置開始）
    // NV21 格式：V U V U... / NV12 格式：U V U V...
    final int uvStart = height * stride;
    final int uvHeight = height ~/ 2;
    for (int row = 0; row < uvHeight; row++) {
      final int rowStart = uvStart + row * stride;
      yuvBytes.setRange(offset, offset + width, src, rowStart);
      offset += width;
    }

    return yuvBytes;
  }

  /// 從檔案偵測人臉
  Future<List<Face>> detectFromFile(File imageFile) async {
    try {
      if (_faceDetector == null) {
        throw Exception('人臉偵測器尚未初始化');
      }
      final inputImage = InputImage.fromFilePath(imageFile.path);
      final faces = await _faceDetector!.processImage(inputImage);
      return faces;
    } catch (e) {
      throw Exception('從檔案偵測人臉失敗: $e');
    }
  }

  /// 裁切人臉區域
  Future<File?> cropFace(File imageFile, Face face) async {
    //return imageFile;
    try {
      final boundingBox = face.boundingBox;
      final padding = 0.2;
      final left = (boundingBox.left - boundingBox.width * padding).toDouble();
      final top = (boundingBox.top - boundingBox.height * padding).toDouble();
      final width = (boundingBox.width * (1 + padding * 2)).toDouble();
      final height = (boundingBox.height * (1 + padding * 2)).toDouble();

      final croppedFile = await NativeImageProcessor.cropImage(
        imagePath: imageFile.path,
        left: left,
        top: top,
        width: width,
        height: height,
        quality: 85,
      );

      return croppedFile;
    } catch (e) {
      debugPrint('裁切人臉失敗: $e');
      return null;
    }
  }

  /// 判斷人臉是否在指定區域內
  bool isFaceInBox(Face face, ui.Size imageSize, ui.Rect targetBox) {
    final boundingBox = face.boundingBox;
    final faceCenterX = boundingBox.left + boundingBox.width / 2;
    final faceCenterY = boundingBox.top + boundingBox.height / 2;

    return targetBox.contains(ui.Offset(faceCenterX, faceCenterY));
  }

  /// 轉換相機圖像為 InputImage
  InputImage? _inputImageFromCameraImage(
    CameraImage cameraImage,
    CameraDescription camera,
  ) {
    try {
      final sensorOrientation = camera.sensorOrientation;
      InputImageRotation? rotation;

      if (Platform.isIOS) {
        rotation = InputImageRotationValue.fromRawValue(sensorOrientation);
      } else if (Platform.isAndroid) {
        // var rotationCompensation = sensorOrientation;
        // if (camera.lensDirection == CameraLensDirection.front) {
        //   rotationCompensation = (sensorOrientation + 90) % 360;
        // } else {
        //   rotationCompensation = (sensorOrientation - 90 + 360) % 360;
        // }
        // rotation = InputImageRotationValue.fromRawValue(rotationCompensation);
        rotation = _rotationIntToImageRotation(sensorOrientation);
      }

      if (rotation == null) return null;

      final format = InputImageFormatValue.fromRawValue(cameraImage.format.raw);
      if (format == null) return null;
      final plane = cameraImage.planes.first;
      final inputImage = InputImage.fromBytes(
        bytes: plane.bytes,
        metadata: InputImageMetadata(
          size: Size(
            cameraImage.width.toDouble(),
            cameraImage.height.toDouble(),
          ),
          rotation: rotation,
          format: format,
          bytesPerRow: plane.bytesPerRow,
        ),
      );

      return inputImage;
    } catch (e) {
      debugPrint('轉換相機圖像失敗: $e');
      return null;
    }
  }

  anti.ImageOrientation _sensorOrientationToAntiOrientation(int sensorOrientation) {
    switch (sensorOrientation) {
      case 90:
        return anti.ImageOrientation.rotation90;
      case 180:
        return anti.ImageOrientation.rotation180;
      case 270:
        return anti.ImageOrientation.rotation270;
      default:
        return anti.ImageOrientation.rotation0;
    }
  }

  InputImageRotation _rotationIntToImageRotation(int rotation) {
    switch (rotation) {
      case 0:
        return InputImageRotation.rotation0deg;
      case 90:
        return InputImageRotation.rotation90deg;
      case 180:
        return InputImageRotation.rotation180deg;
      case 270:
        return InputImageRotation.rotation270deg;
      default:
        throw Exception("Invalid rotation: $rotation");
    }
  }

  /// 釋放資源
  Future<void> dispose() async {
    
    if (_faceDetector == null) {
      return;
    }
    await _faceDetector!.close();
    await _faceLivenessDetector?.dispose();
  }
}
