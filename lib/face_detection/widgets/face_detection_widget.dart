import 'dart:async';
import 'dart:math';
import 'package:anti_spoofing_poc/face_detection/models/detection_result.dart';
import 'package:anti_spoofing_poc/face_detection/models/face_detection_data.dart';
import 'package:anti_spoofing_poc/face_detection/utils/face_detection_exception.dart';
import 'package:anti_spoofing_poc/face_detection/widgets/face_detector_painter.dart';
import 'package:anti_spoofing_poc/face_detection/widgets/face_overlay_painter.dart';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import '../utils/permission_helper.dart';
import '../utils/camera_helper.dart';
import '../utils/face_detector_helper.dart';

/// 人臉偵測控制器
class FaceDetectionController {
  Future<DetectionResult> Function()? _takePicture;

  /// 手動拍照
  Future<DetectionResult> takePicture() async{
    if (_takePicture != null) {
      return await _takePicture!();
    } else {
      throw FaceDetectionException('相機尚未初始化');
    }
  }

  void _attach(Future<DetectionResult> Function() callback) {
    _takePicture = callback;
  }

  void _detach() {
    _takePicture = null;
  }
}

/// 人臉偵測 Widget
class FaceDetectionWidget extends StatefulWidget {
  /// 偵測到人臉時的回調（原始圖片、裁切後的人臉圖片）
  final Function(DetectionResult) onDetect;

  /// 即時人臉檢測回調（用於繪製追蹤框）
  final Function(FaceDetectionData? data)? onFaceDetected;

  /// 錯誤回調
  final Function(String error)? onError;

  /// 是否顯示對準框
  final bool showGuideBox;

  /// 對準框顏色
  final Color guideBoxColor;

  /// 對準框大小（佔螢幕比例 0.0-1.0）
  final double guideBoxSize;

  /// 偵測間隔時間
  final Duration detectionInterval;

  /// 使用前置鏡頭
  final bool useFrontCamera;

  /// 自動拍照模式（true: 偵測到人臉自動拍照, false: 需手動呼叫 controller.takePicture()）
  final bool autoCapture;

  /// 控制器（用於手動拍照）
  final FaceDetectionController? controller;

  /// 是否檢查人臉位置（必須在 GuideBox 中央才拍照）
  final bool checkFacePosition;

  /// 人臉中心點與畫面中心點的最大距離（相對於畫面寬度的比例 0.0-1.0）
  /// 例如：0.1 表示人臉中心必須在畫面中心的 10% 範圍內
  final double centerTolerance;

  /// 對焦持續時間（可選）
  /// 如果設定，人臉必須在中心點維持此時間才會拍攝
  /// 如果為 null，則不需要維持對焦時間（立即拍攝）
  final Duration? focusDuration;

  const FaceDetectionWidget({
    super.key,
    required this.onDetect,
    this.onFaceDetected,
    this.onError,
    this.showGuideBox = true,
    this.guideBoxColor = Colors.green,
    this.guideBoxSize = 0.7,
    this.detectionInterval = const Duration(milliseconds: 500),
    this.useFrontCamera = true,
    this.autoCapture = true,
    this.controller,
    this.checkFacePosition = true,
    this.centerTolerance = 0.15,
    this.focusDuration,
  });

  @override
  State<FaceDetectionWidget> createState() => _FaceDetectionWidgetState();
}

class _FaceDetectionWidgetState extends State<FaceDetectionWidget> {
  final CameraHelper _cameraHelper = CameraHelper();
  final FaceDetectorHelper _faceDetectorHelper = FaceDetectorHelper();

  bool _isInitialized = false;
  bool _isInitializing = false;
  bool _isDetecting = false;
  bool _isCapturing = false; // 新增：是否正在拍照中
  DateTime? _lastDetectionTime;
  DateTime? _lastCaptureTime; // 新增：最後一次拍照時間
  String? _errorMessage;
  List<Face> _detectedFaces = [];
  bool _isFaceInCenterRange = false; // 人臉是否在中心範圍內

  // Focus duration 相關狀態
  DateTime? _focusStartTime; // 開始對焦的時間
  //bool _isFocused = false; // 是否已達到對焦時間要求
  AppLifecycleListener? lifecycleListener;
  @override
  void initState() {
    super.initState();
    //Applifecycle監聽
    lifecycleListener = AppLifecycleListener(
      onResume: () async {
        setState(() {
          _errorMessage = null;
        });
        if (!_isInitialized && !_isInitializing) {
          await _initializeWidget();
        }
      },
    );
    widget.controller?._attach(_manualTakePicture);
    _initializeWidget();
  }

