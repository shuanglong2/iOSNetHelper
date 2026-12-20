#import "NHRoute.h"
#import "NHNetInfo.h"

#import <arpa/inet.h>
#import <errno.h>
#import <ifaddrs.h>
#import <net/if.h>
#import <net/if_dl.h>
#import "NHRouteSPI.h"
#import <netinet/in.h>
#import <stdlib.h>
#import <string.h>
#import <sys/socket.h>
#import <sys/sysctl.h>
#import <unistd.h>

#define NH_ROUNDUP(a) ((a) > 0 ? (1 + (((a) - 1) | (sizeof(uint32_t) - 1))) : sizeof(uint32_t))

@implementation NHRouteResult
@end

typedef struct {
	uint32_t dest;
	uint32_t mask;
	uint32_t gateway;
	BOOL hasGatewayIP;
	BOOL isHost;
	int flags;
	int index;
	char ifname[IFNAMSIZ];
} NHRouteEntry;

static size_t NHSockaddrSize(const struct sockaddr *sa) {
	if (!sa || sa->sa_len == 0) {
		return sizeof(uint32_t);
	}
	return (size_t)NH_ROUNDUP(sa->sa_len);
}

static void NHParseAddrs(int addrs, struct sockaddr *first, struct sockaddr *rti_info[RTAX_MAX]) {
	struct sockaddr *sa = first;
	for (int i = 0; i < RTAX_MAX; i++) {
		if (addrs & (1 << i)) {
			rti_info[i] = sa;
			sa = (struct sockaddr *)((char *)sa + NHSockaddrSize(sa));
		} else {
			rti_info[i] = NULL;
		}
	}
}

static BOOL NHIPv4FromSockaddr(const struct sockaddr *sa, uint32_t *outHost) {
	if (!sa || !outHost) {
		return NO;
	}
	struct sockaddr_in sin;
	memset(&sin, 0, sizeof(sin));
	size_t n = sa->sa_len;
	if (n == 0) {
		return NO;
	}
	if (n > sizeof(sin)) {
		n = sizeof(sin);
	}
	memcpy(&sin, sa, n);
	if (sa->sa_family != AF_INET && sa->sa_family != 0) {
		return NO;
	}
	*outHost = ntohl(sin.sin_addr.s_addr);
	return YES;
}

static void NHFillSockaddrIn(struct sockaddr_in *sin, uint32_t hostOrder) {
	memset(sin, 0, sizeof(*sin));
	sin->sin_len = sizeof(*sin);
	sin->sin_family = AF_INET;
	sin->sin_addr.s_addr = htonl(hostOrder);
}

static BOOL NHCopyLinkAddr(const char *ifname, struct sockaddr_dl *sdl) {
	struct ifaddrs *list = NULL;
	if (getifaddrs(&list) != 0) {
		return NO;
	}
	BOOL found = NO;
	for (struct ifaddrs *ifa = list; ifa; ifa = ifa->ifa_next) {
		if (!ifa->ifa_addr || ifa->ifa_addr->sa_family != AF_LINK) {
			continue;
		}
		if (strcmp(ifa->ifa_name, ifname) != 0) {
			continue;
		}
		struct sockaddr_dl *src = (struct sockaddr_dl *)ifa->ifa_addr;
		memset(sdl, 0, sizeof(*sdl));
		memcpy(sdl, src, src->sdl_len);
		found = YES;
		break;
	}
	freeifaddrs(list);
	return found;
}

static int NHOpenRouteSocket(void) {
	int fd = socket(PF_ROUTE, SOCK_RAW, AF_UNSPEC);
	if (fd >= 0) {
		int yes = 1;
		setsockopt(fd, SOL_SOCKET, SO_USELOOPBACK, &yes, sizeof(yes));
	}
	return fd;
}

