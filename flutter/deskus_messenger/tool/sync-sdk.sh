#!/bin/sh
# Кладёт исходники нативных SDK внутрь плагина: Flutter собирает их вместе с
# обёрткой, отдельный pod и пакет Maven не нужны. Запускать перед публикацией.
set -e
cd "$(dirname "$0")/.."
SDK=../..
rm -rf ios/deskus_messenger/Sources/deskus_messenger/sdk android/sdk
mkdir -p ios/deskus_messenger/Sources/deskus_messenger android/sdk/java/ru/deskus
cp -R "$SDK/ios/Sources/DeskusMessenger" ios/deskus_messenger/Sources/deskus_messenger/sdk
cp -R "$SDK/android/deskus-messenger/src/main/java/ru/deskus/messenger" android/sdk/java/ru/deskus/messenger
cp -R "$SDK/android/deskus-messenger/src/main/res" android/sdk/res
cp "$SDK/android/deskus-messenger/consumer-rules.pro" android/sdk/consumer-rules.pro
echo "SDK скопирован в ios/deskus_messenger/Sources/deskus_messenger/sdk и android/sdk"
