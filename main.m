#import <UIKit/UIKit.h>
#import "ZernCommon.h"
#import "ZernLogListVC.h"
#import "ZernLiveVC.h"
#import "ZernAboutVC.h"
#import "ZernNotifier.h"
#import <UserNotifications/UserNotifications.h>

#pragma mark - Tab

@interface ZernTabBarController : UITabBarController
@end

@implementation ZernTabBarController

- (void)viewDidLoad {
    [super viewDidLoad];

    if (@available(iOS 15.0, *)) {
        UITabBarAppearance *appearance = [[UITabBarAppearance alloc] init];
        [appearance configureWithDefaultBackground];
        self.tabBar.standardAppearance = appearance;
        self.tabBar.scrollEdgeAppearance = appearance;
    }
    self.tabBar.tintColor = [UIColor systemBlueColor];
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskPortrait;
}

@end

#pragma mark - Scene

@interface SceneDelegate : UIResponder <UIWindowSceneDelegate, UNUserNotificationCenterDelegate>
@property (strong, nonatomic) UIWindow *window;
@end

@implementation SceneDelegate

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)connectionOptions {
    [UNUserNotificationCenter currentNotificationCenter].delegate = self;
    [ZernNotifier beginMonitoring];

    if (![scene isKindOfClass:[UIWindowScene class]]) {
        return;
    }

    UIWindowScene *windowScene = (UIWindowScene *)scene;
    self.window = [[UIWindow alloc] initWithWindowScene:windowScene];

    ZernLogListVC *listVC = [[ZernLogListVC alloc] init];
    UINavigationController *listNav = [[UINavigationController alloc] initWithRootViewController:listVC];
    listNav.navigationBar.prefersLargeTitles = YES;
    listNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:NSLocalizedString(@"text_tab_log", nil)
                                                       image:[UIImage systemImageNamed:@"list.bullet.rectangle"]
                                                         tag:0];

    ZernLiveVC *liveVC = [[ZernLiveVC alloc] init];
    UINavigationController *liveNav = [[UINavigationController alloc] initWithRootViewController:liveVC];
    liveNav.navigationBar.prefersLargeTitles = YES;
    liveNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:NSLocalizedString(@"text_tab_live", nil)
                                                       image:[UIImage systemImageNamed:@"dot.radiowaves.left.and.right"]
                                                         tag:1];

    ZernAboutVC *aboutVC = [[ZernAboutVC alloc] init];
    UINavigationController *aboutNav = [[UINavigationController alloc] initWithRootViewController:aboutVC];
    aboutNav.navigationBar.prefersLargeTitles = YES;
    aboutNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:NSLocalizedString(@"text_tab_about", nil)
                                                        image:[UIImage systemImageNamed:@"info.circle"]
                                                          tag:2];

    ZernTabBarController *tab = [[ZernTabBarController alloc] init];
    tab.viewControllers = @[listNav, liveNav, aboutNav];

    NSArray<NSString *> *titles = @[NSLocalizedString(@"text_tab_log", nil),
                                    NSLocalizedString(@"text_tab_live", nil),
                                    NSLocalizedString(@"text_tab_about", nil)];
    [tab.viewControllers enumerateObjectsUsingBlock:^(__kindof UIViewController *vc, NSUInteger idx, BOOL *stop) {
        vc.tabBarItem.title = titles[idx];
    }];

    self.window.rootViewController = tab;
    [self.window makeKeyAndVisible];
}

- (void)sceneDidDisconnect:(UIScene *)scene {}
- (void)userNotificationCenter:(UNUserNotificationCenter *)center
       willPresentNotification:(UNNotification *)notification
         withCompletionHandler:(void (^)(UNNotificationPresentationOptions options))completionHandler {
    completionHandler(UNNotificationPresentationOptionBanner | UNNotificationPresentationOptionList | UNNotificationPresentationOptionSound);
}

- (void)sceneDidBecomeActive:(UIScene *)scene {}
- (void)sceneWillResignActive:(UIScene *)scene {}
- (void)sceneWillEnterForeground:(UIScene *)scene {}
- (void)sceneDidEnterBackground:(UIScene *)scene {}

@end

#pragma mark - Entry

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([SceneDelegate class]));
    }
}
