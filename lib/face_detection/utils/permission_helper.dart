import 'package:permission_handler/permission_handler.dart';

/// 權限管理輔助類
class PermissionHelper {
  /// 檢查相機權限
  static Future<bool> checkCameraPermission() async {
    final status = await Permission.camera.status;
    return status.isGranted;
  }

  /// 請求相機權限
  static Future<bool> requestCameraPermission() async {
    final status = await Permission.camera.request();
    return status.isGranted;
  }

  /// 檢查並請求相機權限
  static Future<PermissionResult> ensureCameraPermission() async {
    // 先檢查權限狀態
    final status = await Permission.camera.status;

    if (status.isGranted) {
      return PermissionResult.granted;
    }

    if (status.isPermanentlyDenied) {
      return PermissionResult.permanentlyDenied;
    }

    // 請求權限
    final result = await Permission.camera.request();

    if (result.isGranted) {
      return PermissionResult.granted;
    } else if (result.isPermanentlyDenied) {
      return PermissionResult.permanentlyDenied;
    } else {
      return PermissionResult.denied;
    }
  }

  /// 開啟應用程式設定頁面
  static Future<void> openSettings() async {
    await openAppSettings();
  }
}

/// 權限結果
enum PermissionResult {
  granted,
  denied,
  permanentlyDenied,
}
