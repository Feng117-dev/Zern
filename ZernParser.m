#import "ZernParser.h"
#import "ZernCommon.h"
#import "ZernIconStore.h"

#pragma mark -

@implementation ZernLogItem
- (NSString *)displayTitle {
    if (self.procName.length > 0) {
        return self.procName;
    }
    return self.fileName;
}
@end

#pragma mark -

@implementation ZernCrashReport

+ (NSDictionary *)bodyDictionaryFromText:(NSString *)text {
    NSData *whole = [text dataUsingEncoding:NSUTF8StringEncoding];
    id obj = whole ? [NSJSONSerialization JSONObjectWithData:whole options:0 error:nil] : nil;
    if ([obj isKindOfClass:[NSDictionary class]]) {
        NSDictionary *dict = obj;
        if (dict[@"threads"] || dict[@"usedImages"]) {
            return dict;
        }
    }
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (![trimmed hasPrefix:@"{"]) {
            continue;
        }
        NSData *data = [trimmed dataUsingEncoding:NSUTF8StringEncoding];
        id parsed = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if ([parsed isKindOfClass:[NSDictionary class]]) {
            NSDictionary *dict = parsed;
            if (dict[@"threads"] || dict[@"usedImages"]) {
                return dict;
            }
        }
    }
    return nil;
}

+ (instancetype)reportFromText:(NSString *)text {
    ZernCrashReport *report = [[ZernCrashReport alloc] init];
    report.threadFrames = @[];
    report.imageLines = @[];
    report.triggeredThread = -1;

    NSDictionary *body = [self bodyDictionaryFromText:text];
    if (!body) {
        return report;
    }

    NSMutableArray<NSString *> *imageNames = [NSMutableArray array];
    NSArray *usedImages = body[@"usedImages"];
    NSMutableArray<NSString *> *imageLines = [NSMutableArray array];
    if ([usedImages isKindOfClass:[NSArray class]]) {
        for (NSDictionary *img in usedImages) {
            if (![img isKindOfClass:[NSDictionary class]]) {
                [imageNames addObject:@"?"];
                continue;
            }
            NSString *name = img[@"name"];
            if (![name isKindOfClass:[NSString class]] || name.length == 0) {
                name = @"?";
            }
            [imageNames addObject:name];
            NSNumber *base = img[@"base"];
            if ([base isKindOfClass:[NSNumber class]]) {
                [imageLines addObject:[NSString stringWithFormat:@"%@  0x%llx", name, base.unsignedLongLongValue]];
            } else {
                [imageLines addObject:name];
            }
        }
    }
    report.imageLines = imageLines;

    NSDictionary *exception = body[@"exception"];
    if ([exception isKindOfClass:[NSDictionary class]]) {
        NSString *type = exception[@"type"];
        NSNumber *code = exception[@"code"];
        NSNumber *signal = exception[@"signal"];
        NSString *text = [type isKindOfClass:[NSString class]] ? type : nil;
        if (text.length == 0) {
            text = nil;
        }
        if (signal && signal.integerValue != 0) {
            text = text.length ? [NSString stringWithFormat:@"%@ · signal %ld", text, (long)signal.integerValue] : [NSString stringWithFormat:@"signal %ld", (long)signal.integerValue];
        }
        if (code && code.integerValue != 0 && text.length) {
            text = [NSString stringWithFormat:@"%@ · code %ld", text, (long)code.integerValue];
        }
        report.exceptionType = text;
    }
    if (report.exceptionType.length == 0) {
        NSString *signal = body[@"signal"];
        if ([signal isKindOfClass:[NSString class]]) {
            report.exceptionType = signal;
        }
    }
    NSDictionary *termination = body[@"termination"];
    if ([termination isKindOfClass:[NSDictionary class]]) {
        NSString *reason = termination[@"reason"];
        if ([reason isKindOfClass:[NSString class]] && reason.length > 0) {
            report.terminationReason = reason;
        }
    }
    if (report.terminationReason.length == 0) {
        id asi = body[@"asi"];
        if ([asi isKindOfClass:[NSDictionary class]]) {
            NSArray *details = asi[@"details"];
            if ([details isKindOfClass:[NSArray class]] && details.count > 0) {
                NSMutableArray *strings = [NSMutableArray array];
                for (id item in details) {
                    if ([item isKindOfClass:[NSString class]]) {
                        [strings addObject:item];
                    }
                }
                if (strings.count) {
                    report.terminationReason = [strings componentsJoinedByString:@" "];
                }
            }
        }
    }

    NSArray *threads = body[@"threads"];
    if ([threads isKindOfClass:[NSArray class]] && threads.count > 0) {
        NSMutableArray<NSArray<NSString *> *> *allThreads = [NSMutableArray array];
        NSInteger index = 0;
        for (NSDictionary *thread in threads) {
            if (![thread isKindOfClass:[NSDictionary class]]) {
                index++;
                continue;
            }
            if ([thread[@"triggered"] boolValue]) {
                report.triggeredThread = index;
            }
            NSMutableArray<NSString *> *frames = [NSMutableArray array];
            NSArray *frameList = thread[@"frames"];
            if ([frameList isKindOfClass:[NSArray class]]) {
                NSInteger frameNo = 0;
                for (NSDictionary *frame in frameList) {
                    if (![frame isKindOfClass:[NSDictionary class]]) {
                        continue;
                    }
                    NSInteger imageIndex = [frame[@"imageIndex"] integerValue];
                    NSString *imageName = (imageIndex >= 0 && imageIndex < (NSInteger)imageNames.count)
                        ? imageNames[imageIndex] : @"?";
                    NSString *symbol = frame[@"symbol"];
                    NSNumber *symbolLocation = frame[@"symbolLocation"];
                    NSNumber *imageOffset = frame[@"imageOffset"];

                    NSString *line = nil;
                    if ([symbol isKindOfClass:[NSString class]] && symbol.length > 0) {
                        if ([symbolLocation isKindOfClass:[NSNumber class]]) {
                            line = [NSString stringWithFormat:@"%-2ld %@  %@ + %ld", (long)frameNo, imageName, symbol, (long)symbolLocation.integerValue];
                        } else {
                            line = [NSString stringWithFormat:@"%-2ld %@  %@", (long)frameNo, imageName, symbol];
                        }
                    } else if ([imageOffset isKindOfClass:[NSNumber class]]) {
                        line = [NSString stringWithFormat:@"%-2ld %@  0x%llx", (long)frameNo, imageName, imageOffset.unsignedLongLongValue];
                    } else {
                        line = [NSString stringWithFormat:@"%-2ld %@", (long)frameNo, imageName];
                    }
                    [frames addObject:line];
                    frameNo++;
                }
            }
            [allThreads addObject:frames];
            index++;
        }
        report.threadFrames = allThreads;
        report.hasStack = allThreads.count > 0;
        if (report.triggeredThread < 0 && allThreads.count > 0) {
            report.triggeredThread = 0;
        }
    }

    return report;
}

