abstract interface class NotificationService {
  Future<bool> requestPermission();
  Future<String?> getDeviceToken();
  Stream<String> watchTokenRefresh();
}