static int NHWriteRouteMessage(int type, int flags, int ifscope, const struct sockaddr *dst,
                               const struct sockaddr *gate, const struct sockaddr *mask) {
	struct {
		struct rt_msghdr hdr;
		char data[512];
	} msg;
	memset(&msg, 0, sizeof(msg));

	char *cp = msg.data;
	int addrs = RTA_DST;
	size_t len = NH_ROUNDUP(dst->sa_len);
	memcpy(cp, dst, dst->sa_len);
	cp += len;

	if (gate) {
		addrs |= RTA_GATEWAY;
		len = NH_ROUNDUP(gate->sa_len);
		memcpy(cp, gate, gate->sa_len);
		cp += len;
	}
	if (mask) {
		addrs |= RTA_NETMASK;
		len = NH_ROUNDUP(mask->sa_len);
		memcpy(cp, mask, mask->sa_len);
		cp += len;
	}

	msg.hdr.rtm_msglen = (u_short)(cp - (char *)&msg);
	msg.hdr.rtm_version = RTM_VERSION;
	msg.hdr.rtm_type = type;
	msg.hdr.rtm_flags = flags;
	msg.hdr.rtm_addrs = addrs;
	msg.hdr.rtm_index = ifscope;
	msg.hdr.rtm_pid = getpid();
	msg.hdr.rtm_seq = 1;

	int fd = NHOpenRouteSocket();
	if (fd < 0) {
		return -1;
	}
	ssize_t written = write(fd, &msg, msg.hdr.rtm_msglen);
	int saved = errno;
	close(fd);
	if (written < 0) {
		errno = saved;
		return -1;
	}
	return 0;
}

static NSArray<NSData *> *NHDumpIPv4Routes(void) {
	int mib[6] = {CTL_NET, PF_ROUTE, 0, AF_INET, NET_RT_DUMP, 0};
	size_t needed = 0;
	if (sysctl(mib, 6, NULL, &needed, NULL, 0) < 0 || needed == 0) {
		return @[];
	}
	needed += needed / 2;
	char *buf = (char *)malloc(needed);
	if (!buf) {
		return @[];
	}
	if (sysctl(mib, 6, buf, &needed, NULL, 0) < 0) {
		free(buf);
		return @[];
	}

	NSMutableArray<NSData *> *entries = [NSMutableArray array];
	char *lim = buf + needed;
	for (char *next = buf; next < lim;) {
		struct rt_msghdr *rtm = (struct rt_msghdr *)next;
		if (rtm->rtm_msglen == 0) {
			break;
		}
		struct sockaddr *rti_info[RTAX_MAX];
		NHParseAddrs(rtm->rtm_addrs, (struct sockaddr *)(rtm + 1), rti_info);

		NHRouteEntry entry;
		memset(&entry, 0, sizeof(entry));
		entry.flags = rtm->rtm_flags;
		entry.index = rtm->rtm_index;
		entry.isHost = (rtm->rtm_flags & RTF_HOST) != 0;
		if_indextoname(rtm->rtm_index, entry.ifname);

		if (!NHIPv4FromSockaddr(rti_info[RTAX_DST], &entry.dest)) {
			next += rtm->rtm_msglen;
			continue;
		}
		if (entry.isHost || !rti_info[RTAX_NETMASK]) {
			entry.mask = 0xFFFFFFFFu;
		} else if (!NHIPv4FromSockaddr(rti_info[RTAX_NETMASK], &entry.mask)) {
			entry.mask = 0xFFFFFFFFu;
		}

		if (rti_info[RTAX_GATEWAY] && rti_info[RTAX_GATEWAY]->sa_family == AF_INET) {
			entry.hasGatewayIP = NHIPv4FromSockaddr(rti_info[RTAX_GATEWAY], &entry.gateway);
		}

		[entries addObject:[NSData dataWithBytes:&entry length:sizeof(entry)]];
		next += rtm->rtm_msglen;
	}

	free(buf);
	return entries;
}

static NHRouteEntry NHEntryAt(NSArray<NSData *> *entries, NSUInteger index) {
	NHRouteEntry entry;
	memset(&entry, 0, sizeof(entry));
	[entries[index] getBytes:&entry length:sizeof(entry)];
	return entry;
}