@end

@implementation ZernParseResult
- (instancetype)init {
    self = [super init];
    if (self) {
        _typeName = @"";
        _detail = @"";
        _tip = @"";
        _keywords = @[];
    }
    return self;
}
@end

#pragma mark -

static BOOL ZernRegexMatches(NSString *pattern, NSString *text) {
    if (text.length == 0) {
        return NO;
    }
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:nil];
    if (!re) {
        return NO;
    }
    return [re numberOfMatchesInString:text options:0 range:NSMakeRange(0, text.length)] > 0;
}

static NSString *ZernRegexFirst(NSString *pattern, NSString *text) {
    if (text.length == 0) {
        return nil;
    }
    NSError *err = nil;
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pattern
                                                                       options:NSRegularExpressionCaseInsensitive
                                                                         error:&err];
    if (!re) {
        return nil;
    }
    NSTextCheckingResult *m = [re firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
    if (!m || m.numberOfRanges < 2) {
        return nil;
    }
    NSRange r = [m rangeAtIndex:1];
    if (r.location == NSNotFound) {
        return nil;
    }
    return [text substringWithRange:r];
}

static NSString *ZernReadHead(NSString *path, NSUInteger maxBytes) {
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:path];
    if (!fh) {
        return nil;
    }
    NSData *data = nil;
    @try {
        data = [fh readDataOfLength:maxBytes];
    } @catch (__unused NSException *e) {
        data = nil;
    }
    @try { [fh closeFile]; } @catch (__unused NSException *e) {}
    if (data.length == 0) {
        return nil;
    }
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!text) {
        text = [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
    }
    return text;
}

