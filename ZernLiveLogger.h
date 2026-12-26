#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, ZernLiveLevel) {
    ZernLiveLevelDefault = 0,
    ZernLiveLevelInfo,
    ZernLiveLevelDebug,
    ZernLiveLevelError,
    ZernLiveLevelFault
};

@interface ZernLiveLine : NSObject
@property (nonatomic, strong) NSDate *date;
@property (nonatomic, copy) NSString *process;
@property (nonatomic, assign) NSInteger pid;
@property (nonatomic, copy) NSString *subsystemText;
@property (nonatomic, copy) NSString *categoryText;
@property (nonatomic, copy) NSString *message;
@property (nonatomic, assign) ZernLiveLevel level;

@property (nonatomic, copy) NSString *title;

@property (nonatomic, copy) NSString *summary;

@property (nonatomic, copy) NSString *displayText;
@end

@interface ZernLiveLogger : NSObject

+ (instancetype)sharedLogger;

@property (nonatomic, readonly) BOOL running;

@property (nonatomic, readonly) NSString *sourceName;

@property (nonatomic, readonly) BOOL privateStreamActive;

@property (nonatomic, readonly) NSInteger privateEventCount;

@property (nonatomic, readonly) NSInteger scannedFileCount;

@property (nonatomic, readonly) NSInteger trackedFileCount;

@property (nonatomic, copy, nullable) void (^onLine)(ZernLiveLine *line);

@property (nonatomic, copy, nullable) void (^onSourceChange)(NSString *sourceName);

@property (nonatomic, copy, nullable) void (^onTick)(void);

- (void)start;
- (void)stop;

@property (nonatomic, readonly) double loadAverage;

@property (nonatomic, readonly) NSString *freeMemoryText;

- (NSString *)diagnosticsText;

@end

NS_ASSUME_NONNULL_END
