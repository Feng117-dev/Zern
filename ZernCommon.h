#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSString *ZernKnow(NSString *key);

FOUNDATION_EXPORT NSString *ZernFileSizeText(unsigned long long bytes);

FOUNDATION_EXPORT NSDateFormatter *ZernListDateFormatter(void);

FOUNDATION_EXPORT NSAttributedString *ZernHighlightedString(NSString *text, NSString * _Nullable keyword,
                                                            UIFont *font, UIColor *color);

FOUNDATION_EXPORT NSDateFormatter *ZernFullDateFormatter(void);

NS_ASSUME_NONNULL_END
