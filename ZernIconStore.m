#import "ZernIconStore.h"
#import "ZernCommon.h"

@interface ZernIconStore ()
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *bundlePathMap;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *procPathMap;
@property (nonatomic, strong) NSCache<NSString *, UIImage *> *iconCache;
@property (nonatomic, assign) BOOL prepared;
@property (nonatomic, strong) NSLock *lock;
@end

@implementation ZernIconStore

+ (instancetype)sharedStore {
    static ZernIconStore *store = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        store = [[ZernIconStore alloc] init];
    });
    return store;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _bundlePathMap = [NSMutableDictionary dictionary];
        _procPathMap = [NSMutableDictionary dictionary];
        _iconCache = [[NSCache alloc] init];
        _iconCache.countLimit = 200;
        _lock = [[NSLock alloc] init];
    }
    return self;
}

#pragma mark - Scan

- (NSArray<NSString *> *)searchRoots {
    return @[
        @"/var/containers/Bundle/Application",
        @"/private/var/containers/Bundle/Application",
        @"/Applications",
        @"/var/jb/Applications",
        @"/var/jb/var/containers/Bundle/Application"
    ];
}

- (void)prepareIfNeeded {
    [self.lock lock];
    if (self.prepared) {
        [self.lock unlock];
        return;
    }
    self.prepared = YES;
    [self.lock unlock];

    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *root in [self searchRoots]) {
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:root isDirectory:&isDir] || !isDir) {
            continue;
        }
        NSArray<NSString *> *entries = [fm contentsOfDirectoryAtPath:root error:nil];
        for (NSString *entry in entries) {
            NSString *entryPath = [root stringByAppendingPathComponent:entry];
            BOOL subIsDir = NO;
            if (![fm fileExistsAtPath:entryPath isDirectory:&subIsDir] || !subIsDir) {
                continue;
            }

            if ([entryPath.pathExtension.lowercaseString isEqualToString:@"app"]) {
                [self registerAppAtPath:entryPath];
                continue;
            }
            NSArray<NSString *> *inner = [fm contentsOfDirectoryAtPath:entryPath error:nil];
            for (NSString *sub in inner) {
                if ([sub.pathExtension.lowercaseString isEqualToString:@"app"]) {
                    [self registerAppAtPath:[entryPath stringByAppendingPathComponent:sub]];
                }
            }
        }
    }
}

- (void)registerAppAtPath:(NSString *)appPath {
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:
                          [appPath stringByAppendingPathComponent:@"Info.plist"]];
    if (![info isKindOfClass:[NSDictionary class]]) {
        return;
    }
    NSString *bundleID = info[@"CFBundleIdentifier"];
    NSString *execName = info[@"CFBundleExecutable"];
    NSString *displayName = info[@"CFBundleDisplayName"] ?: info[@"CFBundleName"];

    [self.lock lock];
    if ([bundleID isKindOfClass:[NSString class]] && bundleID.length > 0) {
        self.bundlePathMap[bundleID] = appPath;
    }
    if ([execName isKindOfClass:[NSString class]] && execName.length > 0) {
        self.procPathMap[execName.lowercaseString] = appPath;
    }
    if ([displayName isKindOfClass:[NSString class]] && displayName.length > 0) {
        self.procPathMap[displayName.lowercaseString] = appPath;
    }
    [self.lock unlock];
}

#pragma mark - Lookup

- (NSString *)pathForBundleID:(NSString *)bundleID {
    if (bundleID.length == 0) {
        return nil;
    }
    [self.lock lock];
    NSString *path = self.bundlePathMap[bundleID];
    [self.lock unlock];
    return path;
}

- (NSString *)pathForProcName:(NSString *)procName {
    if (procName.length == 0) {
        return nil;
    }
    [self.lock lock];
    NSString *path = self.procPathMap[procName.lowercaseString];
    [self.lock unlock];
    return path;
}

- (NSString *)bundleIDForProcName:(NSString *)procName {
    NSString *path = [self pathForProcName:procName];
    if (!path) {
        return nil;
    }
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:
                          [path stringByAppendingPathComponent:@"Info.plist"]];
    NSString *bundleID = info[@"CFBundleIdentifier"];
    return [bundleID isKindOfClass:[NSString class]] ? bundleID : nil;
}

