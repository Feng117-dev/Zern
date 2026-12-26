#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, ZernLogKind) {
    ZernLogKindUnknown = 0,
    ZernLogKindAppCrash,
    ZernLogKindAppHang,
    ZernLogKindJetsam,
    ZernLogKindCPUKill,
    ZernLogKindWatchdog,
    ZernLogKindKernelPanic,
    ZernLogKindDaemon,
    ZernLogKindDiskWrites,
    ZernLogKindOtherSystem
};

typedef NS_ENUM(NSInteger, ZernFilterKind) {
    ZernFilterKindAll = 0,
    ZernFilterKindApp,
    ZernFilterKindSystem,
    ZernFilterKindPanic,
    ZernFilterKindJetsam,
    ZernFilterKindCPUKill,
    ZernFilterKindWatchdog
};

typedef NS_ENUM(NSInteger, ZernFilterRange) {
    ZernFilterRangeAll = 0,
    ZernFilterRangeToday,
    ZernFilterRange3Days,
    ZernFilterRange7Days
};

@interface ZernLogItem : NSObject
@property (nonatomic, copy) NSString *fileName;
@property (nonatomic, copy) NSString *filePath;
@property (nonatomic, strong, nullable) NSDate *date;
@property (nonatomic, assign) unsigned long long fileSize;

@property (nonatomic, copy, nullable) NSString *procName;
@property (nonatomic, copy, nullable) NSString *bundleID;
@property (nonatomic, assign) NSInteger bugType;
@property (nonatomic, assign) ZernLogKind kind;

@property (nonatomic, assign) BOOL appLog;
@property (nonatomic, assign) BOOL risky;
@property (nonatomic, assign) BOOL metaLoaded;

- (NSString *)displayTitle;
@end

@interface ZernParseResult : NSObject
@property (nonatomic, copy) NSString *typeName;
@property (nonatomic, copy) NSString *detail;
@property (nonatomic, copy) NSString *tip;
@property (nonatomic, strong) NSArray<NSString *> *keywords;
@property (nonatomic, assign) ZernLogKind kind;
@end

@interface ZernCrashReport : NSObject
@property (nonatomic, assign) NSInteger triggeredThread;
@property (nonatomic, copy, nullable) NSString *exceptionType;
@property (nonatomic, copy, nullable) NSString *terminationReason;
@property (nonatomic, strong) NSArray<NSArray<NSString *> *> *threadFrames;
@property (nonatomic, strong) NSArray<NSString *> *imageLines;
@property (nonatomic, assign) BOOL hasStack;
+ (instancetype)reportFromText:(NSString *)text;
@end

@interface ZernParser : NSObject

+ (instancetype)sharedParser;

- (void)fillMetaForItem:(ZernLogItem *)item;

- (ZernParseResult *)parseText:(NSString *)text item:(nullable ZernLogItem *)item;

+ (NSArray<NSString *> *)logDirectories;

+ (NSArray<ZernLogItem *> *)loadAllLogItems;

- (NSString *)titleForKind:(ZernLogKind)kind;
- (UIColor *)colorForKind:(ZernLogKind)kind;
- (UIImage *)iconForKind:(ZernLogKind)kind;

@end

NS_ASSUME_NONNULL_END
