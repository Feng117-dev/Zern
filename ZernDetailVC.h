#import <UIKit/UIKit.h>
#import "ZernParser.h"

NS_ASSUME_NONNULL_BEGIN

@interface ZernDetailVC : UIViewController
@property (nonatomic, strong, nullable) ZernLogItem *logItem;
@property (nonatomic, copy) NSString *rawLogText;
@end

NS_ASSUME_NONNULL_END