  @override
  void dispose() {
    lifecycleListener?.dispose();
    widget.controller?._detach();
    _cameraHelper.dispose();
    _faceDetectorHelper.dispose();
    super.dispose();
  }

  /// 初始化 Widget
  Future<void> _initializeWidget() async {
    if (_isInitializing) return;
    _isInitializing = true;
    try {
      // 1. 檢查並請求權限
      final permissionResult = await PermissionHelper.ensureCameraPermission();

      if (permissionResult == PermissionResult.denied) {
        _handleError('相機權限被拒絕');
        return;
      }

      if (permissionResult == PermissionResult.permanentlyDenied) {
        _handleError('相機權限被永久拒絕，請至設定中開啟');
        return;
      }

      // 2. 初始化人臉偵測器
      await _faceDetectorHelper.initialize();

      // 3. 初始化相機
      await _cameraHelper.initialize(useFrontCamera: widget.useFrontCamera);

      // 4. 開始圖像串流
      await _cameraHelper.startImageStream(_processCameraImage);
      if (mounted) {
        setState(() {
          _isInitialized = true;
        });
      }
    } catch (e) {
      _handleError('初始化失敗: $e');
    }finally {
      _isInitializing = false;
    }
  }

  /// 處理相機圖像
  Future<void> _processCameraImage(CameraImage cameraImage) async {
    // 檢查是否正在偵測或距離上次偵測時間太短
    if (_isDetecting) return;

    final now = DateTime.now();
    if (_lastDetectionTime != null &&
        now.difference(_lastDetectionTime!) < widget.detectionInterval) {
      return;
    }

    _isDetecting = true;

    try {
      final controller = _cameraHelper.controller;
      if (controller == null) return;

      // 偵測人臉
      final faces = await _faceDetectorHelper.detectFromCameraImage(
        cameraImage,
        controller.description,
      );

      // 篩選出面積最大的臉部
      final largestFace = _getLargestFace(faces);

      // 檢查人臉是否在中心範圍內
      final faceInCenter = largestFace != null && widget.checkFacePosition
          ? _isFaceInCenter(largestFace)
          : false;
      if (mounted) {
        setState(() {
          _detectedFaces = largestFace != null ? [largestFace] : [];
          _isFaceInCenterRange = faceInCenter;
        });
      }
      // 即時回調人臉數據（用於繪製追蹤框）
      if (faces.isNotEmpty) {
        // 即時影像尺寸前置鏡頭圖片是90的，height和width要交換
        final imageSize = Size(
          cameraImage.height.toDouble(),
          cameraImage.width.toDouble(),
        );
        widget.onFaceDetected?.call(
          FaceDetectionData(faces: faces, imageSize: imageSize, timestamp: now),
        );

        // 自動拍照模式：檢查是否需要拍照
        if (widget.autoCapture) {
          _checkAndCapture(faces);
        }
      } else {
        widget.onFaceDetected?.call(null);
      }
    } catch (e) {
      debugPrint('處理相機圖像錯誤: $e');
    } finally {
      _isDetecting = false;
      _lastDetectionTime = now;
    }
  }

  /// 檢查並執行拍照（非阻塞式）
  void _checkAndCapture(List<Face> faces) {
    // 檢查是否正在拍照中
    if (_isCapturing) {
      return;
    }

    // 檢查冷卻時間（2秒）
    final now = DateTime.now();
    if (_lastCaptureTime != null &&
        now.difference(_lastCaptureTime!) < const Duration(seconds: 2)) {
      return;
    }

    // faces 已經是最大的臉部（單一元素列表）
    // 檢查人臉位置（如果啟用）
    final faceInCenter = widget.checkFacePosition
        ? _isFaceInCenter(faces.first)
        : true;

    if (!faceInCenter) {
      // 重置對焦狀態
      _resetFocusState();
      return;
    }

    // 如果有設定 focusDuration，需要檢查對焦時間
    if (widget.focusDuration != null) {
      if (_focusStartTime == null) {
        // 第一次進入中心點，記錄開始時間
        _focusStartTime = now;
        debugPrint('開始對焦計時...');
        return;
      }

      // 檢查是否已維持足夠的對焦時間
      final focusedDuration = now.difference(_focusStartTime!);
      if (focusedDuration < widget.focusDuration!) {
        debugPrint(
          '對焦中... ${focusedDuration.inMilliseconds}ms / ${widget.focusDuration!.inMilliseconds}ms',
        );
        return;
      }

      debugPrint('對焦完成，準備拍照');
    }

    // 標記正在拍照，並在背景執行
    _isCapturing = true;
    _lastCaptureTime = now;
    //_isFocused = true;
    _capturePictureInBackground(faces);
  }

