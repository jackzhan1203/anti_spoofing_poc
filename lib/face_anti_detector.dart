// face_liveness_detector.dart
//
// 依賴套件（pubspec.yaml）：
//   dependencies:
//     flutter_onnxruntime: ^1.5.1   # Android 需 >=1.5.1（16KB Page 相容性）
//     opencv_dart: ^1.0.0
//
// Assets（pubspec.yaml）：
//   flutter:
//     assets:
//       - assets/models/MiniFASNetV2_80x80.onnx
//       - assets/models/MiniFASNetV1SE_80x80.onnx

import 'dart:typed_data';
import 'dart:math' as math;
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:opencv_dart/opencv_dart.dart' as cv;

// ---------------------------------------------------------------------------
// 資料型別定義
// ---------------------------------------------------------------------------

/// 輸入圖片的像素格式
enum ImageFormat {
  /// JPEG 壓縮格式（bytes 為完整 jpg 檔案內容）
  jpeg,

  /// Android Camera1 / Camera2 常見的 YUV420SP 格式
  nv21,

  /// iOS / Flutter BGRA 每像素 4 bytes（B G R A）
  bgra8888,
}

/// 圖片順時針旋轉角度
enum ImageOrientation { rotation0, rotation90, rotation180, rotation270 }

/// 人臉邊界框
/// 格式：left / top / right / bottom（對應旋轉校正後的圖片座標）
class FaceRect {
  final int left;
  final int top;
  final int right;
  final int bottom;

