#import "ZernCommon.h"
#import <UIKit/UIKit.h>

NSString *ZernKnow(NSString *key) {
    if (key.length == 0) {
        return @"";
    }
    static NSDictionary<NSString *, NSDictionary *> *table = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *path = [[NSBundle mainBundle] pathForResource:@"Knowledge" ofType:@"plist"];
        NSDictionary *raw = path ? [NSDictionary dictionaryWithContentsOfFile:path] : nil;
        table = [raw isKindOfClass:[NSDictionary class]] ? raw : @{};
    });
    NSString *lang = [NSLocale preferredLanguages].firstObject ?: @"en";
    NSDictionary *hit = table[lang];
    if (![hit isKindOfClass:[NSDictionary class]]) {
        NSRange dash = [lang rangeOfString:@"-"];
        if (dash.location != NSNotFound) {
            hit = table[[lang substringToIndex:dash.location]];
        }
    }
    NSString *value = [hit isKindOfClass:[NSDictionary class]] ? (NSString *)hit[key] : nil;
    if (![value isKindOfClass:[NSString class]] || value.length == 0) {
        NSDictionary *base = table[@"zh-Hans"];
        value = [base isKindOfClass:[NSDictionary class]] ? (NSString *)base[key] : nil;
    }
    return ([value isKindOfClass:[NSString class]] && value.length) ? value : key;
}

NSString *ZernFileSizeText(unsigned long long bytes) {
    if (bytes < 1024ULL) {
        return [NSString stringWithFormat:@"%llu B", bytes];
    }
    double kb = (double)bytes / 1024.0;
    if (kb < 1024.0) {
        return [NSString stringWithFormat:@"%.0f KB", kb];
    }
    double mb = kb / 1024.0;
    if (mb < 1024.0) {
        return [NSString stringWithFormat:@"%.1f MB", mb];
    }
    return [NSString stringWithFormat:@"%.2f GB", mb / 1024.0];
}

NSDateFormatter *ZernListDateFormatter(void) {
    static NSDateFormatter *fmt = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        fmt = [[NSDateFormatter alloc] init];
        fmt.locale = [NSLocale localeWithLocaleIdentifier:@"zh_Hans_CN"];
        fmt.dateFormat = @"MM-dd HH:mm";
    });
    return fmt;
}

NSDateFormatter *ZernFullDateFormatter(void) {
    static NSDateFormatter *fmt = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        fmt = [[NSDateFormatter alloc] init];
        fmt.locale = [NSLocale localeWithLocaleIdentifier:@"zh_Hans_CN"];
        fmt.dateFormat = @"yyyy-MM-dd HH:mm:ss";
    });
    return fmt;
}

NSAttributedString *ZernHighlightedString(NSString *text, NSString *keyword, UIFont *font, UIColor *color) {
    NSString *base = text ?: @"";
    NSMutableAttributedString *attr = [[NSMutableAttributedString alloc] initWithString:base
                                                                            attributes:@{NSFontAttributeName: font,
                                                                                         NSForegroundColorAttributeName: color}];
    if (keyword.length == 0 || base.length == 0) {
        return attr;
    }
    UIFontDescriptor *descriptor = [font.fontDescriptor fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitBold];
    UIFont *bold = descriptor ? [UIFont fontWithDescriptor:descriptor size:font.pointSize] : font;

    NSRange search = NSMakeRange(0, base.length);
    while (search.length > 0) {
        NSRange hit = [base rangeOfString:keyword options:NSCaseInsensitiveSearch range:search];
        if (hit.location == NSNotFound) {
            break;
        }
        [attr addAttributes:@{NSFontAttributeName: bold,
                              NSForegroundColorAttributeName: [UIColor systemBlueColor]} range:hit];
        NSUInteger next = NSMaxRange(hit);
        if (next >= base.length) {
            break;
        }
        search = NSMakeRange(next, base.length - next);
    }
    return attr;
}
