#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface ZernIconStore : NSObject

+ (instancetype)sharedStore;

- (void)prepareIfNeeded;

- (nullable UIImage *)iconForBundleID:(nullable NSString *)bundleID size:(CGFloat)size;

- (nullable UIImage *)iconForProcName:(nullable NSString *)procName size:(CGFloat)size;

- (nullable NSString *)bundleIDForProcName:(nullable NSString *)procName;

@end

NS_ASSUME_NONNULL_END
