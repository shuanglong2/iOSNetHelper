#import "NHPrefs.h"
#import "NHCommon.h"
#import <rootless.h>

static NSString *NHPrefsPath(void) {
	return ROOT_PATH_NS(@"/var/mobile/Library/Preferences/" NH_PREFS_DOMAIN ".plist");
}

static NSString *NHStringValue(NSDictionary *dict, NSString *key, NSString *fallback) {
	id value = dict[key];
	if ([value isKindOfClass:[NSString class]] && [(NSString *)value length] > 0) {
		return value;
	}
	if ([value isKindOfClass:[NSNumber class]]) {
		return [(NSNumber *)value stringValue];
	}
	return fallback;
}

static BOOL NHBoolValue(NSDictionary *dict, NSString *key, BOOL fallback) {
	id value = dict[key];
	if ([value isKindOfClass:[NSNumber class]]) {
		return [value boolValue];
	}
	if ([value isKindOfClass:[NSString class]]) {
		return [value boolValue];
	}
	return fallback;
}

static NSInteger NHIntegerValue(NSDictionary *dict, NSString *key, NSInteger fallback) {
	id value = dict[key];
	if ([value isKindOfClass:[NSNumber class]] || [value isKindOfClass:[NSString class]]) {
		return [value integerValue];
	}
	return fallback;
}

@implementation NHPrefs

+ (instancetype)loadFromDisk {
	NHPrefs *prefs = [[NHPrefs alloc] init];
	NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:NHPrefsPath()];
	if (![dict isKindOfClass:[NSDictionary class]]) {
		dict = @{};
	}

	prefs.enabled = NHBoolValue(dict, @"enabled", NO);
	prefs.requireLocalMatch = NHBoolValue(dict, @"requireLocalMatch", YES);
	prefs.network = NHStringValue(dict, @"network", @NH_DEFAULT_NETWORK);
	prefs.prefix = NHIntegerValue(dict, @"prefix", NH_DEFAULT_PREFIX);
	if (prefs.prefix < 0 || prefs.prefix > 32) {
		prefs.prefix = NH_DEFAULT_PREFIX;
	}
	prefs.gateway = NHStringValue(dict, @"gateway", @NH_DEFAULT_GATEWAY);
	prefs.ssid = NHStringValue(dict, @"ssid", @"");
	prefs.interfaceName = NHStringValue(dict, @"interface", @NH_DEFAULT_INTERFACE);
	return prefs;
}

- (BOOL)isEqualToPrefs:(NHPrefs *)other {
	if (!other) {
		return NO;
	}
	return self.enabled == other.enabled && self.requireLocalMatch == other.requireLocalMatch &&
	       self.prefix == other.prefix && [self.network isEqualToString:other.network] &&
	       [self.gateway isEqualToString:other.gateway] && [self.ssid isEqualToString:other.ssid] &&
	       [self.interfaceName isEqualToString:other.interfaceName];
}

@end