  /// 重置對焦狀態
  void _resetFocusState() {
    if (_focusStartTime != null) {
      _focusStartTime = null;
      //_isFocused = false;
    }
  }

  /// 在背景執行拍照（不阻塞串流）
  Future<void> _capturePictureInBackground(List<Face> faces) async {
    try {

      final originalImage = await _cameraHelper.takePicture();

      // 從拍攝的照片中重新偵測人臉（更準確）
      final detectedFaces = await _faceDetectorHelper.detectFromFile(
        originalImage,
      );

      if (detectedFaces.isEmpty) {
        debugPrint('拍照後未偵測到人臉');
        return;
      }

      // 取得最大的人臉
      final face = _getLargestFace(detectedFaces)!;

      // 裁切人臉
      final croppedFace = await _faceDetectorHelper.cropFace(
        originalImage,
        face,
      );

      // 回調
      widget.onDetect(
        DetectionResult(
          originalImage: originalImage,
          croppedFace: croppedFace,
          face: face,
          timestamp: DateTime.now(),
        ),
      );
    } catch (e) {
      debugPrint('背景拍照失敗: $e');
      widget.onError?.call('拍照處理失敗: $e');
    } finally {
      _isCapturing = false;
      _resetFocusState();
    }
  }
  Future<DetectionResult> _capturePictureInAndReturn(List<Face> faces) async {
    try {
      // 拍照（不停止串流）
      final originalImage = await _cameraHelper.takePicture();

      // 從拍攝的照片中重新偵測人臉（更準確）
      final detectedFaces = await _faceDetectorHelper.detectFromFile(
        originalImage,
      );

      if (detectedFaces.isEmpty) {
        throw FaceDetectionException('拍照後未偵測到人臉');
      }

      // 取得最大的人臉
      final face = _getLargestFace(detectedFaces)!;

      // 裁切人臉
      final croppedFace = await _faceDetectorHelper.cropFace(
        originalImage,
        face,
      );

      // 回傳結果
      return DetectionResult(
        originalImage: originalImage,
        croppedFace: croppedFace,
        face: face,
        timestamp: DateTime.now(),
      );
    } catch (e) {
      debugPrint('拍照失敗: $e');
      throw FaceDetectionException('拍照處理失敗: $e');
    } finally {
      _isCapturing = false;
      _resetFocusState();
    }
  }
  /// 手動拍照
  Future<DetectionResult> _manualTakePicture() async {
    if (_detectedFaces.isEmpty) {
      throw FaceDetectionException('未偵測到人臉，無法拍照');
    }

    // 檢查是否正在拍照中
    if (_isCapturing) {
      throw FaceDetectionException('正在處理中，請稍後再試');
    }

    // 檢查冷卻時間（2秒）
    final now = DateTime.now();
    if (_lastCaptureTime != null &&
        now.difference(_lastCaptureTime!) < const Duration(seconds: 2)) {
      throw FaceDetectionException('請稍後再試');
    }

    // 檢查人臉位置（如果啟用）
    if (widget.checkFacePosition && !_isFaceInCenter(_detectedFaces.first)) {
      throw FaceDetectionException('請將臉部對準框內再拍照');
    }

    // 執行拍照
    _isCapturing = true;
    _lastCaptureTime = now;
    return await _capturePictureInAndReturn(_detectedFaces);
  }

  /// 從人臉列表中取得面積最大的人臉
  Face? _getLargestFace(List<Face> faces) {
    if (faces.isEmpty) return null;

    // 計算每個人臉的面積並找出最大的
    Face? largestFace;
    double maxArea = 0;

    for (final face in faces) {
      final area = face.boundingBox.width * face.boundingBox.height;
      if (area > maxArea) {
        maxArea = area;
        largestFace = face;
      }
    }

    return largestFace;
  }

