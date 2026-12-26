#import "ZernLiveLogger.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <sys/proc.h>

extern int proc_name(int pid, void *buffer, uint32_t buffersize);
#import <mach/mach.h>
#include <stdlib.h>
#import <dlfcn.h>
#import "ZernCommon.h"

@implementation ZernLiveLine
@end

@interface ZernLiveLogger ()
@property (nonatomic, assign, readwrite) BOOL running;
@property (nonatomic, copy, readwrite) NSString *sourceName;

@property (nonatomic, assign, readwrite) BOOL privateStreamActive;
@property (nonatomic, assign, readwrite) NSInteger privateEventCount;
@property (nonatomic, assign, readwrite) NSInteger scannedFileCount;
@property (nonatomic, assign, readwrite) NSInteger trackedFileCount;
@property (nonatomic, assign, readwrite) double loadAverage;
@property (nonatomic, copy, readwrite) NSString *freeMemoryText;

@property (nonatomic, strong) id privateStream;
@property (nonatomic, strong) dispatch_source_t pollTimer;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *fileOffsets;
@property (nonatomic, strong) NSDateFormatter *timeFormatter;
@property (nonatomic, copy) NSString *streamStage;
@property (nonatomic, assign) NSUInteger pollRounds;
@property (nonatomic, copy) NSString *eventProbe;
@property (nonatomic, assign) NSUInteger probeSamples;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSString *> *pidNameCache;
@end

@implementation ZernLiveLogger

+ (instancetype)sharedLogger {
    static ZernLiveLogger *logger = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        logger = [[ZernLiveLogger alloc] init];
        logger.pidNameCache = [NSMutableDictionary dictionary];
    });
    return logger;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _sourceName = @"";
        _streamStage = ZernKnow(@"kn_0005");
        _freeMemoryText = @"-";
        _fileOffsets = [NSMutableDictionary dictionary];
        _timeFormatter = [[NSDateFormatter alloc] init];
        _timeFormatter.dateFormat = @"HH:mm:ss.SSS";
    }
    return self;
}

#pragma mark - Start / stop

- (void)start {
    if (self.running) {
        return;
    }
    self.running = YES;
    self.pollRounds = 0;

    [self startFilePolling];
    [self startPrivateStream];

    [self refreshSourceName];
}

- (void)stop {
    self.running = NO;
    if (self.privateStream) {
        id stream = self.privateStream;
        self.privateStream = nil;
        SEL invalidate = sel_registerName("invalidate");
        if ([stream respondsToSelector:invalidate]) {
            ((void (*)(id, SEL))objc_msgSend)(stream, invalidate);
        }
    }
    if (self.pollTimer) {
        dispatch_source_cancel(self.pollTimer);
        self.pollTimer = nil;
    }
    self.privateStreamActive = NO;
    self.streamStage = ZernKnow(@"kn_0006");
}

- (void)refreshSourceName {
    NSString *name = self.privateEventCount > 0 ? @"System" : @"File";
    if ([self.sourceName isEqualToString:name]) {
        return;
    }
    self.sourceName = name;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.onSourceChange) {
            self.onSourceChange(self.sourceName);
        }
    });
}

#pragma mark - Source 1: system live stream (private LoggingSupport)

- (id)send:(id)obj selector:(NSString *)name arg:(nullable id)arg {
    SEL sel = sel_registerName(name.UTF8String);
    if (!obj || ![obj respondsToSelector:sel]) {
        return nil;
    }
    if (arg) {
        return ((id (*)(id, SEL, id))objc_msgSend)(obj, sel, arg);
    }
    return ((id (*)(id, SEL))objc_msgSend)(obj, sel);
}

