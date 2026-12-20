#pragma once

#import <Foundation/Foundation.h>

@interface NHNetInfo : NSObject

@property(nonatomic, copy) NSString *interfaceName;
@property(nonatomic, copy) NSString *localIP;
@property(nonatomic, copy) NSString *subnetMask;
@property(nonatomic, copy) NSString *router;
@property(nonatomic, copy) NSString *ssid;
@property(nonatomic, assign) BOOL wifiAssociated;

+ (instancetype)currentInfoForInterface:(NSString *)interfaceName
                       preferredNetwork:(NSString *)network
                                 prefix:(NSInteger)prefix;

@end

BOOL NHParseIPv4(NSString *text, uint32_t *outHostOrder);
NSString *NHIPv4String(uint32_t hostOrder);
uint32_t NHPrefixMask(NSInteger prefix);
BOOL NHAddressInNetwork(uint32_t address, uint32_t network, NSInteger prefix);