static int NHDeleteEntry(NHRouteEntry entry) {
	struct sockaddr_in dst, gate, mask;
	NHFillSockaddrIn(&dst, entry.dest);
	const struct sockaddr *gatePtr = NULL;
	const struct sockaddr *maskPtr = NULL;
	int flags = entry.flags & (RTF_GATEWAY | RTF_HOST | RTF_STATIC | RTF_IFSCOPE | RTF_LLINFO | RTF_CLONING);
	flags |= RTF_UP;

	if (entry.hasGatewayIP) {
		NHFillSockaddrIn(&gate, entry.gateway);
		gatePtr = (struct sockaddr *)&gate;
	}
	if (!entry.isHost) {
		NHFillSockaddrIn(&mask, entry.mask);
		maskPtr = (struct sockaddr *)&mask;
	}

	int ifscope = (entry.flags & RTF_IFSCOPE) ? entry.index : 0;
	if (NHWriteRouteMessage(RTM_DELETE, flags, ifscope, (struct sockaddr *)&dst, gatePtr, maskPtr) == 0) {
		return 0;
	}
	if (errno == ESRCH) {
		return 0;
	}
	return NHWriteRouteMessage(RTM_DELETE, RTF_UP, 0, (struct sockaddr *)&dst, NULL, maskPtr);
}

static int NHAddGatewayRoute(uint32_t network, uint32_t mask, uint32_t gateway) {
	struct sockaddr_in dst, gate, netmask;
	NHFillSockaddrIn(&dst, network);
	NHFillSockaddrIn(&gate, gateway);
	NHFillSockaddrIn(&netmask, mask);
	int flags = RTF_UP | RTF_GATEWAY | RTF_STATIC;
	if (NHWriteRouteMessage(RTM_ADD, flags, 0, (struct sockaddr *)&dst, (struct sockaddr *)&gate,
	                        (struct sockaddr *)&netmask) == 0) {
		return 0;
	}
	if (errno == EEXIST) {
		NHWriteRouteMessage(RTM_DELETE, RTF_UP, 0, (struct sockaddr *)&dst, NULL, (struct sockaddr *)&netmask);
		return NHWriteRouteMessage(RTM_ADD, flags, 0, (struct sockaddr *)&dst, (struct sockaddr *)&gate,
		                           (struct sockaddr *)&netmask);
	}
	return -1;
}

static int NHAddInterfaceHostRoute(uint32_t host, const char *ifname) {
	struct sockaddr_in dst;
	struct sockaddr_dl sdl;
	NHFillSockaddrIn(&dst, host);
	if (!NHCopyLinkAddr(ifname, &sdl)) {
		return -1;
	}
	int flags = RTF_UP | RTF_HOST | RTF_STATIC;
	if (NHWriteRouteMessage(RTM_ADD, flags, 0, (struct sockaddr *)&dst, (struct sockaddr *)&sdl, NULL) == 0) {
		return 0;
	}
	if (errno == EEXIST) {
		return 0;
	}
	return -1;
}

static int NHAddInterfaceNetRoute(uint32_t network, uint32_t mask, const char *ifname) {
	struct sockaddr_in dst, netmask;
	struct sockaddr_dl sdl;
	NHFillSockaddrIn(&dst, network);
	NHFillSockaddrIn(&netmask, mask);
	if (!NHCopyLinkAddr(ifname, &sdl)) {
		return -1;
	}
	int flags = RTF_UP | RTF_CLONING | RTF_STATIC;
	if (NHWriteRouteMessage(RTM_ADD, flags, 0, (struct sockaddr *)&dst, (struct sockaddr *)&sdl,
	                        (struct sockaddr *)&netmask) == 0) {
		return 0;
	}
	if (errno == EEXIST) {
		return 0;
	}
	return -1;
}

static BOOL NHHasGatewayHostRoute(NSArray<NSData *> *entries, uint32_t gateway) {
	for (NSUInteger i = 0; i < entries.count; i++) {
		NHRouteEntry entry = NHEntryAt(entries, i);
		if (entry.isHost && entry.dest == gateway) {
			return YES;
		}
	}
	return NO;
}

static NHRouteResult *NHMakeResult(BOOL success, NSString *message) {
	NHRouteResult *result = [[NHRouteResult alloc] init];
	result.success = success;
	result.message = message ?: @"";
	return result;
}

@implementation NHRoute

