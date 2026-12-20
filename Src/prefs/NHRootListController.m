#import "NHRootListController.h"
#import "NHCommon.h"
#import <Preferences/PSSpecifier.h>
#import <notify.h>
#import <rootless.h>
#import <spawn.h>

@implementation NHRootListController

- (NSArray *)specifiers {
	if (!_specifiers) {
		_specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
	}
	return _specifiers;
}

- (NSString *)prefsPath {
	return ROOT_PATH_NS(@"/var/mobile/Library/Preferences/" NH_PREFS_DOMAIN ".plist");
}

- (NSMutableDictionary *)mutablePrefs {
	NSMutableDictionary *dict = [[NSMutableDictionary alloc] initWithContentsOfFile:[self prefsPath]];
	if (!dict) {
		dict = [@{
			@"enabled" : @NO,
			@"requireLocalMatch" : @YES,
			@"network" : @NH_DEFAULT_NETWORK,
			@"prefix" : @NH_DEFAULT_PREFIX,
			@"gateway" : @NH_DEFAULT_GATEWAY,
			@"ssid" : @"",
			@"interface" : @NH_DEFAULT_INTERFACE
		} mutableCopy];
	}
	return dict;
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
	NSDictionary *prefs = [self mutablePrefs];
	NSString *key = [specifier propertyForKey:@"key"];
	id value = prefs[key];
	if (value) {
		return value;
	}
	return [specifier propertyForKey:@"default"];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
	NSMutableDictionary *prefs = [self mutablePrefs];
	NSString *key = [specifier propertyForKey:@"key"];
	if (key.length == 0) {
		return;
	}
	if (value) {
		prefs[key] = value;
	} else {
		[prefs removeObjectForKey:key];
	}
	NSString *path = [self prefsPath];
	[[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
	                          withIntermediateDirectories:YES
	                                           attributes:nil
	                                                error:nil];
	[prefs writeToFile:path atomically:YES];
	notify_post(NH_NOTIFY_RELOAD);
}

- (NSDictionary *)statusDict {
	NSString *path = ROOT_PATH_NS(@"/var/mobile/Library/iOSNetHelper/status.plist");
	NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:path];
	return [dict isKindOfClass:[NSDictionary class]] ? dict : @{};
}

- (id)statusState:(PSSpecifier *)specifier {
	(void)specifier;
	NSString *state = [self statusDict][@"state"];
	if ([state isEqualToString:@"applied"]) {
		return @"已强制经网关";
	}
	if ([state isEqualToString:@"error"]) {
		return @"应用失败";
	}
	if ([state isEqualToString:@"restored"]) {
		return @"已恢复直连";
	}
	return @"未应用";
}

- (id)statusMessage:(PSSpecifier *)specifier {
	(void)specifier;
	return [self statusDict][@"message"] ?: @"-";
}

- (id)statusLocalIP:(PSSpecifier *)specifier {
	(void)specifier;
	NSString *value = [self statusDict][@"localIP"];
	return value.length > 0 ? value : @"-";
}

- (id)statusSSID:(PSSpecifier *)specifier {
	(void)specifier;
	NSString *value = [self statusDict][@"ssid"];
	return value.length > 0 ? value : @"-";
}

- (id)statusLookup:(PSSpecifier *)specifier {
	(void)specifier;
	NSString *value = [self statusDict][@"lookup"];
	return value.length > 0 ? value : @"-";
}

- (void)refreshStatus {
	notify_post(NH_NOTIFY_RELOAD);
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
		[self reloadSpecifiers];
	});
}

- (void)respring {
	notify_post(NH_NOTIFY_RELOAD);
	pid_t pid;
	const char *args[] = {"killall", "-9", "Preferences", NULL};
	posix_spawn(&pid, ROOT_PATH("/usr/bin/killall"), NULL, NULL, (char *const *)args, NULL);
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self refreshStatus];
}

@end