  /// 檢查人臉是否在中央
  bool _isFaceInCenter(Face face) {
    final controller = _cameraHelper.controller;
    if (controller == null) return false;

    // 取得相機影像尺寸（注意前置鏡頭需交換寬高）
    final previewSize = controller.value.previewSize!;
    final imageWidth = previewSize.height; // 交換
    final imageHeight = previewSize.width; // 交換
    // 計算影像中心點
    final imageCenterX = imageWidth / 2;
    final imageCenterY = imageHeight / 2;

    // 計算人臉邊界框的中心點
    final faceBox = face.boundingBox;
    final faceCenterX = faceBox.left + faceBox.width / 2;
    final faceCenterY = faceBox.top + faceBox.height / 2;

    // 計算距離（使用歐幾里得距離）
    final distanceX = (faceCenterX - imageCenterX).abs();
    final distanceY = (faceCenterY - imageCenterY).abs();
    final distance = sqrt(distanceX * distanceX + distanceY * distanceY);

    // 計算容忍範圍（基於影像寬度的比例）
    final toleranceDistance = imageWidth * widget.centerTolerance;

    // debugPrint(
    //   '人臉中心: ($faceCenterX, $faceCenterY), '
    //   '畫面中心: ($imageCenterX, $imageCenterY), '
    //   '距離: ${distance.toStringAsFixed(1)}, '
    //   '容忍: ${toleranceDistance.toStringAsFixed(1)}, '
    //   '是否在中央: ${distance <= toleranceDistance}',
    // );

    return distance <= toleranceDistance;
  }

  /// 處理錯誤
  void _handleError(String error) {
    setState(() {
      _errorMessage = error;
    });
    widget.onError?.call(error);
  }

  @override
  Widget build(BuildContext context) {
    if (_errorMessage != null) {
      return _buildErrorWidget();
    }

    if (!_isInitialized) {
      return _buildLoadingWidget();
    }

    return _buildCameraPreview();
  }

  /// 建立載入中 Widget
  Widget _buildLoadingWidget() {
    return const Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 16),
          Text('正在初始化相機...'),
        ],
      ),
    );
  }

  /// 建立錯誤 Widget
  Widget _buildErrorWidget() {
    return Container(
      color: Colors.black12,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, size: 64, color: Colors.red),
              const SizedBox(height: 16),
              Text(
                _errorMessage ?? '發生錯誤',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 24),
              if (_errorMessage?.contains('拒絕') ?? false)
                ElevatedButton(
                  onPressed: () => PermissionHelper.openSettings(),
                  child: const Text('開啟設定'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 建立相機預覽 Widget
  Widget _buildCameraPreview() {
    final controller = _cameraHelper.controller;
    if (controller == null) {
      return const SizedBox.shrink();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // 取得父組件可用空間
        final containerSize = constraints.biggest;

        // 計算相機實際渲染尺寸（經過 cover 縮放後）
        final previewSize = controller.value.previewSize!;

        return ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 相機預覽（方案三）
              ClipRect(
                child: OverflowBox(
                  alignment: Alignment.center,
                  child: FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      width: previewSize.height,
                      height: previewSize.width,
                      child: CameraPreview(controller),
                    ),
                  ),
                ),
              ),

              // 對準框
              if (widget.showGuideBox) _buildGuideBox(),

              // 人臉追蹤框（內部繪製）
              if (_detectedFaces.isNotEmpty)
                CustomPaint(
                  painter: FaceDetectorPainter(
                    faces: _detectedFaces,
                    imageSize: Size(
                      previewSize.height.toDouble(),
                      previewSize.width.toDouble(),
                    ), // 相機實際影像尺寸
                    widgetSize: containerSize, // 使用整個容器大小
                    rotation: InputImageRotation.rotation0deg,
                    lensDirection: controller.description.lensDirection,
                  ),
                ),

              // 偵測狀態指示
              _buildDetectionIndicator(),
            ],
          ),
        );
      },
    );
  }

  /// 建立對準框
  Widget _buildGuideBox() {
    return Center(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.maxWidth * widget.guideBoxSize;
          return SizedBox(
            width: size,
            height: size,
            child: CustomPaint(
              painter: FaceOverlayPainter(
                borderColor: widget.guideBoxColor,
                borderWidth: 4.0,
                overlayColor: Colors.transparent,
                borderRadius: 16.0,
                borderLength: 40.0,
                cutOutSize: size,
              ),
            ),
          );
        },
      ),
    );
  }

  /// 建立偵測狀態指示器
  Widget _buildDetectionIndicator() {
    // 根據人臉位置決定顯示訊息
    String message;
    Color iconColor;
    IconData iconData;

    if (_isFaceInCenterRange) {
      // 人臉在中心範圍內
      message = '以對準人臉請保持';
      iconColor = Colors.green;
      iconData = Icons.face;
    } else {
      // 人臉不在中心範圍內或未檢測到人臉
      message = '請將臉部對準框內';
      iconColor = Colors.white;
      iconData = Icons.face_outlined;
    }

    return Positioned(
      top: 50,
      left: 0,
      right: 0,
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.black54,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(iconData, color: iconColor, size: 20),
              const SizedBox(width: 8),
              Text(
                message,
                style: const TextStyle(color: Colors.white, fontSize: 14),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