- (BOOL)startPrivateStream {
    void *handle = dlopen("/System/Library/PrivateFrameworks/LoggingSupport.framework/LoggingSupport", RTLD_NOW);
    if (!handle) {
        self.streamStage = ZernKnow(@"kn_0007");
        return NO;
    }

    Class storeClass = NSClassFromString(@"OSLogEventStore");
    Class liveClass = NSClassFromString(@"OSLogEventLiveStream");
    Class streamClass = NSClassFromString(@"OSLogEventStream");
    if (!storeClass || (!liveClass && !streamClass)) {
        self.streamStage = ZernKnow(@"kn_0008");
        return NO;
    }

    id localStore = [self send:(id)storeClass selector:@"localStore" arg:nil];
    if (!localStore) {
        self.streamStage = ZernKnow(@"kn_0009");
        return NO;
    }

    Class useClass = liveClass ?: streamClass;
    id alloced = [self send:(id)useClass selector:@"alloc" arg:nil];
    id stream = [self send:alloced selector:@"initWithSource:" arg:localStore];
    if (!stream) {
        stream = [self send:alloced selector:@"init" arg:nil];
    }
    if (!stream) {
        self.streamStage = ZernKnow(@"kn_0010");
        return NO;
    }

    __weak typeof(self) weakSelf = self;
    void (^handler)(id) = ^(id event) {
        [weakSelf handlePrivateEvent:event];
    };
    [self send:stream selector:@"setEventHandler:" arg:handler];

    id predicate = [NSPredicate predicateWithFormat:@"process != nil"];
    [self send:stream selector:@"setFilterPredicate:" arg:predicate];

    SEL activate = sel_registerName("activate");
    if ([stream respondsToSelector:activate]) {
        ((void (*)(id, SEL))objc_msgSend)(stream, activate);
        self.streamStage = [NSString stringWithFormat:ZernKnow(@"kn_0011"), NSStringFromClass(useClass)];
    } else {
        SEL activateWith = sel_registerName("activateWithInvalidationHandler:");
        if ([stream respondsToSelector:activateWith]) {
            ((void (*)(id, SEL, id))objc_msgSend)(stream, activateWith, nil);
            self.streamStage = [NSString stringWithFormat:ZernKnow(@"kn_0012"), NSStringFromClass(useClass)];
        } else {
            self.streamStage = ZernKnow(@"kn_0013");
            return NO;
        }
    }

    self.privateStream = stream;
    self.privateStreamActive = YES;
    return YES;
}

- (id)invoke:(id)object name:(NSString *)name {
    SEL sel = sel_registerName(name.UTF8String);
    if (!object || ![object respondsToSelector:sel]) {
        return nil;
    }
    id value = nil;
    @try {
        value = ((id (*)(id, SEL))objc_msgSend)(object, sel);
    } @catch (__unused NSException *exception) {
        value = nil;
    }
    return value;
}

- (NSInteger)invokeInteger:(id)object name:(NSString *)name {
    SEL sel = sel_registerName(name.UTF8String);
    if (!object || ![object respondsToSelector:sel]) {
        return 0;
    }
    NSInteger value = 0;
    @try {
        value = ((NSInteger (*)(id, SEL))objc_msgSend)(object, sel);
    } @catch (__unused NSException *exception) {
        value = 0;
    }
    return value;
}

- (NSArray<NSString *> *)candidateGettersForEvent:(id)event {

    static NSArray<NSString *> *whitelist = nil;
    if (!whitelist) {
        whitelist = @[@"date", @"timeZone", @"process", @"processImagePath",
                      @"processIdentifier", @"processImageUUID", @"subsystem",
                      @"category", @"composedMessage", @"formatString",
                      @"eventMessage", @"type", @"level", @"threadIdentifier",
                      @"senderImagePath", @"senderImageUUID"];
    }
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (NSString *name in whitelist) {
        if ([event respondsToSelector:sel_registerName(name.UTF8String)]) {
            [names addObject:name];
        }
    }
    return names;
}

- (NSString *)selectorCatalogForEvent:(id)event {
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    Class cls = object_getClass(event);
    int depth = 0;
    while (cls && cls != [NSObject class] && depth < 3) {
        unsigned int count = 0;
        Method *list = class_copyMethodList(cls, &count);
        for (unsigned int i = 0; i < count; i++) {
            if (method_getNumberOfArguments(list[i]) != 2) {
                continue;
            }
            [names addObject:NSStringFromSelector(method_getName(list[i]))];
        }
        free(list);
        cls = class_getSuperclass(cls);
        depth += 1;
    }
    return [names componentsJoinedByString:@", "];
}

