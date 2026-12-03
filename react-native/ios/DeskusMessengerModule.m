#import <React/RCTBridgeModule.h>
#import <React/RCTEventEmitter.h>

// Объявления методов модуля для React Native; реализация — DeskusMessengerModule.swift.
@interface RCT_EXTERN_MODULE(DeskusMessenger, RCTEventEmitter)

RCT_EXTERN_METHOD(configure:(NSString *)appKey host:(NSString *)host)
RCT_EXTERN_METHOD(login:(NSString *)userToken resolver:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject)
RCT_EXTERN_METHOD(loginAnonymous:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject)
RCT_EXTERN_METHOD(logout:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject)
RCT_EXTERN_METHOD(present:(NSString *)ticket)
RCT_EXTERN_METHOD(setPushToken:(NSString *)token)
RCT_EXTERN_METHOD(showPush:(NSDictionary *)data resolver:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject)
RCT_EXTERN_METHOD(getUnreadCount:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject)

@end
