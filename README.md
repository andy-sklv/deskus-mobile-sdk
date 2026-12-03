# Дескус Messenger — чат поддержки в мобильном приложении

SDK встраивает чат поддержки [Дескуса](https://deskus.ru) (Deskus) в ваше приложение для
iPhone и Android: пользователь пишет в поддержку, не выходя из приложения, а о новых
ответах узнаёт из уведомлений. Окно чата — ваш виджет Дескуса: то же оформление,
приветствие, график работы, статьи базы знаний, вложения и звонок.

SDK в бете: он работает, а мы продолжаем его развивать. Лицензия — [MIT](LICENSE).

| Папка | Что там | Требования |
|---|---|---|
| [`ios/`](ios) | Swift Package `DeskusMessenger` и пример «Зерно» | iOS 15+, Xcode 16+ |
| [`android/`](android) | библиотека `deskus-messenger` и пример «Зерно» | Android 7+ (minSdk 24), JDK 17 |
| [`react-native/`](react-native) | пакет `@deskus/react-native-messenger` | React Native 0.73+ |
| [`flutter/deskus_messenger/`](flutter/deskus_messenger) | плагин `deskus_messenger` | Flutter 3.44+ |

## Перед началом

В кабинете Дескуса откройте «Настройки → Каналы → Мобильные приложения» и добавьте
приложение. Там же:

- **ключ приложения** `dma_…` — его передаёте в `configure`;
- **ключ подписи** — им ваш сервер подписывает токен пользователя (держите его только
  на сервере);
- ключи пушей: `.p8` Apple и сервисный аккаунт Firebase — уведомления о новых ответах
  приходят от имени вашего приложения;
- «Проверка входа» — вставьте токен и убедитесь, что Дескус его принимает.

## Установка

**iOS — Swift Package Manager.** Xcode → File → Add Package Dependencies →
`https://github.com/andy-sklv/deskus-mobile-sdk`, правило «Up to Next Major Version» от `1.0.0`,
продукт `DeskusMessenger`.

**Android — через JitPack.**

```kotlin
// settings.gradle.kts
dependencyResolutionManagement {
    repositories {
        google()
        mavenCentral()
        maven("https://jitpack.io")
    }
}

// app/build.gradle.kts
dependencies {
    implementation("com.github.andy-sklv:deskus-mobile-sdk:1.0.0")
}
```

**Flutter.**

```yaml
dependencies:
  deskus_messenger:
    git:
      url: https://github.com/andy-sklv/deskus-mobile-sdk.git
      ref: 1.0.0
      path: flutter/deskus_messenger
```

**React Native.**

```bash
npm install https://github.com/andy-sklv/deskus-mobile-sdk/releases/download/1.0.0/deskus-react-native-messenger-1.0.0.tgz
cd ios && pod install
```

Android в React Native подключается автоматически.

## Быстрый старт

### iOS

```swift
import DeskusMessenger

Deskus.configure(appKey: "dma_…")                 // при запуске
try await Deskus.login(userToken: token)           // пользователь вошёл
Deskus.present()                                   // кнопка «Чат с поддержкой»
Deskus.setDeviceToken(deviceToken)                 // токен APNs
Deskus.handlePush(userInfo)                        // нажали на уведомление — откроется его разговор
let unread = await Deskus.unreadCount()            // + уведомление Deskus.unreadCountDidChange
await Deskus.logout()                              // пользователь вышел
```

В Info.plist: `NSCameraUsageDescription` и `NSPhotoLibraryUsageDescription` — для фото
во вложениях, `NSMicrophoneUsageDescription` — для звонка в поддержку из чата.

### Android

```kotlin
Deskus.configure(this, appKey = "dma_…")                    // Application.onCreate
lifecycleScope.launch { Deskus.login(userToken = token) }   // пользователь вошёл
Deskus.present(activity)                                    // кнопка «Чат с поддержкой»
Deskus.setPushToken(token)                                  // FirebaseMessagingService.onNewToken
if (Deskus.isDeskusPush(message.data)) Deskus.showPush(this, message.data) // onMessageReceived
Deskus.handleIntent(activity, intent)                       // нажали на уведомление при закрытом приложении
Deskus.unread                                               // StateFlow<Int> непрочитанных
lifecycleScope.launch { Deskus.logout() }                   // пользователь вышел
```

Библиотека не тянет Firebase: токен и данные пуша приложение передаёт само. Канал
уведомлений `deskus_support` («Ответы поддержки») SDK создаёт в `configure`.

### React Native

```ts
import { Deskus } from "@deskus/react-native-messenger";

Deskus.configure({ appKey: "dma_…" });
await Deskus.login(tokenFromYourServer);
Deskus.present();
Deskus.setPushToken(token);                                 // iOS — APNs (hex), Android — FCM
if (Deskus.isDeskusPush(data)) await Deskus.showPush(data);
Deskus.handlePush(data);
const sub = Deskus.addUnreadListener(setUnread);
await Deskus.logout();
```

### Flutter

```dart
import 'package:deskus_messenger/deskus_messenger.dart';

await Deskus.configure(appKey: 'dma_…');
await Deskus.login(tokenFromYourServer);
await Deskus.present();
await Deskus.setPushToken(token);                           // iOS — APNs (hex), Android — FCM
if (Deskus.isDeskusPush(data)) await Deskus.showPush(data);
Deskus.handlePush(data);
Deskus.unread.listen((count) => …);
await Deskus.logout();
```

Адрес кабинета по умолчанию — `https://app.deskus.ru`; другой передаётся в `configure`
параметром `host`.

## Кто пишет в поддержку

Без входа пользователь пишет анонимно, как посетитель сайта (в настройках приложения это
можно запретить: «Только вошедшие пользователи»). Вошедшего пользователя узнаёт ваш
сервер: он подписывает токен — JWT HS256 ключом подписи приложения.

| Поле | |
|---|---|
| `sub` | id пользователя в вашей системе — обязательно |
| `exp` | срок действия, не дальше 30 дней — обязательно |
| `email`, `name`, `phone` | по желанию: попадут в карточку клиента |

```js
// Node.js, пакет jsonwebtoken
const token = jwt.sign({ sub: user.id, email: user.email, name: user.name }, APP_SIGNING_KEY, {
  algorithm: "HS256",
  expiresIn: "30d",
});
```

Переписка вошедшего пользователя общая на всех его телефонах и в портале клиента
Дескуса, если он у вас подключён. После выхода из приложения вызовите `logout` — его
переписка и уведомления больше не придут на этот телефон.

## Уведомления

Дескус отправляет уведомление о новом ответе поддержки, если пользователь не прочитал его
в открытом окне чата. В уведомлении — номер обращения: `handlePush` / `handleIntent`
открывают чат сразу на этом разговоре. Число непрочитанных можно показать на кнопке чата.

## Конфиденциальность в App Store и Google Play

В SDK для iOS есть privacy-манифест [`PrivacyInfo.xcprivacy`](ios/Sources/DeskusMessenger/PrivacyInfo.xcprivacy):
Xcode кладёт его в отчёт приложения (Product → Archive → Generate Privacy Report), пакеты
React Native и Flutter несут ту же копию. Слежки (tracking) нет, все данные — для работы
чата поддержки и связаны с пользователем. В App Store Connect → App Privacy укажите:

| Что | Тип в App Store | Откуда |
|---|---|---|
| Имя, почта, телефон | Contact Info: Name, Email Address, Phone Number | токен приложения, форма контактов в чате |
| Id пользователя | Identifiers: User ID | `sub` из токена |
| Id установки и токен пушей | Identifiers: Device ID | SDK |
| Сообщения | User Content: Customer Support | чат |
| Вложения | User Content: Photos or Videos, Other User Content | чат |
| Запись звонка | User Content: Audio Data | звонок из чата, если запись включена |
| Модель, версия системы и приложения, язык | Diagnostics: Other Diagnostic Data | SDK, видит оператор поддержки |

API с обязательной причиной — только UserDefaults (`CA92.1`): запасной id установки, когда
Keychain недоступен. В Google Play те же данные и цель (работа приложения, без рекламы и
передачи третьим лицам) указываются в форме Data safety.

## Примеры

Приложение «Зерно» — обжарка кофе с кнопкой «Чат с поддержкой»:

- iOS — `ios/Example/ZernoExample.xcodeproj`; ключ, адрес и демо-токен — в
  `ios/Example/Local.xcconfig` (образец — `Config.xcconfig`, свой файл не коммитьте);
- Android — модуль `android/example`; ключ, адрес и демо-токен — в `android/local.properties`:
  `deskus.appKey`, `deskus.host`, `deskus.demoToken`.

## Сборка и тесты

```bash
xcodebuild -scheme DeskusMessenger -destination 'platform=iOS Simulator,name=iPhone 17' test
cd android && ./gradlew :deskus-messenger:testDebugUnitTest :example:assembleDebug
```

Пакеты React Native и Flutter несут копию нативных SDK: после правок в `ios/` или
`android/` обновите её — `npm run sync-sdk` в `react-native/` и
`sh flutter/deskus_messenger/tool/sync-sdk.sh`.

Вопросы и ошибки — в Issues этого репозитория или в поддержку Дескуса.
