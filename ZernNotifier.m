#import "ZernNotifier.h"
#import "ZernCommon.h"
#import "ZernParser.h"
#import <UserNotifications/UserNotifications.h>
#import <UIKit/UIKit.h>

NSString *const ZernNewLogDetectedNotification = @"ZernNewLogDetectedNotification";

static NSTimer *gScanTimer = nil;
static NSMutableSet<NSString *> *gKnownFiles = nil;
static BOOL gScanSeeded = NO;
static NSInteger gNotifyIndex = 0;

@implementation ZernNotifier

+ (void)beginMonitoring {
    UNUserNotificationCenter *center = [UNUserNotificationCenter currentNotificationCenter];
    [center getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings *settings) {
        if (settings.authorizationStatus == UNAuthorizationStatusNotDetermined) {
            [center requestAuthorizationWithOptions:(UNAuthorizationOptionAlert | UNAuthorizationOptionSound | UNAuthorizationOptionBadge)
                                  completionHandler:^(BOOL granted, NSError *error) {
                if (granted) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [self startScanTimer];
                    });
                }
            }];
            return;
        }
        if (settings.authorizationStatus == UNAuthorizationStatusAuthorized) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self startScanTimer];
            });
        }
    }];
}

+ (BOOL)notificationsEnabled {
    __block BOOL enabled = NO;
    dispatch_semaphore_t sema = dispatch_semaphore_create(0);
    [[UNUserNotificationCenter currentNotificationCenter] getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings *settings) {
        enabled = (settings.authorizationStatus == UNAuthorizationStatusAuthorized);
        dispatch_semaphore_signal(sema);
    }];
    dispatch_semaphore_wait(sema, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)));
    return enabled;
}

+ (void)startScanTimer {
    if (gScanTimer) {
        return;
    }
    gKnownFiles = [NSMutableSet set];
    gScanSeeded = NO;
    [self scanOnce];
    gScanTimer = [NSTimer timerWithTimeInterval:4.0
                                         target:self
                                       selector:@selector(scanTimerFired:)
                                       userInfo:nil
                                        repeats:YES];
    gScanTimer.tolerance = 1.0;
    [[NSRunLoop mainRunLoop] addTimer:gScanTimer forMode:NSRunLoopCommonModes];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applicationBecameActive:)
                                                 name:UIApplicationDidBecomeActiveNotification
                                               object:nil];
}

+ (void)applicationBecameActive:(NSNotification *)notification {
    [self scanOnce];
}

+ (void)scanTimerFired:(NSTimer *)timer {
    [self scanOnce];
}

+ (void)scanOnce {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        NSMutableSet<NSString *> *current = [NSMutableSet set];
        NSMutableArray<NSString *> *fresh = [NSMutableArray array];

        for (NSString *dir in [ZernParser logDirectories]) {
            NSArray<NSString *> *names = [fm contentsOfDirectoryAtPath:dir error:nil];
            for (NSString *name in names) {
                if (![name hasSuffix:@".ips"] && ![name hasSuffix:@".panic"]) {
                    continue;
                }
                NSString *path = [dir stringByAppendingPathComponent:name];
                [current addObject:path];
                if (gScanSeeded && ![gKnownFiles containsObject:path]) {
                    [fresh addObject:path];
                }
            }
        }

        BOOL wasSeeded = gScanSeeded;
        gKnownFiles = current;
        gScanSeeded = YES;

        if (!wasSeeded || fresh.count == 0) {
            return;
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:ZernNewLogDetectedNotification object:nil];
        });

        [self postSimpleNotification];
    });
}

+ (void)postSimpleNotification {
    UNMutableNotificationContent *content = [[UNMutableNotificationContent alloc] init];
    content.title = NSLocalizedString(@"notif_new_log_title", nil);
    content.sound = [UNNotificationSound defaultSound];

    UNNotificationRequest *request = [UNNotificationRequest requestWithIdentifier:@"zern-newlog"
                                                                         content:content
                                                                         trigger:nil];
    [[UNUserNotificationCenter currentNotificationCenter] addNotificationRequest:request withCompletionHandler:nil];
}

@end
