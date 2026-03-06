class FaceDetectionException implements Exception {
  final String errorMessage;

  FaceDetectionException(this.errorMessage);

  @override
  String toString() => 'FaceDetectionException: $errorMessage';
}