- (NSDictionary<NSString *, id> *)fieldMapForEvent:(id)event {
    NSMutableDictionary<NSString *, id> *map = [NSMutableDictionary dictionary];
    for (NSString *name in [self candidateGettersForEvent:event]) {
        Method method = class_getInstanceMethod(object_getClass(event), sel_registerName(name.UTF8String));
        if (!method) {
            continue;
        }
        const char *encoding = method_getTypeEncoding(method);
        if (!encoding || encoding[0] == '\0') {
            continue;
        }
        char kind = encoding[0];
        @try {
            if (kind == '@') {
                id value = ((id (*)(id, SEL))objc_msgSend)(event, sel_registerName(name.UTF8String));
                if ([value isKindOfClass:[NSString class]] && [(NSString *)value length]) {
                    map[name] = value;
                } else if ([value isKindOfClass:[NSDate class]]) {
                    map[name] = value;
                } else if ([value isKindOfClass:[NSNumber class]]) {
                    map[name] = [(NSNumber *)value stringValue];
                }
            } else if (strchr("qQilIsScCB", kind)) {
                long long value = ((long long (*)(id, SEL))objc_msgSend)(event, sel_registerName(name.UTF8String));
                map[name] = @(value);
            } else if (kind == 'd' || kind == 'f') {
                double value = ((double (*)(id, SEL))objc_msgSend)(event, sel_registerName(name.UTF8String));
                map[name] = @(value);
            }
        } @catch (__unused NSException *exception) {
            continue;
        }
    }
    return map;
}

- (NSString *)firstStringIn:(NSDictionary<NSString *, id> *)map
                preferNames:(NSArray<NSString *> *)preferred
                  contains:(NSArray<NSString *> *)needles {
    for (NSString *name in preferred) {
        id value = map[name];
        if ([value isKindOfClass:[NSString class]] && [(NSString *)value length]) {
            return value;
        }
    }
    for (NSString *name in map) {
        NSString *lower = name.lowercaseString;
        BOOL hit = NO;
        for (NSString *needle in needles) {
            if ([lower containsString:needle]) {
                hit = YES;
                break;
            }
        }
        if (!hit) {
            continue;
        }
        id value = map[name];
        if ([value isKindOfClass:[NSString class]] && [(NSString *)value length]) {
            return value;
        }
    }
    return nil;
}

