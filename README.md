<p align="center">
  <a href="https://deskus.ru">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="assets/logo-dark.svg">
      <img src="assets/logo.svg" alt="Дескус" height="44">
    </picture>
  </a>
</p>

<h1 align="center">Чат поддержки в вашем мобильном приложении</h1>

<p align="center">
  SDK <a href="https://deskus.ru">Дескуса</a> для iOS, Android, React Native и Flutter:<br>
  пользователь пишет в поддержку, не выходя из приложения, а о новых ответах узнаёт из уведомлений.
</p>

<p align="center">
  <a href="https://deskus.ru"><b>Сайт</b></a> ·
  <a href="https://app.deskus.ru"><b>Кабинет</b></a> ·
  <a href="https://help.deskus.ru/nastrojki/kanaly/mobile-apps"><b>Справка</b></a> ·
  <a href="https://developer.deskus.ru"><b>API</b></a> ·
  <a href="https://deskus.ru/changelog"><b>Что нового</b></a>
</p>

<p align="center">
  <a href="https://github.com/andy-sklv/deskus-mobile-sdk/releases"><img src="https://img.shields.io/github/v/release/andy-sklv/deskus-mobile-sdk?label=%D0%B2%D0%B5%D1%80%D1%81%D0%B8%D1%8F" alt="Версия"></a>
  <img src="https://img.shields.io/badge/iOS-15%2B-black?logo=apple" alt="iOS 15+">
  <img src="https://img.shields.io/badge/Android-7%2B-3DDC84?logo=android&logoColor=white" alt="Android 7+">
  <img src="https://img.shields.io/badge/React%20Native-0.73%2B-61DAFB?logo=react&logoColor=black" alt="React Native 0.73+">
  <img src="https://img.shields.io/badge/Flutter-3.44%2B-02569B?logo=flutter" alt="Flutter 3.44+">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT"></a>
</p>

---

<table>
  <tr>
    <td width="300" align="center" valign="top">
      <img src="assets/chat-ios.png" alt="Окно чата поддержки в приложении" width="276">
    </td>
    <td valign="top">

### Что получает ваше приложение

- **Окно чата — ваш виджет Дескуса.** То же оформление, приветствие, график работы,
  статьи базы знаний, вложения и звонок в поддержку. Своих экранов рисовать не нужно.
- **Пользователь без отдельного входа.** Вошедшего в приложение узнаёт ваш сервер,
  его переписка общая на всех телефонах и в портале клиента. Без входа можно писать
  анонимно — или только после входа, как решите.
- **Уведомления о новых ответах** — от имени вашего приложения. Нажатие открывает
  тот разговор, в котором ответили.
- **Число непрочитанных** — для значка на кнопке чата.
- **Обращения в общей очереди.** Сообщения из приложения приходят операторам в
  тикеты Дескуса вместе с почтой, мессенджерами и сайтом.
- **Готово к App Store** — privacy-манифест внутри.

SDK в бете: он работает, а мы продолжаем его развивать.

  </td>
  </tr>
</table>

## Содержание