#pragma mark - Icons

- (NSArray<NSString *> *)iconCandidateNamesInApp:(NSString *)appPath {
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:
                          [appPath stringByAppendingPathComponent:@"Info.plist"]];
    if ([info isKindOfClass:[NSDictionary class]]) {
        NSDictionary *icons = info[@"CFBundleIcons"];
        NSDictionary *primary = [icons isKindOfClass:[NSDictionary class]] ? icons[@"CFBundlePrimaryIcon"] : nil;
        if ([primary isKindOfClass:[NSDictionary class]]) {
            NSArray *files = primary[@"CFBundleIconFiles"];
            if ([files isKindOfClass:[NSArray class]]) {
                [names addObjectsFromArray:files];
            }
            NSString *iconName = primary[@"CFBundleIconName"];
            if ([iconName isKindOfClass:[NSString class]] && iconName.length > 0) {
                [names addObject:iconName];
            }
        }
        NSArray *legacy = info[@"CFBundleIconFiles"];
        if ([legacy isKindOfClass:[NSArray class]]) {
            [names addObjectsFromArray:legacy];
        }
    }
    [names addObjectsFromArray:@[@"AppIcon60x60", @"AppIcon76x76", @"Icon-60", @"Icon", @"AppIcon"]];
    return names;
}

- (NSString *)iconPathForApp:(NSString *)appPath {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSString *> *candidates = [self iconCandidateNamesInApp:appPath];
    NSMutableArray<NSString *> *fileNames = [NSMutableArray array];

    for (NSString *name in candidates) {
        if (![name isKindOfClass:[NSString class]] || name.length == 0) {
            continue;
        }
        if ([name.pathExtension.lowercaseString isEqualToString:@"png"]) {
            [fileNames addObject:name];
            continue;
        }
        [fileNames addObject:[name stringByAppendingString:@"@3x.png"]];
        [fileNames addObject:[name stringByAppendingString:@"@2x.png"]];
        [fileNames addObject:[name stringByAppendingString:@".png"]];
    }
    [fileNames addObject:@"AppIcon60x60@2x.png"];
    [fileNames addObject:@"Icon-60@2x.png"];
    [fileNames addObject:@"Icon@2x.png"];
    [fileNames addObject:@"Icon.png"];

    for (NSString *fileName in fileNames) {
        NSString *full = [appPath stringByAppendingPathComponent:fileName];
        if ([fm fileExistsAtPath:full]) {
            return full;
        }
    }
    return nil;
}

- (UIImage *)roundedIconAtPath:(NSString *)path size:(CGFloat)size {
    UIImage *raw = [UIImage imageWithContentsOfFile:path];
    if (!raw) {
        return nil;
    }
    CGSize target = CGSizeMake(size, size);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:target format:format];
    UIImage *result = [renderer imageWithActions:^(UIGraphicsImageRendererContext * _Nonnull ctx) {
        UIBezierPath *clip = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, target.width, target.height)
                                                           cornerRadius:size * 0.2237];
        [clip addClip];
        [raw drawInRect:CGRectMake(0, 0, target.width, target.height)];
    }];
    return [result imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

- (UIImage *)iconAtAppPath:(NSString *)appPath size:(CGFloat)size {
    if (appPath.length == 0) {
        return nil;
    }
    NSString *cacheKey = [NSString stringWithFormat:@"%@|%.0f", appPath, size];
    UIImage *cached = [self.iconCache objectForKey:cacheKey];
    if (cached) {
        return cached;
    }
    NSString *iconPath = [self iconPathForApp:appPath];
    if (!iconPath) {
        return nil;
    }
    UIImage *icon = [self roundedIconAtPath:iconPath size:size];
    if (icon) {
        [self.iconCache setObject:icon forKey:cacheKey];
    }
    return icon;
}

- (UIImage *)iconForBundleID:(NSString *)bundleID size:(CGFloat)size {
    return [self iconAtAppPath:[self pathForBundleID:bundleID] size:size];
}

- (UIImage *)iconForProcName:(NSString *)procName size:(CGFloat)size {
    return [self iconAtAppPath:[self pathForProcName:procName] size:size];
}

@end