static NSArray<NSDictionary *> *ZernPatternTable(void) {
    static NSArray<NSDictionary *> *table = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        table = @[
            @{@"t": ZernKnow(@"kn_0039"),
              @"w": @[@"0x8badf00d"],
              @"d": ZernKnow(@"kn_0040"),
              @"p": ZernKnow(@"kn_0041"),
              @"k": @(ZernLogKindWatchdog)},
            @{@"t": ZernKnow(@"kn_0042"),
              @"w": @[@"0xbad22222"],
              @"d": ZernKnow(@"kn_0043"),
              @"p": ZernKnow(@"kn_0044"),
              @"k": @(ZernLogKindOtherSystem)},
            @{@"t": ZernKnow(@"kn_0045"),
              @"w": @[@"0xdead10cc"],
              @"d": ZernKnow(@"kn_0046"),
              @"p": ZernKnow(@"kn_0047"),
              @"k": @(ZernLogKindAppCrash)},
            @{@"t": ZernKnow(@"kn_0048"),
              @"w": @[@"0xc00010ff"],
              @"d": ZernKnow(@"kn_0049"),
              @"p": ZernKnow(@"kn_0050"),
              @"k": @(ZernLogKindOtherSystem)},
            @{@"t": ZernKnow(@"kn_0051"),
              @"w": @[@"0xdeadfa11"],
              @"d": ZernKnow(@"kn_0052"),
              @"p": ZernKnow(@"kn_0053"),
              @"k": @(ZernLogKindAppCrash)},
            @{@"t": ZernKnow(@"kn_0054"),
              @"w": @[@"0x2bad45ec", @"bad tailq"],
              @"d": ZernKnow(@"kn_0055"),
              @"p": ZernKnow(@"kn_0056"),
              @"k": @(ZernLogKindKernelPanic)},
            @{@"t": ZernKnow(@"kn_0057"),
              @"w": @[@"panic(cpu", @"panicString", @"debugger message", @"kernel panic", @"panic-full"],
              @"d": ZernKnow(@"kn_0058"),
              @"p": ZernKnow(@"kn_0059"),
              @"k": @(ZernLogKindKernelPanic)},
            @{@"t": ZernKnow(@"kn_0060"),
              @"w": @[@"no successful checkins from", @"userspace watchdog timeout", @"watchdog timeout", @"checkin with launchd"],
              @"d": ZernKnow(@"kn_0061"),
              @"p": ZernKnow(@"kn_0062"),
              @"k": @(ZernLogKindWatchdog)},
            @{@"t": ZernKnow(@"kn_0063"),
              @"w": @[@"thermalmonitord", @"thermal pressure", @"thermalmonitor", @"thermal warning"],
              @"d": ZernKnow(@"kn_0064"),
              @"p": ZernKnow(@"kn_0065"),
              @"k": @(ZernLogKindOtherSystem)},
            @{@"t": ZernKnow(@"kn_0066"),
              @"w": @[@"ans2", @"appleans", @"nvme", @"apfs", @"iostoragenvme"],
              @"d": ZernKnow(@"kn_0067"),
              @"p": ZernKnow(@"kn_0068"),
              @"k": @(ZernLogKindKernelPanic)},
            @{@"t": ZernKnow(@"kn_0069"),
              @"w": @[@"sepmonitord", @"sep panic", @"sepmanager"],
              @"d": ZernKnow(@"kn_0070"),
              @"p": ZernKnow(@"kn_0071"),
              @"k": @(ZernLogKindKernelPanic)},
            @{@"t": ZernKnow(@"kn_0072"),
              @"w": @[@"aop panic", @"appleaop", @"aopfirmware"],
              @"d": ZernKnow(@"kn_0073"),
              @"p": ZernKnow(@"kn_0074"),
              @"k": @(ZernLogKindKernelPanic)},
            @{@"t": ZernKnow(@"kn_0075"),
              @"w": @[@"iogpu", @"agx", @"mtlcommandbuffer", @"metal error"],
              @"d": ZernKnow(@"kn_0076"),
              @"p": ZernKnow(@"kn_0077"),
              @"k": @(ZernLogKindKernelPanic)},
            @{@"t": ZernKnow(@"kn_0078"),
              @"w": @[@"pmap", @"zalloc", @"zone element", @"zone_map", @"vm_page"],
              @"d": ZernKnow(@"kn_0079"),
              @"p": ZernKnow(@"kn_0080"),
              @"k": @(ZernLogKindKernelPanic)},
            @{@"t": ZernKnow(@"kn_0081"),
              @"w": @[@"baseband", @"commcenter", @"modem", @"bbupdater"],
              @"d": ZernKnow(@"kn_0082"),
              @"p": ZernKnow(@"kn_0083"),
              @"k": @(ZernLogKindOtherSystem)},
            @{@"t": ZernKnow(@"kn_0084"),
              @"w": @[@"iboot", @"softwareupdate", @"otadelivery", @"updatebrain"],
              @"d": ZernKnow(@"kn_0085"),
              @"p": ZernKnow(@"kn_0086"),
              @"k": @(ZernLogKindOtherSystem)},
            @{@"t": ZernKnow(@"kn_0087"),
              @"w": @[@"spinlock timeout", @"deadlock", @"lock inversion", @"stuck on lock"],
              @"d": ZernKnow(@"kn_0088"),
              @"p": ZernKnow(@"kn_0089"),
              @"k": @(ZernLogKindAppHang)},
            @{@"t": ZernKnow(@"kn_0090"),
              @"w": @[@"stack guard", @"stack corruption", @"stack overflow", @"guard page"],
              @"d": ZernKnow(@"kn_0091"),
              @"p": ZernKnow(@"kn_0092"),
              @"k": @(ZernLogKindAppCrash)},
            @{@"t": ZernKnow(@"kn_0093"),
              @"w": @[@"kern_invalid_address", @"exc_bad_access", @"segv_maperr", @"segv_accerr", @"objc_msgsend"],
              @"d": ZernKnow(@"kn_0094"),
              @"p": ZernKnow(@"kn_0095"),
              @"k": @(ZernLogKindAppCrash)},
            @{@"t": ZernKnow(@"kn_0096"),
              @"w": @[@"exc_guard"],
              @"d": ZernKnow(@"kn_0097"),
              @"p": ZernKnow(@"kn_0098"),
              @"k": @(ZernLogKindAppCrash)},
            @{@"t": ZernKnow(@"kn_0099"),
              @"w": @[@"exc_resource", @"wakeups", @"resource limit", @"cpu_limits"],
              @"d": ZernKnow(@"kn_0100"),
              @"p": ZernKnow(@"kn_0101"),
              @"k": @(ZernLogKindCPUKill)},
            @{@"t": ZernKnow(@"kn_0102"),
              @"w": @[@"exc_breakpoint", @"exc_bad_instruction", @"sigill", @"sigtrap", @"ud2", @"fatal error"],
              @"d": ZernKnow(@"kn_0103"),
              @"p": ZernKnow(@"kn_0104"),
              @"k": @(ZernLogKindAppCrash)},
            @{@"t": ZernKnow(@"kn_0105"),
              @"w": @[@"nsexception", @"uncaught exception", @"terminating due to uncaught"],
              @"d": ZernKnow(@"kn_0106"),
              @"p": ZernKnow(@"kn_0107"),
              @"k": @(ZernLogKindAppCrash)},
            @{@"t": ZernKnow(@"kn_0108"),
              @"w": @[@"library not loaded", @"image not found", @"symbol not found", @"dlopen failure"],
              @"d": ZernKnow(@"kn_0109"),
              @"p": ZernKnow(@"kn_0110"),
              @"k": @(ZernLogKindAppCrash)},
            @{@"t": ZernKnow(@"kn_0111"),
              @"w": @[@"cdhash", @"code signature", @"amfi", @"invalid signature", @"codesigning"],
              @"d": ZernKnow(@"kn_0112"),
              @"p": ZernKnow(@"kn_0113"),
              @"k": @(ZernLogKindOtherSystem)},
            @{@"t": ZernKnow(@"kn_0114"),
              @"w": @[@"sandbox violation", @"deny(1) ", @"deny file-write", @"sandboxd"],
              @"d": ZernKnow(@"kn_0115"),
              @"p": ZernKnow(@"kn_0116"),
              @"k": @(ZernLogKindOtherSystem)},
            @{@"t": ZernKnow(@"kn_0117"),
              @"w": @[@"disk writes", @"out of space", @"enospc", @"no space left", @"diskimages"],
              @"d": ZernKnow(@"kn_0118"),
              @"p": ZernKnow(@"kn_0119"),
              @"k": @(ZernLogKindDiskWrites)},
            @{@"t": ZernKnow(@"kn_0120"),
              @"w": @[@"heap corruption", @"double free", @"malloc_error", @"corrupted heap"],
              @"d": ZernKnow(@"kn_0121"),
              @"p": ZernKnow(@"kn_0122"),
              @"k": @(ZernLogKindAppCrash)},
            @{@"t": ZernKnow(@"kn_0123"),
              @"w": @[@"jetsam", @"per-process-limit", @"vm-pageshortage", @"highwater", @"memorystatus"],
              @"d": ZernKnow(@"kn_0124"),
              @"p": ZernKnow(@"kn_0125"),
              @"k": @(ZernLogKindJetsam)},
            @{@"t": ZernKnow(@"kn_0126"),
              @"w": @[@"apphang", @"hang detected", @"not responding", @"busy spin"],
              @"d": ZernKnow(@"kn_0127"),
              @"p": ZernKnow(@"kn_0128"),
              @"k": @(ZernLogKindAppHang)},
            @{@"t": ZernKnow(@"kn_0129"),
              @"w": @[@"exc_crash"],
              @"d": ZernKnow(@"kn_0130"),
              @"p": ZernKnow(@"kn_0131"),
              @"k": @(ZernLogKindAppCrash)}
        ];
    });
    return table;
}

