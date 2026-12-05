# Плагин Flutter + исходники SDK для iOS через CocoaPods; для Swift Package Manager —
# deskus_messenger/Package.swift. Исходники SDK (Sources/deskus_messenger/sdk) кладёт tool/sync-sdk.sh.
Pod::Spec.new do |s|
  s.name             = "deskus_messenger"
  s.version          = "1.1.0"
  s.summary          = "Чат поддержки Дескуса в приложении на Flutter"
  s.homepage         = "https://github.com/andy-sklv/deskus-mobile-sdk"
  s.license          = { :type => "MIT", :file => "../LICENSE" }
  s.author           = "Deskus"
  s.source           = { :path => "." }
  s.source_files     = "deskus_messenger/Sources/deskus_messenger/**/*.swift"
  # Privacy-манифест SDK — в отчёт конфиденциальности приложения.
  s.resource_bundles = { "deskus_messenger_privacy" => ["deskus_messenger/Sources/deskus_messenger/sdk/PrivacyInfo.xcprivacy"] }
  s.dependency "Flutter"
  s.platform         = :ios, "15.0"
  s.swift_version    = "5.9"
  s.frameworks       = "WebKit", "UserNotifications"
  s.pod_target_xcconfig = { "DEFINES_MODULE" => "YES" }
end
