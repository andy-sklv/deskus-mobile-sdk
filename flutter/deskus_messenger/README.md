# deskus_messenger

Чат поддержки Дескуса в приложении на Flutter. Обёртка над нативными SDK из
`ios` и `android` этого репозитория: их исходники лежат внутри плагина
(`ios/deskus_messenger/Sources/deskus_messenger/sdk`, `android/sdk` — кладёт `tool/sync-sdk.sh`), отдельный pod и пакет
Maven не нужны.

```dart
import 'package:deskus_messenger/deskus_messenger.dart';

await Deskus.configure(appKey: 'dma_…');            // при запуске
await Deskus.login(tokenFromYourServer);            // пользователь вошёл
await Deskus.present();                             // кнопка «Чат с поддержкой»
await Deskus.setPushToken(token);                   // iOS — APNs (hex), Android — FCM
if (Deskus.isDeskusPush(data)) await Deskus.showPush(data); // пуш при открытом приложении
Deskus.handlePush(data);                            // нажали на пуш — разговор из пуша
Deskus.unread.listen((count) => …);                 // число непрочитанных
await Deskus.logout();                              // вышел
```

Токен пользователя подписывает ваш сервер ключом из «Настройки → Каналы → Мобильные
приложения → Установка» (JWT HS256: `sub`, `exp` ≤ 30 дней, по желанию `email`, `name`, `phone`).
Flutter 3.44+, iOS 15+, Android 7+ (minSdk 24). Kotlin на Android — встроенный в AGP 9, как в шаблоне плагина Flutter 3.47.