+ (NHRouteResult *)lookupDestination:(NSString *)destination {
	uint32_t dest = 0;
	if (!NHParseIPv4(destination, &dest)) {
		return NHMakeResult(NO, @"目标地址无效");
	}

	struct {
		struct rt_msghdr hdr;
		struct sockaddr_in dst;
	} msg;
	memset(&msg, 0, sizeof(msg));
	NHFillSockaddrIn(&msg.dst, dest);
	msg.hdr.rtm_msglen = sizeof(msg);
	msg.hdr.rtm_version = RTM_VERSION;
	msg.hdr.rtm_type = RTM_GET;
	msg.hdr.rtm_addrs = RTA_DST;
	msg.hdr.rtm_pid = getpid();
	msg.hdr.rtm_seq = 2;

	int fd = NHOpenRouteSocket();
	if (fd < 0) {
		return NHMakeResult(NO, @"无法打开路由套接字");
	}
	if (write(fd, &msg, sizeof(msg)) < 0) {
		close(fd);
		return NHMakeResult(NO, @"路由查询失败");
	}

	char buf[512];
	NHRouteResult *result = NHMakeResult(NO, @"未找到路由");
	for (int i = 0; i < 8; i++) {
		ssize_t n = read(fd, buf, sizeof(buf));
		if (n < (ssize_t)sizeof(struct rt_msghdr)) {
			break;
		}
		struct rt_msghdr *rtm = (struct rt_msghdr *)buf;
		if (rtm->rtm_seq != 2 || rtm->rtm_pid != getpid()) {
			continue;
		}
		struct sockaddr *rti_info[RTAX_MAX];
		NHParseAddrs(rtm->rtm_addrs, (struct sockaddr *)(rtm + 1), rti_info);
		uint32_t gw = 0;
		if (rti_info[RTAX_GATEWAY] && rti_info[RTAX_GATEWAY]->sa_family == AF_INET &&
		    NHIPv4FromSockaddr(rti_info[RTAX_GATEWAY], &gw)) {
			result.lookupGateway = NHIPv4String(gw);
		} else if (rti_info[RTAX_GATEWAY] && rti_info[RTAX_GATEWAY]->sa_family == AF_LINK) {
			result.lookupGateway = @"link";
		}
		char ifname[IFNAMSIZ] = {0};
		if (if_indextoname(rtm->rtm_index, ifname)) {
			result.lookupInterface = [NSString stringWithUTF8String:ifname];
		}
		result.success = YES;
		result.message =
		    [NSString stringWithFormat:@"via %@ dev %@", result.lookupGateway ?: @"?", result.lookupInterface ?: @"?"];
		break;
	}
	close(fd);
	return result;
}

+ (BOOL)isForceGatewayActiveForNetwork:(NSString *)network prefix:(NSInteger)prefix gateway:(NSString *)gateway {
	uint32_t net = 0, gw = 0;
	if (!NHParseIPv4(network, &net) || !NHParseIPv4(gateway, &gw)) {
		return NO;
	}
	uint32_t mask = NHPrefixMask(prefix);
	net &= mask;

	NSArray<NSData *> *entries = NHDumpIPv4Routes();
	BOOL sawGatewayRoute = NO;
	BOOL sawOnLink = NO;
	for (NSUInteger i = 0; i < entries.count; i++) {
		NHRouteEntry entry = NHEntryAt(entries, i);
		if (entry.isHost) {
			continue;
		}
		if ((entry.dest & mask) != net || entry.mask != mask) {
			continue;
		}
		if (entry.hasGatewayIP && entry.gateway == gw && (entry.flags & RTF_GATEWAY)) {
			sawGatewayRoute = YES;
		} else if ((entry.flags & RTF_GATEWAY) == 0) {
			sawOnLink = YES;
		}
	}
	return sawGatewayRoute && !sawOnLink;
}