- (NSString *)messageFromDescription:(id)event {
    NSString *desc = nil;
    @try {
        desc = [event description];
    } @catch (__unused NSException *exception) {
        desc = nil;
    }
    if (desc.length == 0) {
        return nil;
    }
    NSRange openRange = [desc rangeOfString:@": "];
    if (openRange.location == NSNotFound) {
        return nil;
    }
    NSUInteger cursor = NSMaxRange(openRange);
    NSUInteger commas = 0;
    while (cursor < desc.length) {
        NSRange comma = [desc rangeOfString:@", " options:0 range:NSMakeRange(cursor, desc.length - cursor)];
        if (comma.location == NSNotFound) {
            break;
        }
        commas += 1;
        cursor = NSMaxRange(comma);
        if (commas == 4) {
            break;
        }
    }
    if (commas < 4) {
        return nil;
    }
    NSString *tail = [desc substringFromIndex:cursor];
    if ([tail hasSuffix:@">"]) {
        tail = [tail substringToIndex:tail.length - 1];
    }
    return [tail stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

- (NSString *)processNameForPID:(NSInteger)pid {
    if (pid <= 0) {
        return nil;
    }
    NSNumber *key = @(pid);
    NSString *cached = self.pidNameCache[key];
    if (cached) {
        return cached.length ? cached : nil;
    }
    char buffer[512] = {0};
    NSString *name = nil;
    @try {
        if (proc_name((int32_t)pid, buffer, (uint32_t)sizeof(buffer)) > 0 && buffer[0] != '\0') {
            name = [NSString stringWithUTF8String:buffer];
        }
    } @catch (__unused NSException *exception) {
        name = nil;
    }
    if (self.pidNameCache.count > 500) {
        [self.pidNameCache removeAllObjects];
    }
    self.pidNameCache[key] = name ?: @"";
    return name;
}

- (void)recordProbeForEvent:(id)event map:(NSDictionary<NSString *, id> *)map {
    if (self.probeSamples >= 4) {
        return;
    }
    self.probeSamples += 1;
    NSMutableString *probe = [NSMutableString stringWithFormat:ZernKnow(@"kn_0014"),
                              (unsigned long)self.probeSamples, NSStringFromClass(object_getClass(event))];
    [probe appendFormat:ZernKnow(@"kn_0015"), (unsigned long)map.count];
    NSArray<NSString *> *keys = [map.allKeys sortedArrayUsingSelector:@selector(compare:)];
    for (NSString *key in keys) {
        id value = map[key];
        NSString *text = [value isKindOfClass:[NSDate class]]
            ? [(NSDate *)value description]
            : [value description];
        if (text.length > 70) {
            text = [[text substringToIndex:70] stringByAppendingString:@"..."];
        }
        [probe appendFormat:@"  %@ = %@\n", key, text];
    }
    NSString *desc = [event description];
    if (desc.length > 300) {
        desc = [[desc substringToIndex:300] stringByAppendingString:@"..."];
    }
    [probe appendFormat:@"description = %@\n", desc];
    [probe appendFormat:ZernKnow(@"kn_0016"), [self selectorCatalogForEvent:event]];
    [probe appendString:@"\n"];
    NSString *existing = self.eventProbe ?: @"";
    if (existing.length < 3500) {
        self.eventProbe = [existing stringByAppendingString:probe];
    }
}

- (void)handlePrivateEvent:(id)event {
    if (!self.running || !event) {
        return;
    }
    self.privateEventCount += 1;

    NSDictionary<NSString *, id> *map = [self fieldMapForEvent:event];
    [self recordProbeForEvent:event map:map];

    ZernLiveLine *line = [[ZernLiveLine alloc] init];

    id dateValue = map[@"date"];
    line.date = [dateValue isKindOfClass:[NSDate class]] ? dateValue : [NSDate date];

    NSString *process = [self firstStringIn:map
                                preferNames:@[@"process"]
                                    contains:@[@"processname"]];
    if (process.length == 0) {
        NSString *path = [self firstStringIn:map
                                 preferNames:@[@"processImagePath", @"senderImagePath"]
                                     contains:@[@"imagepath"]];
        if (path.length) {
            process = [path lastPathComponent];
        }
    }
    if (process.length == 0) {
        process = [self firstStringIn:map preferNames:@[@"processimagepath"] contains:@[@"process"]];
    }
    id pidValue = map[@"processIdentifier"] ?: map[@"pid"];
    line.pid = [pidValue respondsToSelector:@selector(integerValue)] ? [pidValue integerValue] : 0;

    if (process.length == 0 && line.pid > 0) {
        process = [self processNameForPID:line.pid];
    }
    line.process = process ?: @"";

    line.subsystemText = [self firstStringIn:map preferNames:@[@"subsystem"] contains:@[@"subsystem"]] ?: @"";
    line.categoryText = [self firstStringIn:map preferNames:@[@"category"] contains:@[@"category"]] ?: @"";

    NSString *message = [self firstStringIn:map
                                preferNames:@[@"composedMessage", @"eventMessage", @"formatString"]
                                    contains:@[@"message", @"format"]];
    if (message.length == 0) {
        message = [self messageFromDescription:event];
    }
    line.message = message ?: @"";

    NSInteger level = 0;
    id typeValue = map[@"type"] ?: map[@"messageType"] ?: map[@"level"];
    if ([typeValue respondsToSelector:@selector(integerValue)]) {
        level = [typeValue integerValue];
    }
    line.level = (ZernLiveLevel)MIN(MAX(level, 0), 4);
    line.title = line.process.length ? line.process : (line.subsystemText.length ? line.subsystemText : @"os_log");
    line.summary = line.message.length ? line.message : [NSString stringWithFormat:@"%@ %@",
                                                         line.subsystemText, line.categoryText];

    [self refreshSourceName];
    [self finishLine:line];
}

#pragma mark - Source 2: 1s log-file delta polling

- (NSArray<NSString *> *)pollDirectories {
    return @[
        @"/private/var/mobile/Library/Logs/CrashReporter",
        @"/var/mobile/Library/Logs/CrashReporter",
        @"/private/var/mobile/Library/Logs/CrashReporter/DiagnosticLogs",
        @"/private/var/mobile/Library/Logs/DiagnosticLogs",
        @"/private/var/mobile/Library/Logs",
        @"/private/var/log/com.apple.xpc.launchd",
        @"/private/var/log",
        @"/var/log"
    ];
}

- (void)startFilePolling {
    dispatch_queue_t queue = dispatch_queue_create("com.feng.zern.livepoll", DISPATCH_QUEUE_SERIAL);
    self.pollTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
    dispatch_source_set_timer(self.pollTimer,
                              dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)),
                              (uint64_t)(1.0 * NSEC_PER_SEC),
                              (uint64_t)(0.1 * NSEC_PER_SEC));
    __weak typeof(self) weakSelf = self;
    dispatch_source_set_event_handler(self.pollTimer, ^{
        [weakSelf pollOnce];
    });
    dispatch_resume(self.pollTimer);
}

