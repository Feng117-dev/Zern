#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const ZernNewLogDetectedNotification;

@interface ZernNotifier : NSObject

+ (void)beginMonitoring;

+ (BOOL)notificationsEnabled;

@end

NS_ASSUME_NONNULL_END