+ (NHRouteResult *)applyForceGatewayWithNetwork:(NSString *)network
                                         prefix:(NSInteger)prefix
                                        gateway:(NSString *)gateway
                                      interface:(NSString *)interfaceName
                                        localIP:(NSString *)localIP {
	uint32_t net = 0, gw = 0, local = 0;
	if (!NHParseIPv4(network, &net) || !NHParseIPv4(gateway, &gw)) {
		return NHMakeResult(NO, @"网段或网关地址无效");
	}
	NHParseIPv4(localIP, &local);
	uint32_t mask = NHPrefixMask(prefix);
	net &= mask;

	if (!NHAddressInNetwork(gw, net, prefix)) {
		return NHMakeResult(NO, @"网关不在目标网段内");
	}

	const char *ifname = interfaceName.UTF8String ?: "en0";
	NSArray<NSData *> *entries = NHDumpIPv4Routes();

	if (!NHHasGatewayHostRoute(entries, gw)) {
		if (NHAddInterfaceHostRoute(gw, ifname) != 0) {
			return NHMakeResult(NO, [NSString stringWithFormat:@"无法添加网关主机路由: %s", strerror(errno)]);
		}
	}

	entries = NHDumpIPv4Routes();
	for (NSUInteger i = 0; i < entries.count; i++) {
		NHRouteEntry entry = NHEntryAt(entries, i);
		BOOL inNet = NHAddressInNetwork(entry.dest, net, prefix);
		if (!inNet) {
			continue;
		}
		if (entry.dest == gw || (local != 0 && entry.dest == local)) {
			continue;
		}
		if (!entry.isHost && entry.mask == mask && (entry.dest & mask) == net) {
			if (entry.hasGatewayIP && entry.gateway == gw && (entry.flags & RTF_GATEWAY) &&
			    (entry.flags & RTF_IFSCOPE) == 0) {
				continue;
			}
			NHDeleteEntry(entry);
			continue;
		}
		if (entry.isHost && ((entry.flags & RTF_LLINFO) || (entry.flags & RTF_WASCLONED) || (entry.flags & RTF_HOST))) {
			if ((entry.flags & RTF_GATEWAY) && entry.hasGatewayIP) {
				continue;
			}
			NHDeleteEntry(entry);
		}
	}

	if (NHAddGatewayRoute(net, mask, gw) != 0) {
		return NHMakeResult(NO, [NSString stringWithFormat:@"无法添加网关网段路由: %s", strerror(errno)]);
	}

	NHRouteResult *lookup = [self lookupDestination:NHIPv4String(net | 1)];
	NHRouteResult *result = NHMakeResult(YES, @"已强制经网关转发");
	result.lookupGateway = lookup.lookupGateway;
	result.lookupInterface = lookup.lookupInterface;
	if (lookup.success && lookup.lookupGateway.length > 0 && ![lookup.lookupGateway isEqualToString:gateway] &&
	    ![lookup.lookupGateway isEqualToString:@"link"]) {
		result.message = [NSString stringWithFormat:@"路由已写入, 当前查询结果: %@", lookup.message];
	}
	return result;
}

+ (NHRouteResult *)restoreOnLinkWithNetwork:(NSString *)network
                                     prefix:(NSInteger)prefix
                                    gateway:(NSString *)gateway
                                  interface:(NSString *)interfaceName {
	uint32_t net = 0, gw = 0;
	if (!NHParseIPv4(network, &net) || !NHParseIPv4(gateway, &gw)) {
		return NHMakeResult(NO, @"网段或网关地址无效");
	}
	uint32_t mask = NHPrefixMask(prefix);
	net &= mask;
	const char *ifname = interfaceName.UTF8String ?: "en0";

	NSArray<NSData *> *entries = NHDumpIPv4Routes();
	for (NSUInteger i = 0; i < entries.count; i++) {
		NHRouteEntry entry = NHEntryAt(entries, i);
		if (!entry.isHost && entry.mask == mask && (entry.dest & mask) == net && entry.hasGatewayIP &&
		    entry.gateway == gw) {
			NHDeleteEntry(entry);
		}
	}

	if (NHAddInterfaceNetRoute(net, mask, ifname) != 0 && errno != EEXIST) {
		return NHMakeResult(NO, [NSString stringWithFormat:@"恢复直连路由失败: %s", strerror(errno)]);
	}
	return NHMakeResult(YES, @"已恢复直连路由");
}

@end
