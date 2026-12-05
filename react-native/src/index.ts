import { NativeEventEmitter, NativeModules, Platform } from "react-native";

/**
 * Чат поддержки Дескуса в приложении на React Native — обёртка над нативными
 * SDK (integrations/mobile-sdk/ios и android): то же окно чата, вход и пуши.
 *
 *   Deskus.configure({ appKey: "dma_…" });
 *   await Deskus.login(tokenFromYourServer);   // пользователь вошёл
 *   Deskus.present();                          // кнопка «Чат с поддержкой»
 *   await Deskus.logout();                     // вышел
 *
 * Окно чата — нативное (SDK 1.1.0). Вид настраивается в кабинете («Настройки →
 * Каналы → Мобильные приложения», вкладка «Вид») или из кода — `appearance` в
 * `configure` / `present` и `setAppearance` на лету; заданное в коде главнее.
 */

type NativeDeskus = {
  configure(appKey: string, host: string, appearance: DeskusAppearance | null, renderer: DeskusRenderer | null): void;
  setAppearance(appearance: DeskusAppearance | null): void;
  login(userToken: string): Promise<void>;
  loginAnonymous(): Promise<void>;
  logout(): Promise<void>;
  present(ticket: string | null, appearance: DeskusAppearance | null): void;
  setPushToken(token: string): void;
  showPush(data: Record<string, string>): Promise<boolean>;
  getUnreadCount(): Promise<number>;
  addListener(eventName: string): void;
  removeListeners(count: number): void;
};

const LINK_ERROR =
  "Deskus: нативный модуль не подключён. iOS — `cd ios && pod install`, Android — пересоберите приложение. В Expo нужен dev client (не Expo Go).";

const Native: NativeDeskus = NativeModules.DeskusMessenger
  ? (NativeModules.DeskusMessenger as NativeDeskus)
  : (new Proxy({}, { get() { throw new Error(LINK_ERROR); } }) as NativeDeskus);

const UNREAD_EVENT = "DeskusUnread";

/** Вкладки окна «Чат с разделами»; «Сообщения» есть всегда. */
export type DeskusSection = "home" | "messages" | "help" | "contacts";

/**
 * Вид окна чата. Заданное здесь главнее настроек кабинета, незаданное берётся
 * из кабинета. Цвета — `#RRGGBB`; поверхности, рамки и пузыри SDK выводит сам.
 */
export type DeskusAppearance = {
  /** "chat" — «Только чат»: сразу разговор (или список, если их несколько); "sections" — нижние вкладки. */
  mode?: "chat" | "sections";
  /** Какие вкладки и в каком порядке (для "sections"). */
  sections?: DeskusSection[];
  /** "system" — как в системе, на лету; "light"; "dark". */
  theme?: "system" | "light" | "dark";
  colors?: {
    /** Шапка, свои сообщения и кнопки. */
    primary?: string;
    /** Фон и текст светлой темы. */
    background?: string;
    text?: string;
    /** Фон и текст тёмной темы. */
    darkBackground?: string;
    darkText?: string;
  };
};

/** "native" — нативное окно (по умолчанию); "web" — прежнее окно виджета, как в 1.0. */
export type DeskusRenderer = "native" | "web";

export type DeskusOptions = {
  /** Ключ приложения из «Настройки → Каналы → Мобильные приложения → Установка». */
  appKey: string;
  /** Адрес кабинета; по умолчанию https://app.deskus.ru. */
  host?: string;
  /** Вид окна из кода — главнее кабинета. */
  appearance?: DeskusAppearance | null;
  /** Какое окно открывать; по умолчанию нативное. */
  renderer?: DeskusRenderer;
};

/** Данные пуша: userInfo на iOS или data сообщения FCM на Android. */
export type DeskusPushData = Record<string, unknown>;

function ticketOf(data: DeskusPushData): string | null {
  const nested = data.deskus;
  if (nested && typeof nested === "object") {
    const ticket = (nested as Record<string, unknown>).ticket;
    return typeof ticket === "string" ? ticket : null;
  }
  return typeof data.deskus_ticket === "string" ? data.deskus_ticket : null;
}

export const Deskus = {
  configure(options: DeskusOptions) {
    Native.configure(options.appKey, options.host ?? "https://app.deskus.ru", options.appearance ?? null, options.renderer ?? null);
  },

  /**
   * Поменять вид окна на лету — например, в приложении сменили тему: открытое
   * окно перекрасится сразу. Заменяет прежний вид из кода целиком; `null` —
   * снова как в кабинете.
   */
  setAppearance(appearance: DeskusAppearance | null) {
    Native.setAppearance(appearance ?? null);
  },

  /**
   * Вошёл пользователь приложения. Токен — JWT (HS256), подписанный вашим
   * сервером: `sub` — id пользователя, обязательно `exp` (не дальше 30 дней),
   * по желанию `email`, `name`, `phone`.
   */
  login(userToken: string): Promise<void> {
    return Native.login(userToken);
  },

  /** Анонимный пользователь — пишет как посетитель сайта. `present()` входит так сам. */
  loginAnonymous(): Promise<void> {
    return Native.loginAnonymous();
  },

  /** Пользователь вышел: его переписка и пуши больше не на этом телефоне. */
  logout(): Promise<void> {
    return Native.logout();
  },

  /**
   * Открыть чат поддержки. `ticket` — номер обращения (`T-1042`): сразу этот
   * разговор. `appearance` — вид только этого окна, поверх вида из `configure`.
   */
  present(ticket?: string | null, appearance?: DeskusAppearance | null) {
    Native.present(ticket ?? null, appearance ?? null);
  },

  /**
   * Токен пушей: на iOS — токен APNs строкой шестнадцатеричных байтов
   * (например, messaging().getAPNSToken()), на Android — токен FCM.
   */
  setPushToken(token: string) {
    Native.setPushToken(token);
  },

  /** Это пуш Дескуса? Остальные пуши приложение обрабатывает само. */
  isDeskusPush(data: DeskusPushData | null | undefined): boolean {
    if (!data) return false;
    return data.deskus === "1" || (typeof data.deskus === "object" && data.deskus !== null);
  },

  /**
   * Пуш Дескуса пришёл, пока приложение открыто. Android: показать уведомление
   * (каналом SDK). iOS: уведомление показывает система, здесь только обновим счётчик.
   */
  async showPush(data: DeskusPushData): Promise<boolean> {
    if (!Deskus.isDeskusPush(data)) return false;
    if (Platform.OS === "android") {
      const flat = Object.fromEntries(Object.entries(data).map(([key, value]) => [key, String(value)]));
      return Native.showPush(flat);
    }
    await Deskus.getUnreadCount();
    return true;
  },

  /** Нажали на пуш Дескуса — открыть чат на разговоре из пуша. `false` — пуш не наш. */
  handlePush(data: DeskusPushData | null | undefined): boolean {
    if (!data || !Deskus.isDeskusPush(data)) return false;
    Deskus.present(ticketOf(data));
    return true;
  },

  /** Сколько ответов поддержки пользователь ещё не прочитал. */
  getUnreadCount(): Promise<number> {
    return Native.getUnreadCount();
  },

  /** Подписка на число непрочитанных; вернёт отписку. */
  addUnreadListener(listener: (unread: number) => void): { remove(): void } {
    const emitter = new NativeEventEmitter(NativeModules.DeskusMessenger);
    const subscription = emitter.addListener(UNREAD_EVENT, (event: { unread?: number }) => listener(Number(event?.unread ?? 0)));
    return { remove: () => subscription.remove() };
  },
};

export default Deskus;