  const FaceRect({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  int get width => right - left;
  int get height => bottom - top;

  @override
  String toString() =>
      'FaceRect(l=$left, t=$top, r=$right, b=$bottom, w=$width, h=$height)';
}

/// 活體偵測結果
class LivenessResult {
  /// true = 真人；false = 假臉（照片 / 影片 / 3D 面具）
  final bool isReal;

  /// 信心分數，範圍 0.0 ～ 1.0
  final double score;

  /// 兩個模型各自的 softmax 機率（debug 用，長度各為 3）
  /// index: 0=Fake, 1=Real, 2=Fake2
  final List<double> rawScoresModel1;
  final List<double> rawScoresModel2;

  const LivenessResult({
    required this.isReal,
    required this.score,
    required this.rawScoresModel1,
    required this.rawScoresModel2,
  });

  @override
  String toString() =>
      'LivenessResult(isReal=$isReal, score=${score.toStringAsFixed(3)}, '
      'm1=$rawScoresModel1, m2=$rawScoresModel2)';
}

// ---------------------------------------------------------------------------
// FaceLivenessDetector
// ---------------------------------------------------------------------------

class FaceLivenessDetector {
  // ── 模型設定（固定，不對外暴露）──────────────────────────────────────────

  static const String _model1AssetPath =
      'assets/models/MiniFASNetV2_80x80.onnx';
  static const double _model1Scale = 2.7;

  static const String _model2AssetPath =
      'assets/models/MiniFASNetV1SE_80x80.onnx';
  static const double _model2Scale = 4.0;

  static const int _inputSize = 80; // 模型輸入寬高（固定 80×80）
  static const int _numClasses = 3; // 輸出類別：0=Fake, 1=Real, 2=Fake2

  // ── 內部狀態 ──────────────────────────────────────────────────────────────

  // flutter_onnxruntime 的主入口
  final OnnxRuntime _ort = OnnxRuntime();
  OrtSession? _session1;
  OrtSession? _session2;
  bool _isInitialized = false;

  // ── Public API ────────────────────────────────────────────────────────────

  /// 初始化：從 assets 載入兩個 ONNX 模型，建立推理 Session。
  /// 請在使用 [detect] 之前呼叫，且只需呼叫一次。
  Future<void> initialize() async {
    if (_isInitialized) return;

    // flutter_onnxruntime API：createSessionFromAsset(assetPath)
    _session1 = await _ort.createSessionFromAsset(_model1AssetPath);
    _session2 = await _ort.createSessionFromAsset(_model2AssetPath);

    _isInitialized = true;
  }

  /// 活體偵測。
  ///
  /// 參數：
  /// - [imageBytes]  : 原始圖片 bytes
  /// - [format]      : 像素格式，見 [ImageFormat]
  /// - [width]       : 圖片寬（px）；jpeg 格式可傳 0，解碼後自動取得
  /// - [height]      : 圖片高（px）；jpeg 格式可傳 0
  /// - [orientation] : 圖片旋轉方向，見 [ImageOrientation]
  /// - [faceRect]    : 旋轉校正後圖片的人臉框（left/top/right/bottom）
  ///
  /// 回傳 [LivenessResult]。
  /// 未呼叫 [initialize] 時拋出 [StateError]。
  Future<LivenessResult> detect({
    required Uint8List imageBytes,
    required ImageFormat format,
    required int width,
    required int height,
    required ImageOrientation orientation,
    required FaceRect faceRect,
  }) async {
    _assertInitialized();

    // Step 1：各種格式統一轉換 → BGR Mat（opencv_dart）
    cv.Mat bgrMat = _convertToBgr(
      imageBytes: imageBytes,
      format: format,
      width: width,
      height: height,
    );

    try {
      // Step 2：Orientation 旋轉校正（opencv_dart）
      // Rect 已是旋轉後座標，旋轉完可直接使用
      bgrMat = _rotateMat(bgrMat, orientation);

      // Step 3-4：Crop + Resize → 兩個 80×80 patch（opencv_dart 連續操作）
      final cv.Mat patch1 = _cropAndResize(bgrMat, faceRect, _model1Scale);
      final cv.Mat patch2 = _cropAndResize(bgrMat, faceRect, _model2Scale);

      // Step 5-6：前處理 + ONNX 推理 × 2
      // patch 在 _prepareAndRun 內部會被 dispose
      final (List<double> logits1, OrtValue tensor1) = await _prepareAndRun(
        _session1!,
        patch1,
      );
      final (List<double> logits2, OrtValue tensor2) = await _prepareAndRun(
        _session2!,
        patch2,
      );

      // 釋放輸入 tensor
      await tensor1.dispose();
      await tensor2.dispose();

      // Step 7：Softmax + Fusion + 判斷（純 Dart 輕量運算）
      final List<double> scores1 = _softmax(logits1);
      final List<double> scores2 = _softmax(logits2);
      return _fuse(scores1, scores2);
    } finally {
      bgrMat.dispose();
    }
  }

  /// 釋放 ONNX Session 佔用的 native 資源。
  /// 物件不再使用時請務必呼叫。
  Future<void> dispose() async {
    await _session1?.close();
    await _session2?.close();
    _session1 = null;
    _session2 = null;
    _isInitialized = false;
  }

  // ── Step 1：格式轉換 ──────────────────────────────────────────────────────

  cv.Mat _convertToBgr({
    required Uint8List imageBytes,
    required ImageFormat format,
    required int width,
    required int height,
  }) {
    switch (format) {
      case ImageFormat.jpeg:
        // imdecode：自動解碼 JPEG bytes → BGR Mat
        final cv.Mat mat = cv.imdecode(imageBytes, cv.IMREAD_COLOR);
        if (mat.isEmpty) {
          throw ArgumentError('無法解碼 JPEG，請確認 bytes 完整性。');
        }
        return mat;

      case ImageFormat.nv21:
        // NV21 記憶體佈局：
        //   Y  plane → height × width bytes（亮度）
        //   UV plane → (height/2) × width bytes（色度，U/V 交錯）
        // opencv 需要將其視為單通道 Mat，總高度 = height + height/2
        final cv.Mat yuvMat = cv.Mat.fromList(
          height + (height / 2).ceil(),
          width,
          cv.MatType.CV_8UC1,
          imageBytes,
        );
        final cv.Mat bgrMat = cv.Mat.empty();
        cv.cvtColor(yuvMat, cv.COLOR_YUV2BGR_NV21, dst: bgrMat);
        yuvMat.dispose();
        return bgrMat;

      case ImageFormat.bgra8888:
        // BGRA 每像素 4 bytes → 去掉 Alpha → BGR
        final cv.Mat bgraMat = cv.Mat.fromList(
          height,
          width,
          cv.MatType.CV_8UC4,
          imageBytes,
        );
        final cv.Mat bgrMat = cv.Mat.empty();
        cv.cvtColor(bgraMat, cv.COLOR_BGRA2BGR, dst: bgrMat);
        bgraMat.dispose();
        return bgrMat;
    }
  }

  // ── Step 2：Orientation 旋轉 ──────────────────────────────────────────────

  cv.Mat _rotateMat(cv.Mat src, ImageOrientation orientation) {
    if (orientation == ImageOrientation.rotation0) return src;

    final cv.Mat dst = cv.Mat.empty();
    switch (orientation) {
      case ImageOrientation.rotation90:
        // 裝置順時針 90° → 圖片需逆時針 90° 校正
        cv.rotate(src, cv.ROTATE_90_COUNTERCLOCKWISE, dst: dst);
      case ImageOrientation.rotation180:
        cv.rotate(src, cv.ROTATE_180, dst: dst);
      case ImageOrientation.rotation270:
        // 裝置順時針 270° → 圖片需順時針 90° 校正
        cv.rotate(src, cv.ROTATE_90_CLOCKWISE, dst: dst);
      case ImageOrientation.rotation0:
        break;
    }
    src.dispose();
    return dst;
  }

  // ── Step 3-4：Crop + Resize ───────────────────────────────────────────────

  /// 對應 Python CropImage._get_new_box + crop
  ///
  /// 以人臉中心為基準，依 [scale] 放大 crop 範圍（含邊界修正），
  /// 再 resize 成 [_inputSize] × [_inputSize]。
  cv.Mat _cropAndResize(cv.Mat src, FaceRect rect, double scale) {
    final int srcH = src.rows;
    final int srcW = src.cols;

    final double boxX = rect.left.toDouble();
    final double boxY = rect.top.toDouble();
    final double boxW = rect.width.toDouble();
    final double boxH = rect.height.toDouble();

    // 防止 scale 超出圖片邊界（對應 Python min 邏輯）
    final double effectiveScale = math.min(
      (srcH - 1) / boxH,
      math.min((srcW - 1) / boxW, scale),
    );

    final double newW = boxW * effectiveScale;
    final double newH = boxH * effectiveScale;
    final double centerX = boxW / 2.0 + boxX;
    final double centerY = boxH / 2.0 + boxY;

    double ltX = centerX - newW / 2.0;
    double ltY = centerY - newH / 2.0;
    double rbX = centerX + newW / 2.0;
    double rbY = centerY + newH / 2.0;

    // 邊界修正（完整對應 Python 原始邏輯）
    if (ltX < 0) {
      rbX -= ltX;
      ltX = 0;
    }
    if (ltY < 0) {
      rbY -= ltY;
      ltY = 0;
    }
    if (rbX > srcW - 1) {
      ltX -= rbX - (srcW - 1);
      rbX = srcW - 1.0;
    }
    if (rbY > srcH - 1) {
      ltY -= rbY - (srcH - 1);
      rbY = srcH - 1.0;
    }

    // 最終 clamp，防止浮點誤差導致超界
    ltX = ltX.clamp(0.0, srcW - 1.0);
    ltY = ltY.clamp(0.0, srcH - 1.0);
    rbX = rbX.clamp(0.0, srcW - 1.0);
    rbY = rbY.clamp(0.0, srcH - 1.0);

    final cv.Rect cropRect = cv.Rect(
      ltX.toInt(),
      ltY.toInt(),
      (rbX - ltX).toInt(),
      (rbY - ltY).toInt(),
    );

    // region() 回傳 submat（不複製像素，共享底層資料）
    final cv.Mat cropped = src.region(cropRect);

    // Resize → 80×80
    final cv.Mat resized = cv.resize(cropped, (
      _inputSize,
      _inputSize,
    ), interpolation: cv.INTER_LINEAR);
    cropped.dispose();

    return resized;
  }

  // ── Step 5-6：前處理 + ONNX 推理 ─────────────────────────────────────────

  /// [patch] 80×80 BGR Mat → Float32 CHW tensor → ONNX 推理 → logits
  ///
  /// ⚠️  像素值不除以 255（對應原始 Python 程式碼的刻意行為）
  ///
  /// 回傳值：
  ///   - List<double> logits（長度 3）
  ///   - OrtValue inputTensor（請由呼叫端 dispose）
  Future<(List<double>, OrtValue)> _prepareAndRun(
    OrtSession session,
    cv.Mat patch,
  ) async {
    assert(patch.rows == _inputSize && patch.cols == _inputSize);

    const int h = _inputSize; // 80
    const int w = _inputSize; // 80
    const int c = 3; // BGR

    // HWC (80×80×3) → CHW (3×80×80)，uint8 → float32，不除以 255
    final Uint8List uint8Data = patch.data;
    final Float32List float32Data = Float32List(c * h * w);

    for (int row = 0; row < h; row++) {
      for (int col = 0; col < w; col++) {
        final int hwcBase = (row * w + col) * c;
        for (int ch = 0; ch < c; ch++) {
          // CHW index = ch × H × W + row × W + col
          float32Data[ch * h * w + row * w + col] = uint8Data[hwcBase + ch]
              .toDouble();
        }
      }
    }

    patch.dispose();

    // flutter_onnxruntime API：
    //   OrtValue.fromList(List data, List<int> shape)
    // shape = [batch=1, channel=3, height=80, width=80]
    final OrtValue inputTensor = await OrtValue.fromList(float32Data, [
      1,
      c,
      h,
      w,
    ]);

    // 從 session 取得輸入節點名稱（ONNX export 時通常設為 "input"）
    final String inputName = session.inputNames.first;

    // flutter_onnxruntime API：session.run(Map<String, OrtValue>)
    final Map<String, OrtValue> outputs = await session.run({
      inputName: inputTensor,
    });

    // 取第一個輸出節點
    final String outputName = session.outputNames.first;
    final OrtValue outputTensor = outputs[outputName]!;

    // asList() 回傳嵌套結構，shape [1, 3] → [[f0, f1, f2]]
    // 外層 List 對應 batch 維度，內層才是 Float32List
    final List<dynamic> nested = await outputTensor.asList() as List<dynamic>;
    await outputTensor.dispose();

    // batch = 1，取 first 拿到內層 Float32List
    final Float32List innerData = nested.first as Float32List;

    final List<double> logits = List<double>.generate(
      _numClasses,
      (i) => innerData[i].toDouble(),
    );

    return (logits, inputTensor);
  }

  // ── Step 7：後處理（純 Dart）─────────────────────────────────────────────

  /// Numerically stable Softmax
  List<double> _softmax(List<double> logits) {
    final double maxVal = logits.reduce(math.max);
    final List<double> exps = logits.map((x) => math.exp(x - maxVal)).toList();
    final double sumExp = exps.reduce((a, b) => a + b);
    return exps.map((e) => e / sumExp).toList();
  }

  /// Score-level fusion：兩模型 softmax 相加 → argmax → 判斷真假
  ///
  /// - label == 1 → Real Face
  /// - label != 1 → Fake Face
  /// - score 除以 2，換算回 0.0 ～ 1.0
  LivenessResult _fuse(List<double> scores1, List<double> scores2) {
    final List<double> fused = List<double>.generate(
      _numClasses,
      (i) => scores1[i] + scores2[i],
    );

    // argmax
    int label = 0;
    double maxVal = fused[0];
    for (int i = 1; i < fused.length; i++) {
      if (fused[i] > maxVal) {
        maxVal = fused[i];
        label = i;
      }
    }

    return LivenessResult(
      isReal: label == 1,
      score: fused[label] / 2.0,
      rawScoresModel1: scores1,
      rawScoresModel2: scores2,
    );
  }

  // ── 工具 ──────────────────────────────────────────────────────────────────

  void _assertInitialized() {
    if (!_isInitialized) {
      throw StateError('FaceLivenessDetector 尚未初始化，請先呼叫 initialize()。');
    }
  }
}
