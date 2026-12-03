// Автоподключение: модуль Android — пакет ru.deskus.messenger.rn, iOS — podspec в корне.
module.exports = {
  dependency: {
    platforms: {
      android: {
        packageImportPath: "import ru.deskus.messenger.rn.DeskusMessengerPackage;",
        packageInstance: "new DeskusMessengerPackage()",
      },
    },
  },
};