static NSDictionary<NSString *, NSArray<NSString *> *> *ZernSignalTable(void) {
    static NSDictionary *table = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        table = @{
            @"sigabrt": @[ZernKnow(@"kn_0132"), ZernKnow(@"kn_0133")],
            @"sigsegv": @[ZernKnow(@"kn_0134"), ZernKnow(@"kn_0135")],
            @"sigbus": @[ZernKnow(@"kn_0136"), ZernKnow(@"kn_0137")],
            @"sigill":  @[ZernKnow(@"kn_0138"), ZernKnow(@"kn_0139")],
            @"sigtrap": @[ZernKnow(@"kn_0140"), ZernKnow(@"kn_0141")],
            @"sigkill": @[ZernKnow(@"kn_0142"), ZernKnow(@"kn_0143")],
            @"sigpipe": @[ZernKnow(@"kn_0144"), ZernKnow(@"kn_0145")],
            @"sighup":  @[ZernKnow(@"kn_0146"), ZernKnow(@"kn_0147")],
            @"sigint":  @[ZernKnow(@"kn_0148"), ZernKnow(@"kn_0149")],
            @"sigterm": @[ZernKnow(@"kn_0150"), ZernKnow(@"kn_0151")],
            @"sigquit": @[ZernKnow(@"kn_0152"), ZernKnow(@"kn_0153")],
            @"sigfpe":  @[ZernKnow(@"kn_0154"), ZernKnow(@"kn_0155")],
            @"sigsys":  @[ZernKnow(@"kn_0156"), ZernKnow(@"kn_0157")],
            @"sigxcpu": @[ZernKnow(@"kn_0158"), ZernKnow(@"kn_0159")],
            @"sigxfsz": @[ZernKnow(@"kn_0160"), ZernKnow(@"kn_0161")],
            @"sigemt":  @[ZernKnow(@"kn_0162"), ZernKnow(@"kn_0163")],
            @"sigalrm": @[ZernKnow(@"kn_0164"), ZernKnow(@"kn_0165")],
            @"sigusr1": @[ZernKnow(@"kn_0166"), ZernKnow(@"kn_0167")],
            @"sigusr2": @[ZernKnow(@"kn_0168"), ZernKnow(@"kn_0169")],
            @"sigstop": @[ZernKnow(@"kn_0170"), ZernKnow(@"kn_0171")],
            @"sigprof": @[ZernKnow(@"kn_0172"), ZernKnow(@"kn_0173")],
            @"sigvtalrm": @[ZernKnow(@"kn_0174"), ZernKnow(@"kn_0175")],
            @"sigwinch": @[ZernKnow(@"kn_0176"), ZernKnow(@"kn_0177")],
            @"siginfo": @[ZernKnow(@"kn_0178"), ZernKnow(@"kn_0179")]
        };
    });
    return table;
}