- [Перед началом](#перед-началом)
- [Установка](#установка)
- [Быстрый старт](#быстрый-старт)
- [Кто пишет в поддержку](#кто-пишет-в-поддержку)
- [Уведомления](#уведомления)
- [Конфиденциальность в App Store и Google Play](#конфиденциальность-в-app-store-и-google-play)
- [Примеры и разработка](#примеры-и-разработка)
- [Полезные ссылки](#полезные-ссылки)

| Папка | Что там | Требования |
|---|---|---|
| [`ios/`](ios) | Swift Package `DeskusMessenger` и пример «Зерно» | iOS 15+, Xcode 16+ |
| [`android/`](android) | библиотека `deskus-messenger` и пример «Зерно» | Android 7+ (minSdk 24), JDK 17 |
| [`react-native/`](react-native) | пакет `@deskus/react-native-messenger` | React Native 0.73+ |
| [`flutter/deskus_messenger/`](flutter/deskus_messenger) | плагин `deskus_messenger` | Flutter 3.44+ |

## Перед началом

Нужна компания в Дескусе — [зарегистрируйтесь](https://app.deskus.ru/signup) или войдите в
[кабинет](https://app.deskus.ru). Затем «Настройки → Каналы → Мобильные приложения» →
«Добавить приложение». Там же:

- **ключ приложения** `dma_…` — его передаёте в `configure`, он не секрет;
- **ключ подписи** — им ваш сервер подписывает токен пользователя; держите его только на сервере;
- **ключи пушей** — `.p8` Apple и сервисный аккаунт Firebase;
- **«Проверить токен»** — вставьте токен с сервера и убедитесь, что Дескус его принимает.

Подробно, со всеми настройками — в статье справки
[«Чат поддержки в вашем мобильном приложении»](https://help.deskus.ru/nastrojki/kanaly/mobile-apps).

## Установка

**iOS — Swift Package Manager.** Xcode → File → Add Package Dependencies →
`https://github.com/andy-sklv/deskus-mobile-sdk`, правило «Up to Next Major Version» от
`1.0.0`, продукт `DeskusMessenger`.

**Android — через JitPack** [![JitPack](https://jitpack.io/v/andy-sklv/deskus-mobile-sdk.svg)](https://jitpack.io/#andy-sklv/deskus-mobile-sdk)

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

**Flutter**

```yaml
dependencies:
  deskus_messenger:
    git:
      url: https://github.com/andy-sklv/deskus-mobile-sdk.git
      ref: 1.0.0
      path: flutter/deskus_messenger
```

**React Native**

```bash
npm install https://github.com/andy-sklv/deskus-mobile-sdk/releases/download/1.0.0/deskus-react-native-messenger-1.0.0.tgz
cd ios && pod install
```

Android в React Native подключается автоматически.

## Быстрый старт

<details open>
<summary><b>iOS — Swift</b></summary>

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

В Info.plist: `NSCameraUsageDescription` и `NSPhotoLibraryUsageDescription` — для фото во
вложениях, `NSMicrophoneUsageDescription` — для звонка в поддержку из чата.

</details>

<details>
<summary><b>Android — Kotlin</b></summary>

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

</details>

<details>
<summary><b>React Native</b></summary>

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

</details>

<details>
<summary><b>Flutter</b></summary>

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

</details>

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

Переписка вошедшего пользователя общая на всех его телефонах и в
[портале клиента](https://deskus.ru/portal), если он у вас подключён. После выхода из
приложения вызовите `logout` — его переписка и уведомления больше не придут на этот телефон.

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

## Примеры и разработка

Приложение «Зерно» — обжарка кофе с кнопкой «Чат с поддержкой»:

- iOS — `ios/Example/ZernoExample.xcodeproj`; ключ, адрес и демо-токен — в
  `ios/Example/Local.xcconfig` (образец — `Config.xcconfig`, свой файл не коммитьте);
- Android — модуль `android/example`; ключ, адрес и демо-токен — в `android/local.properties`:
  `deskus.appKey`, `deskus.host`, `deskus.demoToken`.

```bash
xcodebuild -scheme DeskusMessenger -destination 'platform=iOS Simulator,name=iPhone 17' test
cd android && ./gradlew :deskus-messenger:testDebugUnitTest :example:assembleDebug
```

Пакеты React Native и Flutter несут копию нативных SDK: после правок в `ios/` или
`android/` обновите её — `npm run sync-sdk` в `react-native/` и
`sh flutter/deskus_messenger/tool/sync-sdk.sh`. История версий — в [CHANGELOG](CHANGELOG.md).

## Полезные ссылки

| | |
|---|---|
| [deskus.ru](https://deskus.ru) | сайт Дескуса: хелпдеск для общения с клиентами |
| [app.deskus.ru](https://app.deskus.ru) | кабинет — здесь настраиваются приложения, виджет и операторы |
| [Справка: чат в мобильном приложении](https://help.deskus.ru/nastrojki/kanaly/mobile-apps) | все настройки раздела «Мобильные приложения» по шагам |
| [Виджет на сайт](https://deskus.ru/widget) | тот же чат — на вашем сайте |
| [Портал клиента](https://deskus.ru/portal) | раздел помощи в личном кабинете вашего сервиса |
| [developer.deskus.ru](https://developer.deskus.ru) | API Дескуса: тикеты, клиенты, вебхуки |
| [Что нового](https://deskus.ru/changelog) | все версии Дескуса |

Вопросы и ошибки SDK — в [Issues](https://github.com/andy-sklv/deskus-mobile-sdk/issues)
или в чат поддержки на [deskus.ru](https://deskus.ru).

---

<p align="center">
  Лицензия <a href="LICENSE">MIT</a> · Сделано командой <a href="https://deskus.ru">Дескуса</a>
</p>
