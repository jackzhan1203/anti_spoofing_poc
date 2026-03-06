import 'dart:io';
import 'package:anti_spoofing_poc/face_detection/utils/native_image_processor.dart';
import 'package:camera/camera.dart';


/// 相機控制輔助類
class CameraHelper {
  CameraController? _controller;
  List<CameraDescription>? _cameras;

  /// 取得相機控制器
  CameraController? get controller => _controller;

  /// 相機是否已初始化
  bool get isInitialized => _controller?.value.isInitialized ?? false;

  /// 初始化相機（預設使用前置鏡頭）
  Future<void> initialize({bool useFrontCamera = true}) async {
    try {
      // 取得可用相機列表
      _cameras = await availableCameras();

      if (_cameras == null || _cameras!.isEmpty) {
        throw Exception('找不到可用的相機');
      }

      // 選擇相機（優先使用前置鏡頭）
      CameraDescription selectedCamera;
      if (useFrontCamera) {
        selectedCamera = _cameras!.firstWhere(
          (camera) => camera.lensDirection == CameraLensDirection.front,
          orElse: () => _cameras!.first,
        );
      } else {
        selectedCamera = _cameras!.firstWhere(
          (camera) => camera.lensDirection == CameraLensDirection.back,
          orElse: () => _cameras!.first,
        );
      }

      // 初始化相機控制器
      // iOS 使用 bgra8888，Android 使用 nv21 格式
      _controller = CameraController(
        selectedCamera,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: Platform.isIOS
            ? ImageFormatGroup.bgra8888
            : ImageFormatGroup.nv21,
      );

      await _controller!.initialize();
    } catch (e) {
      throw Exception('相機初始化失敗: $e');
    }
  }

  /// 拍照並儲存
  Future<File> takePicture() async {
    if (_controller == null || !_controller!.value.isInitialized) {
      throw Exception('相機尚未初始化');
    }

    try {
      // 拍照
      final XFile image = await _controller!.takePicture();
      final rotatedFile = await NativeImageProcessor.removeExif(image.path);
      return rotatedFile;
    } catch (e) {
      throw Exception('拍照失敗: $e');
    }
  }

  /// 開始圖像串流（用於即時偵測）
  Future<void> startImageStream(Function(CameraImage image) onImage) async {
    if (_controller == null || !_controller!.value.isInitialized) {
      throw Exception('相機尚未初始化');
    }

    if (_controller!.value.isStreamingImages) {
      return;
    }

    await _controller!.startImageStream(onImage);
  }

  /// 停止圖像串流
  Future<void> stopImageStream() async {
    if (_controller == null || !_controller!.value.isInitialized) {
      return;
    }

    if (_controller!.value.isStreamingImages) {
      await _controller!.stopImageStream();
    }
  }

  /// 釋放相機資源
  Future<void> dispose() async {
    if (_controller == null) {
      return;
    }
    if (_controller!.value.isStreamingImages) {
      await stopImageStream();
    }
    if (_controller!.value.isInitialized) {
      await _controller!.dispose();
    }
    _controller = null;
  }
}
