import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:mi_chat_app/services/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  RealtimeChannel? _messageSub;

  /// Currently open conversation ID so we don't pop up notifications for it.
  String? activeConversationId;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    const androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    await _plugin.initialize(
      const InitializationSettings(
        android: androidSettings,
        iOS: iosSettings,
      ),
    );

    // Request Android 13+ notification permission
    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidImpl?.requestNotificationsPermission();
  }

  void startListeningForMessages() {
    final service = SupabaseService.instance;
    if (!service.isReady || service.currentUserId == null) return;
    stopListening();

    final myId = service.currentUserId;

    _messageSub = service.client
        .channel('public:incoming_msg_notifications')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'messages',
          callback: (payload) async {
            final record = payload.newRecord;
            final senderId = record['sender_id']?.toString() ?? '';
            final convId = record['conversation_id']?.toString() ?? '';
            if (senderId.isEmpty || senderId == myId) return;
            if (convId == activeConversationId) return;

            final msgType = record['message_type']?.toString() ?? 'text';
            final content = record['content']?.toString() ?? '';
            final body = msgType == 'image'
                ? (content.isNotEmpty ? 'Photo: $content' : 'Sent a photo')
                : (msgType == 'audio' ? 'Voice message' : content);

            String senderName = 'New message';
            try {
              final profile = await service.getProfile(senderId);
              if (profile != null && profile.name.isNotEmpty) {
                senderName = profile.name;
              }
            } catch (_) {}

            await showMessageNotification(
              id: convId.hashCode & 0x7FFFFFFF,
              title: senderName,
              body: body.isNotEmpty ? body : 'New message',
            );
          },
        )
        .subscribe();
  }

  Future<void> showMessageNotification({
    required int id,
    required String title,
    required String body,
  }) async {
    const androidDetails = AndroidNotificationDetails(
      'mi_chat_messages',
      'Chat Messages',
      channelDescription: 'Notifications for incoming MI Chat messages',
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
      ticker: 'MI Chat',
    );
    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    await _plugin.show(
      id,
      title,
      body,
      const NotificationDetails(android: androidDetails, iOS: iosDetails),
    );
  }

  void stopListening() {
    _messageSub?.unsubscribe();
    _messageSub = null;
  }
}