- (void)pollOnce {
    if (!self.running) {
        return;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    NSUInteger budget = 240;
    NSInteger scanned = 0;

    for (NSString *dir in [self pollDirectories]) {
        if (budget == 0) {
            break;
        }
        NSArray<NSString *> *names = [fm contentsOfDirectoryAtPath:dir error:nil];
        for (NSString *name in names) {
            if (budget == 0) {
                break;
            }
            budget -= 1;

            if ([name hasPrefix:@"."]) {
                continue;
            }
            BOOL knownExtension = [name hasSuffix:@".ips"] || [name hasSuffix:@".log"] ||
                                  [name hasSuffix:@".txt"] || [name hasSuffix:@".panic"] ||
                                  [name hasSuffix:@".diag"] || [name hasSuffix:@".tailspin"] ||
                                  [name hasSuffix:@".synced"];
            if (!knownExtension) {
                continue;
            }

            NSString *path = [dir stringByAppendingPathComponent:name];
            NSDictionary *attrs = [fm attributesOfItemAtPath:path error:nil];
            if (![attrs[NSFileType] isEqualToString:NSFileTypeRegular]) {
                continue;
            }
            scanned += 1;

            unsigned long long size = [attrs[NSFileSize] unsignedLongLongValue];
            if (size > 4 * 1024 * 1024) {
                continue;
            }

            NSNumber *offset = self.fileOffsets[path];
            if (!offset) {
                self.fileOffsets[path] = @(size);
                if (self.pollRounds > 0) {
                    [self emitFile:name line:ZernKnow(@"kn_0017") level:ZernLiveLevelInfo];
                }
                continue;
            }
            if (size <= offset.unsignedLongLongValue) {
                continue;
            }

            NSData *delta = [self readFrom:path offset:offset.unsignedLongLongValue];
            self.fileOffsets[path] = @(size);
            if (delta.length == 0) {
                continue;
            }
            NSString *text = [[NSString alloc] initWithData:delta encoding:NSUTF8StringEncoding];
            if (!text) {
                text = [[NSString alloc] initWithData:delta encoding:NSISOLatin1StringEncoding];
            }
            if (text.length == 0) {
                continue;
            }
            for (NSString *raw in [text componentsSeparatedByString:@"\n"]) {
                NSString *trimmed = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                if (trimmed.length == 0) {
                    continue;
                }
                [self emitFile:name line:trimmed level:ZernLiveLevelDefault];
            }
        }
    }

    self.pollRounds += 1;
    self.scannedFileCount = scanned;
    self.trackedFileCount = (NSInteger)self.fileOffsets.count;

    [self refreshMetrics];

    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.onTick) {
            self.onTick();
        }
    });
}

- (void)refreshMetrics {
    double loads[3] = {0, 0, 0};
    getloadavg(loads, 3);
    self.loadAverage = loads[0];

    mach_port_t host = mach_host_self();
    vm_statistics64_data_t vmstat;
    mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
    if (host_statistics64(host, HOST_VM_INFO64, (host_info64_t)&vmstat, &count) == KERN_SUCCESS) {
        unsigned long long pageSize = vm_page_size;
        unsigned long long freeBytes = (unsigned long long)(vmstat.free_count + vmstat.inactive_count) * pageSize;
        self.freeMemoryText = [NSString stringWithFormat:@"%.1f GB", (double)freeBytes / 1073741824.0];
    }
}

