# @deskus/react-native-messenger

Чат поддержки Дескуса в приложении на React Native (0.73+, в Expo — с dev client).
Обёртка над нативными SDK из папок `ios` и `android` этого репозитория: их исходники
лежат внутри пакета (`ios/sdk`, `android/sdk` — кладёт `npm run sync-sdk`, он же
запускается перед упаковкой), отдельный pod и пакет Maven не нужны.

```ts
import { Deskus } from "@deskus/react-native-messenger";

Deskus.configure({ appKey: "dma_…" });                   // при запуске
await Deskus.login(tokenFromYourServer);                 // пользователь вошёл
Deskus.present();                                        // кнопка «Чат с поддержкой»
Deskus.setPushToken(token);                              // iOS — APNs (hex), Android — FCM
if (Deskus.isDeskusPush(data)) await Deskus.showPush(data); // пуш при открытом приложении
Deskus.handlePush(data);                                 // нажали на пуш — разговор из пуша
const sub = Deskus.addUnreadListener(setUnread);         // число непрочитанных
await Deskus.logout();                                   // вышел
```

Токен пользователя подписывает ваш сервер ключом из «Настройки → Каналы → Мобильные
приложения → Установка» (JWT HS256: `sub`, `exp` ≤ 30 дней, по желанию `email`, `name`, `phone`).

Установка: пакет в зависимости приложения, затем `cd ios && pod install`; Android
подключается автоматически. Для фото из камеры — `NSCameraUsageDescription` в Info.plist,
для звонков из чата — `NSMicrophoneUsageDescription`.
