#pragma once

#import <Foundation/Foundation.h>

@interface NHEngine : NSObject
+ (void)evaluateAndApply;
+ (void)restoreIfNeeded;
@end
