import 'dart:io';
import 'package:flutter/services.dart';

/// 原生圖片處理服務
/// 提供高效能的圖片處理功能（去除 EXIF、裁切）
class NativeImageProcessor {
  static const MethodChannel _channel = MethodChannel('com.jbhr.jbjobdispatch/image_processor');

  /// 去除圖片 EXIF 資訊
  /// 
  /// [imagePath] 原始圖片路徑
  /// 返回處理後的圖片檔案
  static Future<File> removeExif(String imagePath) async {
    try {
      final String? resultPath = await _channel.invokeMethod('removeExif', {
        'imagePath': imagePath,
      });

      if (resultPath == null || resultPath.isEmpty) {
        throw Exception('原生處理返回空路徑');
      }

      return File(resultPath);
    } on PlatformException catch (e) {
      throw Exception('去除 EXIF 失敗: ${e.message}');
    } catch (e) {
      throw Exception('去除 EXIF 失敗: $e');
    }
  }

  /// 裁切圖片
  /// 
  /// [imagePath] 原始圖片路徑
  /// [left] 裁切區域左邊界
  /// [top] 裁切區域上邊界
  /// [width] 裁切寬度
  /// [height] 裁切高度
  /// [quality] JPEG 壓縮質量 (0-100)，預設 85
  /// 返回裁切後的圖片檔案
  static Future<File> cropImage({
    required String imagePath,
    required double left,
    required double top,
    required double width,
    required double height,
    int quality = 85,
  }) async {
    try {
      final String? resultPath = await _channel.invokeMethod('cropImage', {
        'imagePath': imagePath,
        'left': left,
        'top': top,
        'width': width,
        'height': height,
        'quality': quality,
      });

      if (resultPath == null || resultPath.isEmpty) {
        throw Exception('原生處理返回空路徑');
      }

      return File(resultPath);
    } on PlatformException catch (e) {
      throw Exception('裁切圖片失敗: ${e.message}');
    } catch (e) {
      throw Exception('裁切圖片失敗: $e');
    }
  }

  /// 去除 EXIF 並裁切圖片（一次完成）
  /// 
  /// [imagePath] 原始圖片路徑
  /// [left] 裁切區域左邊界
  /// [top] 裁切區域上邊界
  /// [width] 裁切寬度
  /// [height] 裁切高度
  /// [quality] JPEG 壓縮質量 (0-100)，預設 85
  /// 返回處理後的圖片檔案
  static Future<File> removeExifAndCrop({
    required String imagePath,
    required double left,
    required double top,
    required double width,
    required double height,
    int quality = 85,
  }) async {
    try {
      final String? resultPath = await _channel.invokeMethod('removeExifAndCrop', {
        'imagePath': imagePath,
        'left': left,
        'top': top,
        'width': width,
        'height': height,
        'quality': quality,
      });

      if (resultPath == null || resultPath.isEmpty) {
        throw Exception('原生處理返回空路徑');
      }

      return File(resultPath);
    } on PlatformException catch (e) {
      throw Exception('處理圖片失敗: ${e.message}');
    } catch (e) {
      throw Exception('處理圖片失敗: $e');
    }
  }
}
