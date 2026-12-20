#import "NHSC.h"
#import <dlfcn.h>

typedef SCDynamicStoreRef (*NHSCCreateFn)(CFAllocatorRef, CFStringRef, SCDynamicStoreCallBack, SCDynamicStoreContext *);
typedef CFPropertyListRef (*NHSCCopyValueFn)(SCDynamicStoreRef, CFStringRef);
typedef Boolean (*NHSCSetKeysFn)(SCDynamicStoreRef, CFArrayRef, CFArrayRef);
typedef CFRunLoopSourceRef (*NHSCRunLoopFn)(CFAllocatorRef, SCDynamicStoreRef, CFIndex);

static void *NHSCHandle(void) {
	static void *handle;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		handle = dlopen("/System/Library/Frameworks/SystemConfiguration.framework/SystemConfiguration", RTLD_LAZY);
	});
	return handle;
}

SCDynamicStoreRef NHSCDynamicStoreCreate(CFStringRef name, SCDynamicStoreCallBack callout,
                                         SCDynamicStoreContext *context) {
	NHSCCreateFn fn = (NHSCCreateFn)dlsym(NHSCHandle(), "SCDynamicStoreCreate");
	return fn ? fn(NULL, name, callout, context) : NULL;
}

CFPropertyListRef NHSCDynamicStoreCopyValue(SCDynamicStoreRef store, CFStringRef key) {
	NHSCCopyValueFn fn = (NHSCCopyValueFn)dlsym(NHSCHandle(), "SCDynamicStoreCopyValue");
	return fn ? fn(store, key) : NULL;
}

Boolean NHSCDynamicStoreSetNotificationKeys(SCDynamicStoreRef store, CFArrayRef keys, CFArrayRef patterns) {
	NHSCSetKeysFn fn = (NHSCSetKeysFn)dlsym(NHSCHandle(), "SCDynamicStoreSetNotificationKeys");
	return fn ? fn(store, keys, patterns) : false;
}

CFRunLoopSourceRef NHSCDynamicStoreCreateRunLoopSource(SCDynamicStoreRef store) {
	NHSCRunLoopFn fn = (NHSCRunLoopFn)dlsym(NHSCHandle(), "SCDynamicStoreCreateRunLoopSource");
	return fn ? fn(NULL, store, 0) : NULL;
}
