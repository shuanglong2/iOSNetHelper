#import "NHNetInfo.h"
#import <arpa/inet.h>
#import <ifaddrs.h>
#import <net/if.h>
#import <SystemConfiguration/SystemConfiguration.h>

BOOL NHParseIPv4(NSString *text, uint32_t *outHostOrder) {
	if (text.length == 0 || !outHostOrder) {
		return NO;
	}
	struct in_addr addr;
	if (inet_pton(AF_INET, text.UTF8String, &addr) != 1) {
		return NO;
	}
	*outHostOrder = ntohl(addr.s_addr);
	return YES;
}

NSString *NHIPv4String(uint32_t hostOrder) {
	struct in_addr addr;
	addr.s_addr = htonl(hostOrder);
	char buf[INET_ADDRSTRLEN] = {0};
	if (!inet_ntop(AF_INET, &addr, buf, sizeof(buf))) {
		return @"";
	}
	return [NSString stringWithUTF8String:buf];
}

uint32_t NHPrefixMask(NSInteger prefix) {
	if (prefix <= 0) {
		return 0;
	}
	if (prefix >= 32) {
		return 0xFFFFFFFFu;
	}
	return 0xFFFFFFFFu << (32 - prefix);
}

BOOL NHAddressInNetwork(uint32_t address, uint32_t network, NSInteger prefix) {
	uint32_t mask = NHPrefixMask(prefix);
	return (address & mask) == (network & mask);
}

static NSDictionary *NHCopyDynamicDict(SCDynamicStoreRef store, NSString *key) {
	CFPropertyListRef value = SCDynamicStoreCopyValue(store, (__bridge CFStringRef)key);
	if (!value) {
		return nil;
	}
	id object = CFBridgingRelease(value);
	if ([object isKindOfClass:[NSDictionary class]]) {
		return object;
	}
	return nil;
}

static void NHFillInterfaceIPv4(NHNetInfo *info, NSString *interfaceName) {
	struct ifaddrs *list = NULL;
	if (getifaddrs(&list) != 0) {
		return;
	}

	for (struct ifaddrs *ifa = list; ifa; ifa = ifa->ifa_next) {
		if (!ifa->ifa_addr || ifa->ifa_addr->sa_family != AF_INET) {
			continue;
		}
		if (strcmp(ifa->ifa_name, interfaceName.UTF8String) != 0) {
			continue;
		}
		char addrBuf[INET_ADDRSTRLEN] = {0};
		char maskBuf[INET_ADDRSTRLEN] = {0};
		struct sockaddr_in *sin = (struct sockaddr_in *)ifa->ifa_addr;
		inet_ntop(AF_INET, &sin->sin_addr, addrBuf, sizeof(addrBuf));
		info.localIP = [NSString stringWithUTF8String:addrBuf];
		if (ifa->ifa_netmask && ifa->ifa_netmask->sa_family == AF_INET) {
			struct sockaddr_in *mask = (struct sockaddr_in *)ifa->ifa_netmask;
			inet_ntop(AF_INET, &mask->sin_addr, maskBuf, sizeof(maskBuf));
			info.subnetMask = [NSString stringWithUTF8String:maskBuf];
		}
		break;
	}

	freeifaddrs(list);
}

static NSString *NHFindInterfaceInNetwork(NSString *network, NSInteger prefix) {
	uint32_t networkAddr = 0;
	if (!NHParseIPv4(network, &networkAddr)) {
		return nil;
	}

	struct ifaddrs *list = NULL;
	if (getifaddrs(&list) != 0) {
		return nil;
	}

	NSString *matched = nil;
	for (struct ifaddrs *ifa = list; ifa; ifa = ifa->ifa_next) {
		if (!ifa->ifa_addr || ifa->ifa_addr->sa_family != AF_INET) {
			continue;
		}
		if ((ifa->ifa_flags & IFF_UP) == 0 || (ifa->ifa_flags & IFF_LOOPBACK) != 0) {
			continue;
		}
		struct sockaddr_in *sin = (struct sockaddr_in *)ifa->ifa_addr;
		uint32_t local = ntohl(sin->sin_addr.s_addr);
		if (NHAddressInNetwork(local, networkAddr, prefix)) {
			matched = [NSString stringWithUTF8String:ifa->ifa_name];
			if ([matched isEqualToString:@"en0"]) {
				break;
			}
		}
	}

	freeifaddrs(list);
	return matched;
}

@implementation NHNetInfo

+ (instancetype)currentInfoForInterface:(NSString *)interfaceName
                       preferredNetwork:(NSString *)network
                                 prefix:(NSInteger)prefix {
	NHNetInfo *info = [[NHNetInfo alloc] init];
	NSString *iface = interfaceName.length > 0 ? interfaceName : @"en0";
	NSString *matched = NHFindInterfaceInNetwork(network, prefix);
	if (matched.length > 0) {
		iface = matched;
	}
	info.interfaceName = iface;

	SCDynamicStoreRef store = SCDynamicStoreCreate(NULL, CFSTR("com.shuanglong2.iosnethelper"), NULL, NULL);
	if (store) {
		NSDictionary *ipv4 =
		    NHCopyDynamicDict(store, [NSString stringWithFormat:@"State:/Network/Interface/%@/IPv4", iface]);
		NSArray *addresses = ipv4[@"Addresses"];
		NSArray *masks = ipv4[@"SubnetMasks"];
		if ([addresses isKindOfClass:[NSArray class]] && addresses.count > 0) {
			info.localIP = [addresses.firstObject description];
		}
		if ([masks isKindOfClass:[NSArray class]] && masks.count > 0) {
			info.subnetMask = [masks.firstObject description];
		}

		NSDictionary *global = NHCopyDynamicDict(store, @"State:/Network/Global/IPv4");
		if ([global[@"Router"] isKindOfClass:[NSString class]]) {
			info.router = global[@"Router"];
		}
		NSDictionary *serviceIPv4 = nil;
		if ([global[@"PrimaryService"] isKindOfClass:[NSString class]]) {
			serviceIPv4 = NHCopyDynamicDict(
			    store, [NSString stringWithFormat:@"State:/Network/Service/%@/IPv4", global[@"PrimaryService"]]);
			if (info.router.length == 0 && [serviceIPv4[@"Router"] isKindOfClass:[NSString class]]) {
				info.router = serviceIPv4[@"Router"];
			}
		}

		NSDictionary *airport =
		    NHCopyDynamicDict(store, [NSString stringWithFormat:@"State:/Network/Interface/%@/AirPort", iface]);
		NSString *ssid = nil;
		if ([airport[@"SSID_STR"] isKindOfClass:[NSString class]]) {
			ssid = airport[@"SSID_STR"];
		}
		info.ssid = ssid ?: @"";
		info.wifiAssociated = info.ssid.length > 0 || airport != nil;
		CFRelease(store);
	}

	if (info.localIP.length == 0) {
		NHFillInterfaceIPv4(info, iface);
	}
	if (!info.ssid) {
		info.ssid = @"";
	}
	return info;
}

@end