static NSDictionary<NSNumber *, NSArray<NSString *> *> *ZernBugTypeTable(void) {
    static NSDictionary *table = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        table = @{
            @109: @[ZernKnow(@"kn_0180"), ZernKnow(@"kn_0181")],
            @110: @[ZernKnow(@"kn_0182"), ZernKnow(@"kn_0183")],
            @115: @[ZernKnow(@"kn_0184"), ZernKnow(@"kn_0185")],
            @120: @[ZernKnow(@"kn_0186"), ZernKnow(@"kn_0187")],
            @125: @[ZernKnow(@"kn_0188"), ZernKnow(@"kn_0189")],
            @134: @[ZernKnow(@"kn_0190"), ZernKnow(@"kn_0191")],
            @140: @[ZernKnow(@"kn_0192"), ZernKnow(@"kn_0193")],
            @145: @[ZernKnow(@"kn_0194"), ZernKnow(@"kn_0195")],
            @173: @[ZernKnow(@"kn_0196"), ZernKnow(@"kn_0197")],
            @179: @[ZernKnow(@"kn_0198"), ZernKnow(@"kn_0199")],
            @193: @[ZernKnow(@"kn_0200"), ZernKnow(@"kn_0201")],
            @198: @[ZernKnow(@"kn_0202"), ZernKnow(@"kn_0203")],
            @202: @[ZernKnow(@"kn_0204"), ZernKnow(@"kn_0205")],
            @206: @[ZernKnow(@"kn_0206"), ZernKnow(@"kn_0207")],
            @210: @[ZernKnow(@"kn_0208"), ZernKnow(@"kn_0209")],
            @227: @[ZernKnow(@"kn_0210"), ZernKnow(@"kn_0211")],
            @246: @[ZernKnow(@"kn_0212"), ZernKnow(@"kn_0213")],
            @288: @[ZernKnow(@"kn_0214"), ZernKnow(@"kn_0215")],
            @298: @[ZernKnow(@"kn_0216"), ZernKnow(@"kn_0217")],
            @309: @[ZernKnow(@"kn_0218"), ZernKnow(@"kn_0219")],
            @310: @[ZernKnow(@"kn_0220"), ZernKnow(@"kn_0221")],
            @313: @[ZernKnow(@"kn_0222"), ZernKnow(@"kn_0223")]
        };
    });
    return table;
}

#pragma mark -

@interface ZernParser ()
@property (nonatomic, strong) NSCache<NSNumber *, UIImage *> *iconCache;
@end

@implementation ZernParser

+ (instancetype)sharedParser {
    static ZernParser *parser = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        parser = [[ZernParser alloc] init];
    });
    return parser;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _iconCache = [[NSCache alloc] init];
    }
    return self;
}

