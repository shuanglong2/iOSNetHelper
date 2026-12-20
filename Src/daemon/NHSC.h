#pragma once

#import <Foundation/Foundation.h>
#import <SystemConfiguration/SystemConfiguration.h>

SCDynamicStoreRef NHSCDynamicStoreCreate(CFStringRef name, SCDynamicStoreCallBack callout,
                                         SCDynamicStoreContext *context);
CFPropertyListRef NHSCDynamicStoreCopyValue(SCDynamicStoreRef store, CFStringRef key);
Boolean NHSCDynamicStoreSetNotificationKeys(SCDynamicStoreRef store, CFArrayRef keys, CFArrayRef patterns);
CFRunLoopSourceRef NHSCDynamicStoreCreateRunLoopSource(SCDynamicStoreRef store);
