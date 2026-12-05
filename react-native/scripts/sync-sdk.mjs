// Кладёт исходники нативных SDK внутрь пакета: React Native собирает их вместе с
// обёрткой, отдельный pod и пакет Maven не нужны. Запускается перед упаковкой.
import { cpSync, mkdirSync, rmSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const sdk = join(root, "..");

const copies = [
  [join(sdk, "ios/Sources/DeskusMessenger"), join(root, "ios/sdk")],
  [join(sdk, "android/deskus-messenger/src/main/java/ru/deskus/messenger"), join(root, "android/sdk/java/ru/deskus/messenger")],
  [join(sdk, "android/deskus-messenger/src/main/res"), join(root, "android/sdk/res")],
  // Правила ProGuard SDK: мосты JavaScript и окна чата (их открывают по имени класса).
  [join(sdk, "android/deskus-messenger/consumer-rules.pro"), join(root, "android/sdk/consumer-rules.pro")],
];
for (const [from, to] of copies) {
  rmSync(to, { recursive: true, force: true });
  mkdirSync(dirname(to), { recursive: true });
  cpSync(from, to, { recursive: true });
}
console.log("SDK скопирован в ios/sdk и android/sdk");
