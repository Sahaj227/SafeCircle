import 'package:firebase_messaging/firebase_messaging.dart';

import '../../../data/datasources/firebase_api.dart';
import 'notification_service.dart';

class InboxAlert {
  const InboxAlert(
    this.id,
    this.reference,
    this.type,
    this.status,
    this.demo,
    this.acknowledged,
    this.createdAt,
  );
  final String id;
  final String reference;
  final String type;
  final String status;
  final bool demo;
  final bool acknowledged;
  final DateTime? createdAt;

  String get title => switch (type) {
    'RESPONDER_ALERT' => 'Responder assignment',
    'TRUSTED_CONTACT' => 'A trusted contact activated SOS',
    'RESPONDER_ACKNOWLEDGED' => 'Responder acknowledged',
    'INCIDENT_RESOLVED' => 'Incident resolved',
    'JOURNEY_REMINDER' => 'Journey check-in due',
    _ => 'SafeCircle alert',
  };
}

class FirebaseNotifications implements NotificationService {
  FirebaseNotifications(this.api, this.uid);
  final FirebaseApi api;
  final String uid;

  @override
  Future<bool> requestPermission() async =>
      (await FirebaseMessaging.instance.requestPermission())
          .authorizationStatus !=
      AuthorizationStatus.denied;

  @override
  // The deployed Admin SDK sends to registration tokens. FID targeting requires a server migration.
  Future<String?> getDeviceToken() async {
    await FirebaseMessaging.instance.setAutoInitEnabled(true);
    // ignore: deprecated_member_use
    return FirebaseMessaging.instance.getToken();
  }

  @override
  Stream<String> watchTokenRefresh() =>
      // ignore: deprecated_member_use
      FirebaseMessaging.instance.onTokenRefresh;

  Future<void> registerToken(String? token) async {
    await api.call('registerNotificationDevice', {'token': token});
  }

  Future<void> recordDelivery(String id) async {
    await api.call('recordNotificationDelivery', {'notificationId': id});
  }

  Stream<List<InboxAlert>> inbox() => api.firestore
      .collection('notifications')
      .where('recipientId', isEqualTo: uid)
      .limit(100)
      .snapshots()
      .map((snapshot) {
        final alerts = [
          for (final doc in snapshot.docs)
            InboxAlert(
              doc.id,
              doc.get('reference') as String,
              doc.get('type') as String,
              doc.get('status') as String,
              doc.get('channel') == 'DEMO',
              doc.data()['acknowledgedAt'] != null,
              date(doc.data()['createdAt']),
            ),
        ];
        alerts.sort(
          (a, b) => (b.createdAt?.millisecondsSinceEpoch ?? 0).compareTo(
            a.createdAt?.millisecondsSinceEpoch ?? 0,
          ),
        );
        return alerts;
      });
}