#pragma mark - List metadata

- (BOOL)isAppLogFileName:(NSString *)fileName {
    NSString *lower = fileName.lowercaseString;
    NSArray *systemMarkers = @[@"jetsamevent", @"resetcounter", @"panic-full", @"panic",
                               @"kernelpanic", @"daemon", @"resource", @"watchdogevent",
                               @"stacks", @"spin", @"hang"];
    for (NSString *marker in systemMarkers) {
        if ([lower containsString:marker]) {
            return NO;
        }
    }
    return ZernRegexMatches(@"^[^.]+-\\d{4}-\\d{2}-\\d{2}-\\d{6}\\.ips$", fileName);
}

- (void)fillMetaForItem:(ZernLogItem *)item {
    NSString *fileName = item.fileName;
    NSString *lowerName = fileName.lowercaseString;
    NSString *head = ZernReadHead(item.filePath, 16384);

    item.appLog = [self isAppLogFileName:fileName];

    NSString *bugStr = ZernRegexFirst(@"\"bug_type\"\\s*:\\s*\"?(\\d+)\"?", head);
    item.bugType = bugStr.integerValue;

    NSString *proc = ZernRegexFirst(@"\"procName\"\\s*:\\s*\"([^\"]+)\"", head);
    if (!proc) {
        proc = ZernRegexFirst(@"\"app_name\"\\s*:\\s*\"([^\"]+)\"", head);
    }
    if (!proc) {
        proc = ZernRegexFirst(@"\"process\"\\s*:\\s*\"([^\"]+)\"", head);
    }
    if (!proc && ([lowerName containsString:@"jetsam"] || item.bugType == 120)) {
        proc = ZernRegexFirst(@"\"name\"\\s*:\\s*\"([^\"]+)\"", head);
    }
    item.procName = proc;

    NSString *bundle = ZernRegexFirst(@"\"bundleID\"\\s*:\\s*\"([^\"]+)\"", head);
    if (!bundle) {
        bundle = ZernRegexFirst(@"\"CFBundleIdentifier\"\\s*:\\s*\"([^\"]+)\"", head);
    }
    item.bundleID = bundle;

    BOOL panicByName = [lowerName containsString:@"panic"];
    item.risky = panicByName || item.bugType == 115 || item.bugType == 193;

    if (panicByName) {
        item.kind = ZernLogKindKernelPanic;
    } else if ([lowerName containsString:@"jetsam"] || item.bugType == 120) {
        item.kind = ZernLogKindJetsam;
    } else if (item.bugType == 206) {
        item.kind = ZernLogKindCPUKill;
    } else if (item.bugType == 134) {
        item.kind = ZernLogKindAppHang;
    } else if (item.bugType == 298) {
        item.kind = ZernLogKindDiskWrites;
    } else if (item.bugType == 309) {
        item.kind = ZernLogKindDaemon;
    } else if ([lowerName containsString:@"resetcounter"] || item.bugType == 115) {
        item.kind = ZernLogKindWatchdog;
    } else if (item.appLog) {
        item.kind = ZernLogKindAppCrash;
    } else {
        item.kind = ZernLogKindOtherSystem;
    }

    item.metaLoaded = YES;
}

#pragma mark - Batch read

+ (NSArray<NSString *> *)logDirectories {
    return @[ @"/private/var/mobile/Library/Logs/CrashReporter",
              @"/private/var/mobile/Library/Logs/DiagnosticReports" ];
}

+ (NSArray<ZernLogItem *> *)loadAllLogItems {
    [[ZernIconStore sharedStore] prepareIfNeeded];

    NSMutableArray<ZernLogItem *> *items = [NSMutableArray array];
    NSFileManager *fm = [NSFileManager defaultManager];
    ZernParser *parser = [self sharedParser];

    for (NSString *dir in [self logDirectories]) {
        if (![fm fileExistsAtPath:dir]) {
            continue;
        }
        NSArray<NSString *> *names = [fm contentsOfDirectoryAtPath:dir error:nil];
        for (NSString *name in names) {
            if (![name.pathExtension.lowercaseString isEqualToString:@"ips"]) {
                continue;
            }
            NSString *fullPath = [dir stringByAppendingPathComponent:name];
            NSDictionary *attr = [fm attributesOfItemAtPath:fullPath error:nil];
            if (!attr) {
                continue;
            }
            ZernLogItem *item = [[ZernLogItem alloc] init];
            item.fileName = name;
            item.filePath = fullPath;
            item.date = attr[NSFileModificationDate];
            item.fileSize = [attr[NSFileSize] unsignedLongLongValue];
            [parser fillMetaForItem:item];
            [items addObject:item];
        }
    }

    [items sortUsingComparator:^NSComparisonResult(ZernLogItem *a, ZernLogItem *b) {
        return [b.date compare:a.date];
    }];
    return items;
}

