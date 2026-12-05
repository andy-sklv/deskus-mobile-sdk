/// Чат поддержки Дескуса в приложении на Flutter — обёртка над нативными SDK
/// (integrations/mobile-sdk/ios и android): то же нативное окно чата, вход и пуши.
///
/// ```dart
/// await Deskus.configure(appKey: 'dma_…');
/// await Deskus.login(tokenFromYourServer); // пользователь вошёл
/// await Deskus.present();                  // кнопка «Чат с поддержкой»
/// await Deskus.logout();                   // вышел
///
/// // По желанию: вид окна из кода главнее вкладки «Вид» в кабинете.
/// await Deskus.setAppearance(const DeskusAppearance(
///   mode: DeskusMode.chat,
///   theme: DeskusTheme.dark,
///   colors: DeskusColors(primary: '#7A4A2E'),
/// ));
/// ```
library deskus_messenger;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Вид окна: «Только чат» — сразу разговор; «Чат с разделами» — нижние вкладки.
enum DeskusMode { chat, sections }

/// Разделы окна: «Главная», «Сообщения» (есть всегда), «Помощь» (база знаний), «Контакты».
enum DeskusSection { home, messages, help, contacts }

/// Тема окна: как в системе (меняется на лету), всегда светлая или всегда тёмная.
enum DeskusTheme { system, light, dark }

/// Каким окном открывать чат: нативным (по умолчанию) или прежним веб-окном виджета.
enum DeskusRenderer { native, web }

/// Свои цвета окна, `#RRGGBB`. [primary] — шапка, свои сообщения и кнопки;
/// [background] и [text] — светлая тема; [darkBackground] и [darkText] — тёмная.
/// null — как во вкладке «Вид» в кабинете, а там — как у виджета.
class DeskusColors {
  const DeskusColors({this.primary, this.background, this.text, this.darkBackground, this.darkText});

  final String? primary;
  final String? background;
  final String? text;
  final String? darkBackground;
  final String? darkText;

  Map<String, String> toMap() => {
        if (primary != null) 'primary': primary!,
        if (background != null) 'background': background!,
        if (text != null) 'text': text!,
        if (darkBackground != null) 'darkBackground': darkBackground!,
        if (darkText != null) 'darkText': darkText!,
      };
}

/// Вид окна из кода приложения. Всё необязательное: незаданное берётся из
/// вкладки «Вид» в кабинете. Заданное здесь главнее кабинета.
class DeskusAppearance {
  const DeskusAppearance({this.mode, this.sections, this.theme, this.colors});

  final DeskusMode? mode;
  final List<DeskusSection>? sections;
  final DeskusTheme? theme;
  final DeskusColors? colors;

  Map<String, Object> toMap() => {
        if (mode != null) 'mode': mode!.name,
        if (sections != null) 'sections': sections!.map((s) => s.name).toList(),
        if (theme != null) 'theme': theme!.name,
        if (colors != null) 'colors': colors!.toMap(),
      };
}

class Deskus {
  Deskus._();

  static const MethodChannel _channel = MethodChannel('deskus_messenger');
  static const EventChannel _unread = EventChannel('deskus_messenger/unread');

  /// Ключ приложения из «Настройки → Каналы → Мобильные приложения → Установка»
  /// и адрес кабинета. Звать до остальных методов. [appearance] — вид окна из
  /// кода, [renderer] — нативное окно (по умолчанию) или прежнее веб-окно.
  static Future<void> configure({
    required String appKey,
    String host = 'https://app.deskus.ru',
    DeskusAppearance? appearance,
    DeskusRenderer renderer = DeskusRenderer.native,
  }) {
    return _channel.invokeMethod('configure', {
      'appKey': appKey,
      'host': host,
      if (appearance != null) 'appearance': appearance.toMap(),
      'renderer': renderer.name,
    });
  }

  /// Сменить вид окна на лету — открытое окно перекрашивается сразу (например,
  /// приложение сменило тему). Заменяет прежний вид из кода целиком; null —
  /// снова как во вкладке «Вид» в кабинете.
  static Future<void> setAppearance(DeskusAppearance? appearance) {
    return _channel.invokeMethod('setAppearance', {'appearance': appearance?.toMap()});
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
  /// [appearance] — вид только для этого окна.
  static Future<void> present({String? ticket, DeskusAppearance? appearance}) =>
      _channel.invokeMethod('present', {'ticket': ticket, if (appearance != null) 'appearance': appearance.toMap()});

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
