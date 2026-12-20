#pragma once

#import <Foundation/Foundation.h>

@interface NHPrefs : NSObject

@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) BOOL requireLocalMatch;
@property (nonatomic, copy) NSString *network;
@property (nonatomic, assign) NSInteger prefix;
@property (nonatomic, copy) NSString *gateway;
@property (nonatomic, copy) NSString *ssid;
@property (nonatomic, copy) NSString *interfaceName;

+ (instancetype)loadFromDisk;
- (BOOL)isEqualToPrefs:(NHPrefs *)other;

@end
