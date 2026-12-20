#pragma once

#import <Foundation/Foundation.h>

@interface NHRouteResult : NSObject
@property(nonatomic, assign) BOOL success;
@property(nonatomic, copy) NSString *message;
@property(nonatomic, copy) NSString *lookupGateway;
@property(nonatomic, copy) NSString *lookupInterface;
@end

@interface NHRoute : NSObject

+ (NHRouteResult *)applyForceGatewayWithNetwork:(NSString *)network
                                         prefix:(NSInteger)prefix
                                        gateway:(NSString *)gateway
                                      interface:(NSString *)interfaceName
                                        localIP:(NSString *)localIP;

+ (NHRouteResult *)restoreOnLinkWithNetwork:(NSString *)network
                                     prefix:(NSInteger)prefix
                                    gateway:(NSString *)gateway
                                  interface:(NSString *)interfaceName;

+ (NHRouteResult *)lookupDestination:(NSString *)destination;
+ (BOOL)isForceGatewayActiveForNetwork:(NSString *)network prefix:(NSInteger)prefix gateway:(NSString *)gateway;

@end
