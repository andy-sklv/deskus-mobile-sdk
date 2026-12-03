require "json"

package = JSON.parse(File.read(File.join(__dir__, "package.json")))

# Обёртка React Native + исходники SDK для iOS (ios/sdk, кладёт scripts/sync-sdk.mjs).
Pod::Spec.new do |s|
  s.name         = "deskus-react-native-messenger"
  s.version      = package["version"]
  s.summary      = package["description"]
  s.homepage     = "https://github.com/andy-sklv/deskus-mobile-sdk"
  s.license      = { :type => "MIT", :file => "LICENSE" }
  s.authors      = "Deskus"
  s.platforms    = { :ios => "15.0" }
  s.source       = { :git => "https://github.com/andy-sklv/deskus-mobile-sdk.git", :tag => s.version.to_s }
  s.source_files = "ios/**/*.{h,m,mm,swift}"
  # Privacy-манифест SDK (ios/sdk/PrivacyInfo.xcprivacy) — в отчёт конфиденциальности приложения.
  s.resource_bundles = { "DeskusMessengerPrivacy" => ["ios/sdk/PrivacyInfo.xcprivacy"] }
  s.swift_version = "5.9"
  s.frameworks   = "WebKit", "UserNotifications"

  if respond_to?(:install_modules_dependencies, true)
    install_modules_dependencies(s)
  else
    s.dependency "React-Core"
  end
end