#pragma mark - Full parse

- (ZernParseResult *)parseText:(NSString *)text item:(ZernLogItem *)item {
    ZernParseResult *result = [[ZernParseResult alloc] init];
    if (text.length == 0) {
        result.typeName = NSLocalizedString(@"parse_unknown_crash", nil);
        result.detail = ZernKnow(@"kn_0224");
        return result;
    }

    NSString *lower = text.lowercaseString;
    NSMutableArray<NSString *> *hits = [NSMutableArray array];

    if ([lower containsString:@"cpu usage"] && [lower containsString:@"process killed"]) {
        result.typeName = NSLocalizedString(@"parse_bug206", nil);
        result.detail = ZernKnow(@"kn_0225");
        result.tip = ZernKnow(@"kn_0226");
        result.kind = ZernLogKindCPUKill;
        [hits addObjectsFromArray:@[@"cpu usage", @"Process killed"]];
        result.keywords = hits;
        return result;
    }

    for (NSDictionary *entry in ZernPatternTable()) {
        NSArray<NSString *> *words = entry[@"w"];
        NSMutableArray<NSString *> *matched = [NSMutableArray array];
        for (NSString *word in words) {
            if ([lower containsString:word.lowercaseString]) {
                [matched addObject:word];
            }
        }
        if (matched.count == 0) {
            continue;
        }
        result.typeName = entry[@"t"];
        result.detail = entry[@"d"];
        result.tip = entry[@"p"];
        result.kind = (ZernLogKind)[entry[@"k"] integerValue];
        [hits addObjectsFromArray:matched];
        break;
    }

    if (hits.count == 0) {
        for (NSString *token in ZernSignalTable()) {
            if ([lower containsString:token]) {
                NSArray<NSString *> *info = ZernSignalTable()[token];
                result.typeName = info.firstObject;
                result.detail = info.lastObject;
                result.kind = ZernLogKindAppCrash;
                [hits addObject:token.uppercaseString];
                break;
            }
        }
    }

    if (hits.count == 0) {
        NSString *bugStr = ZernRegexFirst(@"\"bug_type\"\\s*:\\s*\"?(\\d+)\"?", text);
        NSInteger bugType = bugStr.integerValue;
        NSArray<NSString *> *info = ZernBugTypeTable()[@(bugType)];
        if (info) {
            result.typeName = info.firstObject;
            result.detail = info.lastObject;
        } else if (bugType >= 300) {
            result.typeName = ZernKnow(@"kn_0227");
            result.detail = ZernKnow(@"kn_0228");
        } else if (bugType >= 200) {
            result.typeName = ZernKnow(@"kn_0229");
            result.detail = ZernKnow(@"kn_0230");
        } else if (bugType >= 100) {
            result.typeName = ZernKnow(@"kn_0231");
            result.detail = ZernKnow(@"kn_0232");
        } else {
            result.typeName = NSLocalizedString(@"parse_unknown_bugtype", nil);
            result.detail = ZernKnow(@"kn_0233");
        }
        result.kind = ZernLogKindUnknown;
        if (bugStr.length) {
            [hits addObject:[NSString stringWithFormat:@"bug_type %@", bugStr]];
        }
    }

    if (result.kind == ZernLogKindKernelPanic || [lower containsString:@"panic(cpu"]) {
        NSString *reason = nil;
        NSArray *subs = @[
            @[@"thermalmonitord", ZernKnow(@"kn_0234")],
            @[@"no successful checkins", ZernKnow(@"kn_0235")],
            @[@"watchdog timeout", ZernKnow(@"kn_0236")],
            @[@"ans2", ZernKnow(@"kn_0237")],
            @[@"sep", ZernKnow(@"kn_0238")],
            @[@"iogpu", ZernKnow(@"kn_0239")],
            @[@"pmap", ZernKnow(@"kn_0240")],
            @[@"zalloc", ZernKnow(@"kn_0241")],
            @[@"baseband", ZernKnow(@"kn_0242")],
            @[@"apfs", ZernKnow(@"kn_0243")],
            @[@"stack", ZernKnow(@"kn_0244")],
            @[@"lock", ZernKnow(@"kn_0245")]
        ];
        for (NSArray *pair in subs) {
            if ([lower containsString:pair.firstObject]) {
                reason = pair.lastObject;
                [hits addObject:pair.firstObject];
                break;
            }
        }
        if (reason) {
            result.detail = [NSString stringWithFormat:ZernKnow(@"kn_0246"), result.detail, reason];
        }
    }

    if (result.kind == ZernLogKindJetsam) {
        NSString *reason = nil;
        NSArray *subs = @[
            @[@"per-process-limit", ZernKnow(@"kn_0247")],
            @[@"vm-pageshortage", ZernKnow(@"kn_0248")],
            @[@"highwater", ZernKnow(@"kn_0249")],
            @[@"kern-memory-pressure", ZernKnow(@"kn_0250")],
            @[@"physical footprint", ZernKnow(@"kn_0251")]
        ];
        for (NSArray *pair in subs) {
            if ([lower containsString:pair.firstObject]) {
                reason = pair.lastObject;
                [hits addObject:pair.firstObject];
                break;
            }
        }
        if (reason) {
            result.detail = [NSString stringWithFormat:ZernKnow(@"kn_0252"), result.detail, reason];
        }
    }

    NSString *proc = item.procName;
    if (proc.length == 0) {
        proc = ZernRegexFirst(@"\"procName\"\\s*:\\s*\"([^\"]+)\"", text);
    }
    if (proc.length > 0) {
        result.detail = [NSString stringWithFormat:ZernKnow(@"kn_0253"), result.detail, proc];
    }

    if (result.tip.length == 0) {
        result.tip = ZernKnow(@"kn_0254");
    }
    if (result.keywords.count == 0) {
        result.keywords = hits;
    }
    return result;
}

