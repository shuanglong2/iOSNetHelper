#import "NHEngine.h"
#import "NHCommon.h"
#import "NHPrefs.h"
#import "NHNetInfo.h"
#import "NHRoute.h"
#import <notify.h>
#import <rootless.h>

static NHPrefs *gAppliedPrefs = nil;
static BOOL gApplied = NO;

static NSString *NHStatusPath(void) {
	return ROOT_PATH_NS(@"/var/mobile/Library/iOSNetHelper/status.plist");
}

static void NHWriteStatus(NSDictionary *status) {
	NSString *path = NHStatusPath();
	[[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
	                          withIntermediateDirectories:YES
	                                           attributes:nil
	                                                error:nil];
	[status writeToFile:path atomically:YES];
	notify_post(NH_NOTIFY_STATUS);
}

static NSDictionary *NHStatusDict(NHPrefs *prefs, NHNetInfo *info, NSString *state, NSString *message,
                                  NHRouteResult *lookup) {
	NSMutableDictionary *dict = [NSMutableDictionary dictionary];
	dict[@"state"] = state ?: @"";
	dict[@"message"] = message ?: @"";
	dict[@"localIP"] = info.localIP ?: @"";
	dict[@"ssid"] = info.ssid ?: @"";
	dict[@"interface"] = info.interfaceName ?: @"";
	dict[@"router"] = info.router ?: @"";
	dict[@"lookup"] = lookup.message ?: @"";
	dict[@"updated"] = @([[NSDate date] timeIntervalSince1970]);
	dict[@"enabled"] = @(prefs.enabled);
	return dict;
}

static BOOL NHShouldApply(NHPrefs *prefs, NHNetInfo *info, NSString **reason) {
	if (!prefs.enabled) {
		*reason = @"未启用";
		return NO;
	}
	if (info.localIP.length == 0) {
		*reason = @"当前没有可用的 IPv4 地址";
		return NO;
	}

	uint32_t local = 0, network = 0, gateway = 0;
	if (!NHParseIPv4(info.localIP, &local) || !NHParseIPv4(prefs.network, &network) ||
	    !NHParseIPv4(prefs.gateway, &gateway)) {
		*reason = @"地址配置无效";
		return NO;
	}
	if (prefs.requireLocalMatch && !NHAddressInNetwork(local, network, prefs.prefix)) {
		*reason = @"本机 IP 不在目标网段";
		return NO;
	}
	if (!NHAddressInNetwork(gateway, network, prefs.prefix)) {
		*reason = @"网关不在目标网段";
		return NO;
	}
	if (prefs.ssid.length > 0 && info.ssid.length > 0 && ![info.ssid isEqualToString:prefs.ssid]) {
		*reason = @"当前 SSID 不匹配";
		return NO;
	}
	*reason = @"匹配成功";
	return YES;
}

@implementation NHEngine

+ (void)restoreIfNeeded {
	if (!gApplied || !gAppliedPrefs) {
		return;
	}
	NHNetInfo *info = [NHNetInfo currentInfoForInterface:gAppliedPrefs.interfaceName
	                                    preferredNetwork:gAppliedPrefs.network
	                                              prefix:gAppliedPrefs.prefix];
	NHRouteResult *restore = [NHRoute restoreOnLinkWithNetwork:gAppliedPrefs.network
	                                                    prefix:gAppliedPrefs.prefix
	                                                   gateway:gAppliedPrefs.gateway
	                                                 interface:info.interfaceName ?: gAppliedPrefs.interfaceName];
	gApplied = NO;
	NHWriteStatus(NHStatusDict(gAppliedPrefs, info, @"restored", restore.message, restore));
	gAppliedPrefs = nil;
}

+ (void)evaluateAndApply {
	NHPrefs *prefs = [NHPrefs loadFromDisk];
	NHNetInfo *info = [NHNetInfo currentInfoForInterface:prefs.interfaceName
	                                    preferredNetwork:prefs.network
	                                              prefix:prefs.prefix];

	if (gApplied && gAppliedPrefs && ![gAppliedPrefs isEqualToPrefs:prefs]) {
		[self restoreIfNeeded];
	}

	NSString *reason = nil;
	if (!NHShouldApply(prefs, info, &reason)) {
		if (gApplied) {
			[self restoreIfNeeded];
		}
		NHRouteResult *lookup = info.localIP.length > 0 ? [NHRoute lookupDestination:prefs.gateway] : nil;
		NHWriteStatus(NHStatusDict(prefs, info, @"idle", reason, lookup));
		return;
	}

	BOOL alreadyActive = [NHRoute isForceGatewayActiveForNetwork:prefs.network
	                                                      prefix:prefs.prefix
	                                                     gateway:prefs.gateway];
	NHRouteResult *apply = nil;
	if (!alreadyActive || !gApplied) {
		apply = [NHRoute applyForceGatewayWithNetwork:prefs.network
		                                       prefix:prefs.prefix
		                                      gateway:prefs.gateway
		                                    interface:info.interfaceName
		                                      localIP:info.localIP];
	} else {
		apply = [NHRouteResult new];
		apply.success = YES;
		apply.message = @"强制网关路由已生效";
	}

	gApplied = apply.success;
	gAppliedPrefs = apply.success ? prefs : nil;

	uint32_t network = 0;
	NHParseIPv4(prefs.network, &network);
	NSString *probe = NHIPv4String((network & NHPrefixMask(prefs.prefix)) | 1);
	NHRouteResult *lookup = [NHRoute lookupDestination:probe];
	NSString *state = apply.success ? @"applied" : @"error";
	NHWriteStatus(NHStatusDict(prefs, info, state, apply.message, lookup));
}

@end
