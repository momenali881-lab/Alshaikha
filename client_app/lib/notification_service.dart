import 'dart:async';
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'shared_store.dart';

class NotificationService {
  NotificationService._();
  static final FlutterLocalNotificationsPlugin _local = FlutterLocalNotificationsPlugin();
  static final StreamController<Map<String,dynamic>> _tapController =
      StreamController<Map<String,dynamic>>.broadcast();
  static Stream<Map<String,dynamic>> get taps => _tapController.stream;
  static Map<String,dynamic>? _initialTap;
  static bool _initialized = false;
  static const String channelId = 'alshaikha_notifications';
  static const AndroidNotificationChannel _channel = AndroidNotificationChannel(
    channelId, 'إشعارات الشيخة',
    description: 'رسائل العملاء والحجوزات والتحديثات',
    importance: Importance.max, playSound: true,
  );

  static Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );
    await _local.initialize(settings,
      onDidReceiveNotificationResponse: (response) {
        if (response.actionId == 'reply') {
          unawaited(_replyToNotification(response.payload, response.input));
        } else {
          _emitPayload(response.payload);
        }
      });
    final android = _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await android?.createNotificationChannel(_channel);
    await android?.requestNotificationsPermission();
  }


  static void showIncomingNotification(
    Map<String, dynamic> data, String? title, String? body,
  ) {
    if (title == null || title.isEmpty) return;
    final target = data['target']?.toString() ?? '';
    final isMessage = data['type']?.toString() == 'message';
    final conversationId = (data['conversationId'] ??
            data['customerId'] ?? (target == 'admin' ? 'unknown' : 'support'))
        .toString();
    final groupKey = target == 'admin'
        ? 'alshaikha_chat_$conversationId'
        : 'alshaikha_chat_admin_$conversationId';
    unawaited(_local.show(
      DateTime.now().millisecondsSinceEpoch.remainder(2147483647),
      title, body ?? '',
      NotificationDetails(android: AndroidNotificationDetails(
        channelId, 'إشعارات الشيخة',
        channelDescription: 'رسائل العملاء والحجوزات والتحديثات',
        importance: Importance.max, priority: Priority.high, playSound: true,
        groupKey: isMessage ? groupKey : null,
        actions: isMessage ? const <AndroidNotificationAction>[
          AndroidNotificationAction(
            'reply', 'رد',
            inputs: <AndroidNotificationActionInput>[
              AndroidNotificationActionInput(label: 'اكتب ردك'),
            ],
            cancelNotification: false,
          ),
        ] : null,
      )),
      payload: jsonEncode(data),
    ));

    // Foreground notifications are rendered locally (OneSignal's native
    // notification is suppressed). Add one stable Android group-summary row
    // so multiple messages collapse into a single conversation notification.
    if (isMessage) {
      final summaryId = _stableNotificationGroupId(groupKey);
      unawaited(_local.show(
        summaryId,
        title,
        body ?? 'رسائل جديدة',
        NotificationDetails(android: AndroidNotificationDetails(
          channelId, 'إشعارات الشيخة',
          channelDescription: 'ملخص رسائل المحادثة',
          importance: Importance.low,
          priority: Priority.low,
          playSound: false,
          onlyAlertOnce: true,
          groupKey: groupKey,
          setAsGroupSummary: true,
        )),
        payload: jsonEncode(data),
      ));
    }
  }

  static int _stableNotificationGroupId(String value) {
    var hash = 0;
    for (final unit in value.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return hash == 0 ? 1 : hash;
  }

  static Future<void> _replyToNotification(String? payload, String? reply) async {
    final text = (reply ?? '').trim();
    if (text.isEmpty || payload == null || payload.isEmpty) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      final data = jsonDecode(payload);
      if (data is! Map) return;
      final target = data['target']?.toString() ?? '';
      final isAdminApp = target == 'customer';
      final customerId = isAdminApp
          ? (data['customerId'] ?? data['conversationId'] ?? '').toString()
          : user.uid;
      if (customerId.isEmpty) return;
      final now = DateTime.now().toIso8601String();
      await SharedStore.save('messages', {
        'conversationId': customerId,
        'senderId': user.uid,
        'sender': isAdminApp ? 'الإدارة' : 'عميل',
        'type': 'text',
        'text': text,
        'createdAt': now,
      });
      final profile = await FirebaseFirestore.instance
          .collection('profiles').doc(user.uid).get();
      final senderName = isAdminApp
          ? 'الشيخة'
          : (profile.data()?['displayName'] ?? user.displayName ?? 'عميل').toString();
      await SharedStore.save('notifications', {
        'target': isAdminApp ? 'customer' : 'admin',
        'createdBy': user.uid,
        'customerId': customerId,
        'conversationId': customerId,
        'type': 'message',
        'title': isAdminApp ? 'الشيخة' : 'رسالة من $senderName',
        'senderName': senderName,
        'body': text,
        'createdAt': now,
        'read': false,
      });
    } catch (_) {
      // Reply failures must not interrupt notification handling.
    }
  }

  static void handleExternalTap(Map<String,dynamic> data) => _emit(data);
  static Map<String,dynamic>? takeInitialTap(){final value=_initialTap;_initialTap=null;return value;}
  static void _emit(Map<dynamic,dynamic> data){
    final normalized=data.map((key,value)=>MapEntry(key.toString(),value));
    if(_tapController.hasListener){_tapController.add(normalized);}else{_initialTap=normalized;}
  }
  static void _emitPayload(String? payload){
    if(payload==null||payload.isEmpty)return;
    try{final decoded=jsonDecode(payload);if(decoded is Map)_emit(decoded);}catch(_){}
  }
}