#pragma mark - Display style

- (NSString *)titleForKind:(ZernLogKind)kind {
    switch (kind) {
        case ZernLogKindAppCrash:    return NSLocalizedString(@"kind_app_crash", nil);
        case ZernLogKindAppHang:     return NSLocalizedString(@"kind_app_hang", nil);
        case ZernLogKindJetsam:      return NSLocalizedString(@"kind_jetsam", nil);
        case ZernLogKindCPUKill:     return NSLocalizedString(@"kind_cpu_kill", nil);
        case ZernLogKindWatchdog:    return NSLocalizedString(@"kind_watchdog", nil);
        case ZernLogKindKernelPanic: return NSLocalizedString(@"kind_panic", nil);
        case ZernLogKindDaemon:      return NSLocalizedString(@"kind_daemon", nil);
        case ZernLogKindDiskWrites:  return NSLocalizedString(@"kind_disk", nil);
        case ZernLogKindOtherSystem: return NSLocalizedString(@"kind_system", nil);
        default:                     return NSLocalizedString(@"kind_unknown", nil);
    }
}

- (UIColor *)colorForKind:(ZernLogKind)kind {
    switch (kind) {
        case ZernLogKindKernelPanic:
        case ZernLogKindWatchdog:
            return [UIColor systemRedColor];
        case ZernLogKindJetsam:
            return [UIColor systemOrangeColor];
        case ZernLogKindCPUKill:
            return [UIColor systemYellowColor];
        case ZernLogKindAppHang:
            return [UIColor systemTealColor];
        case ZernLogKindAppCrash:
            return [UIColor systemBlueColor];
        case ZernLogKindDiskWrites:
            return [UIColor systemIndigoColor];
        case ZernLogKindDaemon:
            return [UIColor systemGrayColor];
        default:
            return [UIColor systemGray2Color];
    }
}

- (NSString *)symbolNameForKind:(ZernLogKind)kind {
    switch (kind) {
        case ZernLogKindKernelPanic: return @"xmark.octagon.fill";
        case ZernLogKindWatchdog:    return @"clock.arrow.circlepath";
        case ZernLogKindJetsam:      return @"memorychip.fill";
        case ZernLogKindCPUKill:     return @"speedometer";
        case ZernLogKindAppHang:     return @"hourglass";
        case ZernLogKindAppCrash:    return @"exclamationmark.triangle.fill";
        case ZernLogKindDiskWrites:  return @"internaldrive.fill";
        case ZernLogKindDaemon:      return @"gearshape.2.fill";
        default:                     return @"doc.text.fill";
    }
}

- (UIImage *)iconForKind:(ZernLogKind)kind {
    UIImage *cached = [self.iconCache objectForKey:@(kind)];
    if (cached) {
        return cached;
    }
    CGSize size = CGSizeMake(28, 28);
    UIColor *tint = [self colorForKind:kind];
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold];
    UIImage *glyph = [[UIImage systemImageNamed:[self symbolNameForKind:kind] withConfiguration:cfg]
                      imageWithTintColor:[UIColor whiteColor]
                      renderingMode:UIImageRenderingModeAlwaysOriginal];

    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
    UIImage *icon = [renderer imageWithActions:^(UIGraphicsImageRendererContext * _Nonnull ctx) {
        UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, size.width, size.height) cornerRadius:6.5];
        [tint setFill];
        [path fill];
        if (glyph) {
            CGSize gs = glyph.size;
            [glyph drawInRect:CGRectMake((size.width - gs.width) / 2.0,
                                         (size.height - gs.height) / 2.0,
                                         gs.width, gs.height)];
        }
    }];
    if (icon) {
        [self.iconCache setObject:icon forKey:@(kind)];
    }
    return icon;
}

@end
