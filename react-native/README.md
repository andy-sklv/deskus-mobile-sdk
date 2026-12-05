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

Окно чата — нативное (с версии 1.1.0). Вид настраивается в кабинете («Настройки → Каналы →
Мобильные приложения», вкладка «Вид») или из кода — заданное в коде главнее:

```ts
Deskus.configure({ appKey: "dma_…", appearance: { mode: "chat", theme: "system", colors: { primary: "#7A4A2E" } } });
Deskus.setAppearance({ mode: "chat", theme: "dark", colors: { primary: "#7A4A2E" } }); // null — как в кабинете
Deskus.present("T-1042", { theme: "light" });            // вид только этого окна
```

`mode` — `chat` («Только чат») или `sections` (вкладки `home`, `messages`, `help`,
`contacts` в `sections`); `theme` — `system`, `light`, `dark`; `colors` — `primary`,
`background`, `text`, `darkBackground`, `darkText` (`#RRGGBB`). Прежнее окно виджета —
`renderer: "web"` в `configure`.

Токен пользователя подписывает ваш сервер ключом из «Настройки → Каналы → Мобильные
приложения → Установка» (JWT HS256: `sub`, `exp` ≤ 30 дней, по желанию `email`, `name`, `phone`).

Установка: пакет в зависимости приложения, затем `cd ios && pod install`; Android
подключается автоматически. Нативное окно на Android — на Compose: плагин компилятора
Compose пакет подключает сам, той же версии, что Kotlin приложения (`kotlinVersion`
корневого проекта, иначе 2.1.20). Для фото из камеры — `NSCameraUsageDescription` в Info.plist,
для звонков из чата — `NSMicrophoneUsageDescription`.
