/// Чат поддержки Дескуса в приложении на Flutter — обёртка над нативными SDK
/// (integrations/mobile-sdk/ios и android): то же окно чата, вход и пуши.
///
/// ```dart
/// await Deskus.configure(appKey: 'dma_…');
/// await Deskus.login(tokenFromYourServer); // пользователь вошёл
/// await Deskus.present();                  // кнопка «Чат с поддержкой»
/// await Deskus.logout();                   // вышел
/// ```
library deskus_messenger;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class Deskus {
  Deskus._();

  static const MethodChannel _channel = MethodChannel('deskus_messenger');
  static const EventChannel _unread = EventChannel('deskus_messenger/unread');

  /// Ключ приложения из «Настройки → Каналы → Мобильные приложения → Установка»
  /// и адрес кабинета. Звать до остальных методов.
  static Future<void> configure({required String appKey, String host = 'https://app.deskus.ru'}) {
    return _channel.invokeMethod('configure', {'appKey': appKey, 'host': host});
  }

  /// Вошёл пользователь приложения. Токен — JWT (HS256), подписанный вашим
  /// сервером: `sub` — id пользователя, обязательно `exp` (не дальше 30 дней),
  /// по желанию `email`, `name`, `phone`.
  static Future<void> login(String userToken) => _channel.invokeMethod('login', {'userToken': userToken});

  /// Анонимный пользователь — пишет как посетитель сайта. [present] входит так сам.
  static Future<void> loginAnonymous() => _channel.invokeMethod('loginAnonymous');

  /// Пользователь вышел: его переписка и пуши больше не на этом телефоне.
  static Future<void> logout() => _channel.invokeMethod('logout');

  /// Открыть чат поддержки. [ticket] — номер обращения (`T-1042`): сразу этот разговор.
  static Future<void> present({String? ticket}) => _channel.invokeMethod('present', {'ticket': ticket});

  /// Токен пушей: на iOS — токен APNs строкой шестнадцатеричных байтов, на Android — токен FCM.
  static Future<void> setPushToken(String token) => _channel.invokeMethod('setPushToken', {'token': token});

  /// Это пуш Дескуса? Остальные пуши приложение обрабатывает само.
  static bool isDeskusPush(Map<String, dynamic>? data) {
    if (data == null) return false;
    final deskus = data['deskus'];
    return deskus == '1' || deskus is Map;
  }

  /// Пуш Дескуса пришёл, пока приложение открыто. Android: показать уведомление
  /// каналом SDK. iOS: уведомление показывает система, здесь — только счётчик.
  static Future<bool> showPush(Map<String, dynamic> data) async {
    if (!isDeskusPush(data)) return false;
    if (defaultTargetPlatform == TargetPlatform.android) {
      final flat = data.map((key, value) => MapEntry(key, '$value'));
      return await _channel.invokeMethod<bool>('showPush', {'data': flat}) ?? false;
    }
    await unreadCount();
    return true;
  }

  /// Нажали на пуш Дескуса — открыть чат на разговоре из пуша. `false` — пуш не наш.
  static bool handlePush(Map<String, dynamic>? data) {
    if (data == null || !isDeskusPush(data)) return false;
    final nested = data['deskus'];
    final ticket = nested is Map ? nested['ticket'] as String? : data['deskus_ticket'] as String?;
    present(ticket: ticket);
    return true;
  }

  /// Сколько ответов поддержки пользователь ещё не прочитал.
  static Future<int> unreadCount() async => await _channel.invokeMethod<int>('unreadCount') ?? 0;

  /// Число непрочитанных — потоком, пока есть подписчики.
  static Stream<int> get unread => _unread.receiveBroadcastStream().map((value) => (value as num?)?.toInt() ?? 0);
}