- (NSData *)readFrom:(NSString *)path offset:(unsigned long long)offset {
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingAtPath:path];
    if (!handle) {
        return nil;
    }
    NSData *data = nil;
    @try {
        [handle seekToFileOffset:offset];
        data = [handle readDataToEndOfFile];
    } @catch (__unused NSException *exception) {
        data = nil;
    }
    [handle closeFile];
    return data;
}

- (void)emitFile:(NSString *)fileName line:(NSString *)text level:(ZernLiveLevel)level {
    if (!self.running) {
        return;
    }
    ZernLiveLine *line = [[ZernLiveLine alloc] init];
    line.date = [NSDate date];
    line.process = @"";
    line.title = fileName;
    line.summary = text;
    line.message = [NSString stringWithFormat:@"%@\n%@", fileName, text];
    line.level = level;
    [self finishLine:line];
}

#pragma mark - Output

- (void)finishLine:(ZernLiveLine *)line {
    if (line.title.length == 0) {
        line.title = line.process.length ? line.process : ZernKnow(@"kn_0018");
    }
    if (line.summary.length == 0) {
        line.summary = line.message ?: @"";
    }

    NSString *stamp = [self.timeFormatter stringFromDate:line.date];
    if (line.process.length) {
        line.displayText = [NSString stringWithFormat:@"%@ %@  %@", stamp, line.process, line.message ?: @""];
    } else {
        line.displayText = [NSString stringWithFormat:@"%@  %@", stamp, line.message ?: @""];
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.onLine) {
            self.onLine(line);
        }
    });
}

#pragma mark - Self check

- (NSString *)diagnosticsText {
    void *handle = dlopen("/System/Library/PrivateFrameworks/LoggingSupport.framework/LoggingSupport", RTLD_NOW);
    NSString *frameworkState = handle ? ZernKnow(@"kn_0019") : [NSString stringWithFormat:ZernKnow(@"kn_0020"), dlerror() ?: "unknown"];

    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    [lines addObject:[NSString stringWithFormat:ZernKnow(@"kn_0021"), frameworkState]];
    [lines addObject:[NSString stringWithFormat:ZernKnow(@"kn_0022"), NSClassFromString(@"OSLogEventStore") ? ZernKnow(@"kn_0023") : ZernKnow(@"kn_0024")]];
    [lines addObject:[NSString stringWithFormat:ZernKnow(@"kn_0025"), NSClassFromString(@"OSLogEventLiveStream") ? ZernKnow(@"kn_0026") : ZernKnow(@"kn_0027")]];
    [lines addObject:[NSString stringWithFormat:ZernKnow(@"kn_0028"), NSClassFromString(@"OSLogEventStream") ? ZernKnow(@"kn_0029") : ZernKnow(@"kn_0030")]];
    [lines addObject:[NSString stringWithFormat:ZernKnow(@"kn_0031"), self.streamStage ?: @"-"]];
    [lines addObject:[NSString stringWithFormat:ZernKnow(@"kn_0032"), (long)self.privateEventCount]];
    [lines addObject:[NSString stringWithFormat:ZernKnow(@"kn_0033"),
                      (long)self.scannedFileCount, (long)self.trackedFileCount]];
    [lines addObject:[NSString stringWithFormat:ZernKnow(@"kn_0034"), (unsigned long)self.pollRounds]];
    if (self.eventProbe.length) {
        [lines addObject:ZernKnow(@"kn_0035")];
        [lines addObject:self.eventProbe];
    }

    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *dir in [self pollDirectories]) {
        BOOL isDir = NO;
        BOOL exists = [fm fileExistsAtPath:dir isDirectory:&isDir];
        BOOL readable = exists && [fm isReadableFileAtPath:dir];
        [lines addObject:[NSString stringWithFormat:@"%@ %@", dir, exists ? (readable ? ZernKnow(@"kn_0036") : ZernKnow(@"kn_0037")) : ZernKnow(@"kn_0038")]];
    }
    return [lines componentsJoinedByString:@"\n"];
}

@end
