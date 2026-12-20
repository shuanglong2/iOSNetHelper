#import <Foundation/Foundation.h>
#import <SystemConfiguration/SystemConfiguration.h>
#import <notify.h>
#import <signal.h>
#import "NHCommon.h"
#import "NHEngine.h"

static dispatch_source_t gTimer;
static SCDynamicStoreRef gStore;

static void NHHandleSignal(int sig) {
	(void)sig;
	[NHEngine restoreIfNeeded];
	exit(0);
}

static void NHStoreCallback(SCDynamicStoreRef store, CFArrayRef changedKeys, void *info) {
	(void)store;
	(void)changedKeys;
	(void)info;
	[NHEngine evaluateAndApply];
}

int main(int argc, char *argv[]) {
	(void)argc;
	(void)argv;
	@autoreleasepool {
		signal(SIGTERM, NHHandleSignal);
		signal(SIGINT, NHHandleSignal);

		int reloadToken = 0;
		notify_register_dispatch(NH_NOTIFY_RELOAD, &reloadToken, dispatch_get_main_queue(), ^(int token) {
			(void)token;
			[NHEngine evaluateAndApply];
		});

		int networkToken = 0;
		notify_register_dispatch("com.apple.system.config.network_change", &networkToken, dispatch_get_main_queue(),
		                         ^(int token) {
			                         (void)token;
			                         [NHEngine evaluateAndApply];
		                         });

		SCDynamicStoreContext context = {0, NULL, NULL, NULL, NULL};
		gStore = SCDynamicStoreCreate(NULL, CFSTR("com.shuanglong2.iosnethelper.daemon"), NHStoreCallback, &context);
		if (gStore) {
			NSArray *keys = @[
				@"State:/Network/Global/IPv4", @"State:/Network/Interface/en0/IPv4",
				@"State:/Network/Interface/en0/AirPort"
			];
			SCDynamicStoreSetNotificationKeys(gStore, (__bridge CFArrayRef)keys, NULL);
			CFRunLoopSourceRef source = SCDynamicStoreCreateRunLoopSource(NULL, gStore, 0);
			if (source) {
				CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopDefaultMode);
				CFRelease(source);
			}
		}

		gTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
		dispatch_source_set_timer(gTimer, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), 2 * NSEC_PER_SEC,
		                          500 * NSEC_PER_MSEC);
		dispatch_source_set_event_handler(gTimer, ^{
			[NHEngine evaluateAndApply];
		});
		dispatch_resume(gTimer);

		[NHEngine evaluateAndApply];
		CFRunLoopRun();
	}
	return 0;
}
