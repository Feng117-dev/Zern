#import "ZernLogListVC.h"
#import "ZernNotifier.h"
#import "ZernCommon.h"
#import "ZernParser.h"
#import "ZernIconStore.h"
#import "ZernDetailVC.h"

static NSString * const ZernLogCellID = @"ZernLogCell";

@interface ZernLogListVC () <UITableViewDataSource, UITableViewDelegate, UISearchResultsUpdating>

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIRefreshControl *refreshControl;
@property (nonatomic, strong) UISearchController *searchController;
@property (nonatomic, strong) UILabel *sectionHeaderLabel;

@property (nonatomic, strong) NSArray<ZernLogItem *> *allItems;
@property (nonatomic, strong) NSMutableArray<ZernLogItem *> *visibleItems;
@property (nonatomic, strong) NSMutableDictionary<NSString *, UIImage *> *iconCache;

@property (nonatomic, assign) ZernFilterKind filterKind;
@property (nonatomic, assign) ZernFilterRange filterRange;
@property (nonatomic, copy) NSString *keyword;
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, assign) BOOL didWarnPermission;

@property (nonatomic, copy, nullable) NSString *scopeKey;
@property (nonatomic, copy, nullable) NSString *scopeTitle;

@property (nonatomic, strong) UIBarButtonItem *filterItem;
@property (nonatomic, strong) UIBarButtonItem *selectItem;
@property (nonatomic, strong) UIBarButtonItem *summaryItem;
@property (nonatomic, assign) BOOL selecting;

@property (nonatomic, assign) NSInteger sortMode;

@property (nonatomic, strong) NSMutableSet<NSString *> *procFilter;

@property (nonatomic, copy) NSString *activeKeyword;

@end

@implementation ZernLogListVC

#pragma mark - Init

- (instancetype)initWithScopeKey:(NSString *)scopeKey title:(NSString *)title {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _scopeKey = [scopeKey copy];
        _scopeTitle = [title copy];
    }
    return self;
}

- (instancetype)init {
    return [self initWithScopeKey:nil title:nil];
}

#pragma mark - Lifecycle

- (void)viewDidLoad {
    [super viewDidLoad];

    self.title = self.scopeTitle.length ? self.scopeTitle : NSLocalizedString(@"text_tab_log", nil);
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];

    self.allItems = @[];
    self.visibleItems = [NSMutableArray array];
    self.iconCache = [NSMutableDictionary dictionary];
    self.filterKind = ZernFilterKindAll;
    self.filterRange = ZernFilterRangeAll;
    self.keyword = @"";
    self.sortMode = 0;
    self.procFilter = [NSMutableSet set];
    self.activeKeyword = @"";

    [self setupNavigationItems];
    [self setupSearchController];
    [self setupTableView];

    [self reloadLogs];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleNewLogNotification:)
                                                 name:ZernNewLogDetectedNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)handleNewLogNotification:(NSNotification *)notification {
    if (self.selecting || self.isViewLoaded == NO) {
        return;
    }
    [self reloadLogs];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.selecting) {
        [self exitSelectingMode];
    }
    [self.navigationController setToolbarHidden:YES animated:NO];
}

- (void)setupNavigationItems {
    if (self.scopeKey.length == 0) {
        self.filterItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"line.3.horizontal.decrease.circle"]
                                                           style:UIBarButtonItemStylePlain
                                                          target:nil
                                                          action:nil];
        self.filterItem.accessibilityLabel = NSLocalizedString(@"text_btn_filter", nil);
        self.filterItem.menu = [self buildFilterMenu];
        self.navigationItem.leftBarButtonItem = self.filterItem;
    }

    self.selectItem = [[UIBarButtonItem alloc] initWithTitle:NSLocalizedString(@"text_select", nil)
                                                       style:UIBarButtonItemStylePlain
                                                      target:self
                                                      action:@selector(toggleSelectingMode)];
    self.summaryItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"info.circle"]
                                                        style:UIBarButtonItemStylePlain
                                                       target:self
                                                       action:@selector(showListSummary)];
    self.navigationItem.rightBarButtonItems = @[self.selectItem, self.summaryItem];
}

- (void)setupSearchController {
    self.searchController = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.searchController.searchResultsUpdater = self;
    self.searchController.obscuresBackgroundDuringPresentation = NO;
    self.searchController.searchBar.placeholder = NSLocalizedString(@"text_search_placeholder", nil);
    self.navigationItem.searchController = self.searchController;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.definesPresentationContext = YES;
}

- (void)setupTableView {
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 64.0;
    self.tableView.separatorInset = UIEdgeInsetsMake(0, 54, 0, 0);
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.tableView.cellLayoutMarginsFollowReadableWidth = NO;
    self.tableView.allowsMultipleSelectionDuringEditing = YES;
    if (@available(iOS 15.0, *)) {
        self.tableView.sectionHeaderTopPadding = 0.0;
    }
    [self.view addSubview:self.tableView];

    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    self.refreshControl = [[UIRefreshControl alloc] init];
    [self.refreshControl addTarget:self action:@selector(reloadLogs) forControlEvents:UIControlEventValueChanged];
    self.tableView.refreshControl = self.refreshControl;
}

#pragma mark - Read

- (void)reloadLogs {
    if (self.loading) {
        [self.refreshControl endRefreshing];
        return;
    }
    self.loading = YES;

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray<ZernLogItem *> *items = [ZernParser loadAllLogItems];

        NSMutableDictionary<NSString *, UIImage *> *icons = [NSMutableDictionary dictionary];
        for (ZernLogItem *item in items) {
            UIImage *icon = [[ZernIconStore sharedStore] iconForBundleID:item.bundleID size:28];
            if (!icon) {
                icon = [[ZernIconStore sharedStore] iconForProcName:item.procName size:28];
            }
            if (icon) {
                icons[item.filePath] = icon;
            }
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            self.loading = NO;
            self.allItems = items;
            [self.iconCache addEntriesFromDictionary:icons];
            [self.refreshControl endRefreshing];
            [self applyFilter];
            [self checkPermissionIfNeeded];
        });
    });
}

- (void)checkPermissionIfNeeded {
    if (self.didWarnPermission) {
        return;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL readable = NO;
    for (NSString *dir in [ZernParser logDirectories]) {
        if ([fm fileExistsAtPath:dir] && [fm isReadableFileAtPath:dir]) {
            readable = YES;
            break;
        }
    }
    if (readable) {
        return;
    }
    self.didWarnPermission = YES;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"perm_title", nil)
                                                                   message:NSLocalizedString(@"perm_msg", nil)
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"text_ok", nil) style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (UIImage *)iconForItem:(ZernLogItem *)item {
    UIImage *icon = self.iconCache[item.filePath];
    if (icon) {
        return icon;
    }
    icon = [[ZernIconStore sharedStore] iconForBundleID:item.bundleID size:28];
    if (!icon) {
        icon = [[ZernIconStore sharedStore] iconForProcName:item.procName size:28];
    }
    if (!icon) {
        icon = [[ZernParser sharedParser] iconForKind:item.kind];
    }
    if (icon) {
        self.iconCache[item.filePath] = icon;
    }
    return icon;
}

#pragma mark - Filters

- (NSArray<NSNumber *> *)kindOptions {
    return @[@(ZernFilterKindAll), @(ZernFilterKindApp), @(ZernFilterKindSystem),
             @(ZernFilterKindPanic), @(ZernFilterKindJetsam), @(ZernFilterKindCPUKill),
             @(ZernFilterKindWatchdog)];
}

- (NSString *)titleForFilterKind:(ZernFilterKind)kind {
    switch (kind) {
        case ZernFilterKindAll:      return NSLocalizedString(@"text_filter_all", nil);
        case ZernFilterKindApp:      return NSLocalizedString(@"text_filter_app", nil);
        case ZernFilterKindSystem:   return NSLocalizedString(@"text_filter_sys", nil);
        case ZernFilterKindPanic:    return NSLocalizedString(@"filter_panic", nil);
        case ZernFilterKindJetsam:   return NSLocalizedString(@"filter_jetsam", nil);
        case ZernFilterKindCPUKill:  return NSLocalizedString(@"filter_cpukill", nil);
        case ZernFilterKindWatchdog: return NSLocalizedString(@"filter_watchdog", nil);
    }
    return @"";
}

- (NSString *)symbolForFilterKind:(ZernFilterKind)kind {
    switch (kind) {
        case ZernFilterKindAll:      return @"tray.full";
        case ZernFilterKindApp:      return @"app.badge";
        case ZernFilterKindSystem:   return @"gearshape.2";
        case ZernFilterKindPanic:    return @"xmark.octagon";
        case ZernFilterKindJetsam:   return @"memorychip";
        case ZernFilterKindCPUKill:  return @"speedometer";
        case ZernFilterKindWatchdog: return @"clock.arrow.circlepath";
    }
    return @"circle";
}

- (NSString *)titleForFilterRange:(ZernFilterRange)range {
    switch (range) {
        case ZernFilterRangeAll:    return NSLocalizedString(@"text_time_all", nil);
        case ZernFilterRangeToday:  return NSLocalizedString(@"text_time_today", nil);
        case ZernFilterRange3Days:  return NSLocalizedString(@"text_time_3day", nil);
        case ZernFilterRange7Days:  return NSLocalizedString(@"filter_time_7day", nil);
    }
    return @"";
}

- (NSString *)symbolForFilterRange:(ZernFilterRange)range {
    switch (range) {
        case ZernFilterRangeAll:   return @"calendar";
        case ZernFilterRangeToday: return @"sun.max";
        case ZernFilterRange3Days: return @"calendar.badge.clock";
        case ZernFilterRange7Days: return @"calendar.badge.plus";
    }
    return @"calendar";
}

- (UIMenu *)buildFilterMenu {
    NSMutableArray<UIMenuElement *> *kindActions = [NSMutableArray array];
    for (NSNumber *num in [self kindOptions]) {
        ZernFilterKind kind = (ZernFilterKind)num.integerValue;
        __weak typeof(self) weakSelf = self;
        UIAction *action = [UIAction actionWithTitle:[self titleForFilterKind:kind]
                                               image:[UIImage systemImageNamed:[self symbolForFilterKind:kind]]
                                          identifier:nil
                                             handler:^(UIAction * _Nonnull a) {
            weakSelf.filterKind = kind;
            [weakSelf refreshFilterUI];
        }];
        action.state = (self.filterKind == kind) ? UIMenuElementStateOn : UIMenuElementStateOff;
        [kindActions addObject:action];
    }

    NSMutableArray<UIMenuElement *> *rangeActions = [NSMutableArray array];
    for (NSInteger i = ZernFilterRangeAll; i <= ZernFilterRange7Days; i++) {
        ZernFilterRange range = (ZernFilterRange)i;
        __weak typeof(self) weakSelf = self;
        UIAction *action = [UIAction actionWithTitle:[self titleForFilterRange:range]
                                               image:[UIImage systemImageNamed:[self symbolForFilterRange:range]]
                                          identifier:nil
                                             handler:^(UIAction * _Nonnull a) {
            weakSelf.filterRange = range;
            [weakSelf refreshFilterUI];
        }];
        action.state = (self.filterRange == range) ? UIMenuElementStateOn : UIMenuElementStateOff;
        [rangeActions addObject:action];
    }

    UIMenu *kindMenu = [UIMenu menuWithTitle:NSLocalizedString(@"filter_section_kind", nil)
                                      image:nil
                                 identifier:nil
                                    options:UIMenuOptionsDisplayInline
                                  children:kindActions];
    UIMenu *rangeMenu = [UIMenu menuWithTitle:NSLocalizedString(@"filter_section_time", nil)
                                       image:nil
                                  identifier:nil
                                     options:UIMenuOptionsDisplayInline
                                    children:rangeActions];

    NSArray<NSArray *> *sortOptions = @[
        @[NSLocalizedString(@"sort_newest", nil), @0],
        @[NSLocalizedString(@"sort_oldest", nil), @1],
        @[NSLocalizedString(@"sort_size", nil), @2],
        @[NSLocalizedString(@"sort_name", nil), @3]
    ];
    NSMutableArray<UIMenuElement *> *sortActions = [NSMutableArray array];
    for (NSArray *pair in sortOptions) {
        NSInteger value = [pair[1] integerValue];
        __weak typeof(self) weakSelf = self;
        UIAction *action = [UIAction actionWithTitle:pair[0] image:nil identifier:nil handler:^(UIAction * _Nonnull a) {
            weakSelf.sortMode = value;
            [weakSelf refreshFilterUI];
        }];
        action.state = (self.sortMode == value) ? UIMenuElementStateOn : UIMenuElementStateOff;
        [sortActions addObject:action];
    }
    UIMenu *sortMenu = [UIMenu menuWithTitle:NSLocalizedString(@"sort_title", nil)
                                       image:[UIImage systemImageNamed:@"arrow.up.arrow.down"]
                                  identifier:nil
                                     options:UIMenuOptionsDisplayInline
                                    children:sortActions];

    NSMutableArray<UIMenuElement *> *processActions = [NSMutableArray array];
    NSDictionary<NSString *, NSNumber *> *counts = [self processCounts];
    NSArray<NSString *> *procs = [counts keysSortedByValueUsingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) {
        return [b compare:a];
    }];
    NSUInteger procLimit = MIN((NSUInteger)40, procs.count);
    for (NSUInteger i = 0; i < procLimit; i++) {
        NSString *name = procs[i];
        NSString *title = [NSString stringWithFormat:@"%@ (%@)", name, counts[name]];
        __weak typeof(self) weakSelf = self;
        UIAction *action = [UIAction actionWithTitle:title image:nil identifier:nil handler:^(UIAction * _Nonnull a) {
            if ([weakSelf.procFilter containsObject:name]) {
                [weakSelf.procFilter removeObject:name];
            } else {
                [weakSelf.procFilter addObject:name];
            }
            [weakSelf refreshFilterUI];
        }];
        action.state = [self.procFilter containsObject:name] ? UIMenuElementStateOn : UIMenuElementStateOff;
        [processActions addObject:action];
    }
    __weak typeof(self) weakProc = self;
    UIAction *allProcs = [UIAction actionWithTitle:NSLocalizedString(@"filter_all_process", nil)
                                             image:[UIImage systemImageNamed:@"square.stack.3d.up"]
                                        identifier:nil
                                           handler:^(UIAction * _Nonnull a) {
        [weakProc.procFilter removeAllObjects];
        [weakProc refreshFilterUI];
    }];
    allProcs.state = self.procFilter.count == 0 ? UIMenuElementStateOn : UIMenuElementStateOff;

    NSMutableArray<UIMenuElement *> *procChildren = [NSMutableArray arrayWithObject:allProcs];
    [procChildren addObjectsFromArray:processActions];
    UIMenu *procMenu = [UIMenu menuWithTitle:NSLocalizedString(@"filter_section_process", nil)
                                       image:[UIImage systemImageNamed:@"app.badge"]
                                  identifier:nil
                                     options:0
                                    children:procChildren];

    NSMutableArray<UIMenuElement *> *root = [NSMutableArray arrayWithObjects:kindMenu, rangeMenu, procMenu, sortMenu, nil];
    if (self.filterKind != ZernFilterKindAll || self.filterRange != ZernFilterRangeAll || self.procFilter.count > 0) {
        __weak typeof(self) weakSelf = self;
        UIAction *reset = [UIAction actionWithTitle:NSLocalizedString(@"filter_reset", nil)
                                             image:[UIImage systemImageNamed:@"arrow.counterclockwise"]
                                        identifier:nil
                                           handler:^(UIAction * _Nonnull a) {
            weakSelf.filterKind = ZernFilterKindAll;
            weakSelf.filterRange = ZernFilterRangeAll;
            [weakSelf.procFilter removeAllObjects];
            [weakSelf refreshFilterUI];
        }];
        reset.attributes = UIMenuElementAttributesDestructive;
        [root addObject:[UIMenu menuWithChildren:@[reset]]];
    }
    return [UIMenu menuWithChildren:root];
}

- (NSDictionary<NSString *, NSNumber *> *)processCounts {
    NSMutableDictionary<NSString *, NSNumber *> *counts = [NSMutableDictionary dictionary];
    for (ZernLogItem *item in self.allItems) {
        NSString *name = item.procName.length ? item.procName : NSLocalizedString(@"filter_unknown_process", nil);
        if (!name) {
            continue;
        }
        counts[name] = @([counts[name] integerValue] + 1);
    }
    return counts;
}

- (void)refreshFilterUI {
    BOOL active = (self.filterKind != ZernFilterKindAll) || (self.filterRange != ZernFilterRangeAll) || self.procFilter.count > 0;
    NSString *symbol = active ? @"line.3.horizontal.decrease.circle.fill" : @"line.3.horizontal.decrease.circle";
    self.filterItem.image = [UIImage systemImageNamed:symbol];
    self.filterItem.menu = [self buildFilterMenu];
    [self applyFilter];
}

- (BOOL)item:(ZernLogItem *)item inScope:(NSString *)scope {
    if (scope.length == 0) {
        return YES;
    }
    if (item.bundleID.length > 0 && [item.bundleID isEqualToString:scope]) {
        return YES;
    }
    return [item.procName isEqualToString:scope];
}

- (void)parseQueryWithFreeKeyword:(NSString **)freeOut
                       procTokens:(NSSet<NSString *> **)procOut
                         kindName:(NSString **)kindOut
                        afterDate:(NSDate **)afterOut
                       beforeDate:(NSDate **)beforeOut {
    NSString *raw = self.keyword ?: @"";
    NSArray<NSString *> *tokens = [raw componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSMutableArray<NSString *> *free = [NSMutableArray array];
    NSMutableSet<NSString *> *procs = [NSMutableSet set];
    NSString *kind = nil;
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.dateFormat = @"yyyy-MM-dd";
    NSDate *after = nil, *before = nil;

    for (NSString *token in tokens) {
        if (token.length == 0) {
            continue;
        }
        NSString *lower = token.lowercaseString;
        if ([lower hasPrefix:@"proc:"]) {
            NSString *value = [token substringFromIndex:5];
            if (value.length) {
                [procs addObject:value];
            }
        } else if ([lower hasPrefix:@"kind:"]) {
            kind = [token substringFromIndex:5].lowercaseString;
        } else if ([lower hasPrefix:@"after:"]) {
            after = [fmt dateFromString:[token substringFromIndex:6]] ?: after;
        } else if ([lower hasPrefix:@"before:"]) {
            before = [fmt dateFromString:[token substringFromIndex:7]] ?: before;
        } else {
            [free addObject:token];
        }
    }
    if (freeOut) *freeOut = [free componentsJoinedByString:@" "];
    if (procOut) *procOut = procs;
    if (kindOut) *kindOut = kind;
    if (afterOut) *afterOut = after;
    if (beforeOut) *beforeOut = before;
}

- (BOOL)item:(ZernLogItem *)item matchesKindName:(NSString *)kindName {
    if (kindName.length == 0) {
        return YES;
    }
    if ([kindName isEqualToString:@"panic"]) {
        return item.kind == ZernLogKindKernelPanic;
    }
    if ([kindName isEqualToString:@"jetsam"]) {
        return item.kind == ZernLogKindJetsam;
    }
    if ([kindName isEqualToString:@"cpukill"] || [kindName isEqualToString:@"cpu"]) {
        return item.kind == ZernLogKindCPUKill;
    }
    if ([kindName isEqualToString:@"watchdog"]) {
        return item.kind == ZernLogKindWatchdog;
    }
    if ([kindName isEqualToString:@"app"]) {
        return item.appLog;
    }
    if ([kindName isEqualToString:@"system"]) {
        return !item.appLog;
    }
    if ([kindName isEqualToString:@"hang"]) {
        return item.kind == ZernLogKindAppHang;
    }
    return YES;
}

- (void)applyFilter {
    NSString *freeKeyword = nil;
    NSSet<NSString *> *procTokens = nil;
    NSString *kindName = nil;
    NSDate *afterDate = nil, *beforeDate = nil;
    [self parseQueryWithFreeKeyword:&freeKeyword
                         procTokens:&procTokens
                           kindName:&kindName
                          afterDate:&afterDate
                         beforeDate:&beforeDate];

    NSString *kw = freeKeyword.lowercaseString;
    self.activeKeyword = freeKeyword;
    NSDate *now = [NSDate date];
    NSCalendar *calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];

    NSMutableArray<ZernLogItem *> *result = [NSMutableArray array];
    for (ZernLogItem *item in self.allItems) {
        if (![self item:item inScope:self.scopeKey]) {
            continue;
        }
        if (self.procFilter.count > 0) {
            NSString *name = item.procName.length ? item.procName : NSLocalizedString(@"filter_unknown_process", nil);
            if (!name || ![self.procFilter containsObject:name]) {
                continue;
            }
        }
        if (procTokens.count > 0) {
            BOOL hit = NO;
            for (NSString *token in procTokens) {
                if ([item.procName.lowercaseString containsString:token.lowercaseString]) {
                    hit = YES;
                    break;
                }
            }
            if (!hit) {
                continue;
            }
        }
        if (![self item:item matchesKindName:kindName]) {
            continue;
        }
        if (afterDate && item.date && [item.date compare:afterDate] == NSOrderedAscending) {
            continue;
        }
        if (beforeDate && item.date && [item.date compare:beforeDate] == NSOrderedDescending) {
            continue;
        }
        if (kw.length > 0) {
            NSString *haystack = [NSString stringWithFormat:@"%@ %@",
                                  item.fileName.lowercaseString,
                                  (item.procName ?: @"").lowercaseString];
            if (![haystack containsString:kw]) {
                continue;
            }
        }

        BOOL matchKind = YES;
        switch (self.filterKind) {
            case ZernFilterKindAll:      matchKind = YES; break;
            case ZernFilterKindApp:      matchKind = item.appLog; break;
            case ZernFilterKindSystem:   matchKind = !item.appLog; break;
            case ZernFilterKindPanic:    matchKind = (item.kind == ZernLogKindKernelPanic); break;
            case ZernFilterKindJetsam:   matchKind = (item.kind == ZernLogKindJetsam); break;
            case ZernFilterKindCPUKill:  matchKind = (item.kind == ZernLogKindCPUKill); break;
            case ZernFilterKindWatchdog: matchKind = (item.kind == ZernLogKindWatchdog); break;
        }
        if (!matchKind) {
            continue;
        }

        if (item.date && self.filterRange != ZernFilterRangeAll) {
            if (self.filterRange == ZernFilterRangeToday) {
                if (![calendar isDate:item.date inSameDayAsDate:now]) {
                    continue;
                }
            } else {
                NSTimeInterval limit = (self.filterRange == ZernFilterRange3Days) ? 3 * 24 * 3600.0 : 7 * 24 * 3600.0;
                if (fabs([now timeIntervalSinceDate:item.date]) > limit) {
                    continue;
                }
            }
        }
        [result addObject:item];
    }

    [result sortUsingComparator:^NSComparisonResult(ZernLogItem *a, ZernLogItem *b) {
        switch (self.sortMode) {
            case 1: {
                if (!a.date) return NSOrderedDescending;
                if (!b.date) return NSOrderedAscending;
                return [a.date compare:b.date];
            }
            case 2:
                if (a.fileSize == b.fileSize) return NSOrderedSame;
                return a.fileSize > b.fileSize ? NSOrderedAscending : NSOrderedDescending;
            case 3:
                return [a.fileName localizedCaseInsensitiveCompare:b.fileName];
            default: {
                if (!a.date) return NSOrderedDescending;
                if (!b.date) return NSOrderedAscending;
                return [b.date compare:a.date];
            }
        }
    }];

    self.visibleItems = result;
    [self.tableView reloadData];
    [self updateSectionHeader];
    [self updateEmptyState];
}

- (void)updateSectionHeader {
    if (!self.sectionHeaderLabel) {
        return;
    }
    NSString *kindTitle = [self titleForFilterKind:self.filterKind];
    NSString *countText = [NSString stringWithFormat:@"%lu %@", (unsigned long)self.visibleItems.count,
                           NSLocalizedString(@"text_unit_count", nil)];
    if (self.scopeKey.length > 0) {
        self.sectionHeaderLabel.text = [NSString stringWithFormat:@"%@ · %@",
                                        NSLocalizedString(@"text_filter_all", nil), countText];
        return;
    }
    if (self.filterRange == ZernFilterRangeAll) {
        self.sectionHeaderLabel.text = [NSString stringWithFormat:@"%@ · %@", kindTitle, countText];
    } else {
        self.sectionHeaderLabel.text = [NSString stringWithFormat:@"%@ · %@ · %@",
                                        kindTitle, [self titleForFilterRange:self.filterRange], countText];
    }
}

- (void)updateEmptyState {
    if (self.visibleItems.count > 0) {
        self.tableView.backgroundView = nil;
        return;
    }
    UILabel *label = [[UILabel alloc] init];
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentCenter;
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    label.textColor = [UIColor secondaryLabelColor];
    label.text = self.allItems.count == 0 ? NSLocalizedString(@"empty_no_log", nil) : NSLocalizedString(@"empty_no_match", nil);
    self.tableView.backgroundView = label;
}

#pragma mark - Stats

- (void)showListSummary {
    NSInteger appCount = 0, panicCount = 0, jetsamCount = 0, cpuCount = 0, watchdogCount = 0;
    for (ZernLogItem *item in self.allItems) {
        if (item.appLog) appCount++;
        if (item.kind == ZernLogKindKernelPanic) panicCount++;
        if (item.kind == ZernLogKindJetsam) jetsamCount++;
        if (item.kind == ZernLogKindCPUKill) cpuCount++;
        if (item.kind == ZernLogKindWatchdog) watchdogCount++;
    }
    NSString *message = [NSString stringWithFormat:@"%@ %lu\n%@ %ld\n%@ %lu\n%@ %ld\n%@ %ld\n%@ %ld\n%@ %ld",
                         NSLocalizedString(@"summary_total", nil), (unsigned long)self.allItems.count,
                         NSLocalizedString(@"summary_app", nil), (long)appCount,
                         NSLocalizedString(@"summary_system", nil), (unsigned long)(self.allItems.count - appCount),
                         NSLocalizedString(@"summary_panic", nil), (long)panicCount,
                         NSLocalizedString(@"summary_jetsam", nil), (long)jetsamCount,
                         NSLocalizedString(@"summary_cpu", nil), (long)cpuCount,
                         NSLocalizedString(@"summary_watchdog", nil), (long)watchdogCount];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"text_list_summary", nil)
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"text_ok", nil) style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - Multi select

- (void)toggleSelectingMode {
    if (self.selecting) {
        [self exitSelectingMode];
    } else {
        [self enterSelectingMode];
    }
}

- (void)enterSelectingMode {
    self.selecting = YES;
    self.selectItem.title = NSLocalizedString(@"text_done", nil);
    self.summaryItem.enabled = NO;
    self.searchController.searchBar.userInteractionEnabled = NO;

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:NSLocalizedString(@"text_select_all", nil)
                                                                            style:UIBarButtonItemStylePlain
                                                                           target:self
                                                                           action:@selector(selectAllRows)];

    [self.tableView setEditing:YES animated:YES];
    [self updateToolbar];
    [self.navigationController setToolbarHidden:NO animated:YES];
}

- (void)exitSelectingMode {
    self.selecting = NO;
    self.selectItem.title = NSLocalizedString(@"text_select", nil);
    self.summaryItem.enabled = YES;
    self.searchController.searchBar.userInteractionEnabled = YES;

    if (self.scopeKey.length == 0) {
        self.filterItem.menu = [self buildFilterMenu];
        self.navigationItem.leftBarButtonItem = self.filterItem;
    } else {
        self.navigationItem.leftBarButtonItem = nil;
    }

    [self.tableView setEditing:NO animated:YES];
    [self.navigationController setToolbarHidden:YES animated:YES];
}

- (void)updateToolbar {
    NSInteger count = self.tableView.indexPathsForSelectedRows.count;
    NSString *deleteTitle = count > 0
        ? [NSString stringWithFormat:@"%@ (%ld)", NSLocalizedString(@"text_delete", nil), (long)count]
        : NSLocalizedString(@"text_delete", nil);
    NSString *exportTitle = count > 0
        ? [NSString stringWithFormat:@"%@ (%ld)", NSLocalizedString(@"text_export", nil), (long)count]
        : NSLocalizedString(@"text_export", nil);

    UIBarButtonItem *deleteItem = [[UIBarButtonItem alloc] initWithTitle:deleteTitle
                                                                   style:UIBarButtonItemStylePlain
                                                                  target:self
                                                                  action:@selector(deleteSelectedItems)];
    deleteItem.tintColor = [UIColor systemRedColor];
    deleteItem.enabled = (count > 0);

    UIBarButtonItem *exportItem = [[UIBarButtonItem alloc] initWithTitle:exportTitle
                                                                   style:UIBarButtonItemStylePlain
                                                                  target:self
                                                                  action:@selector(exportSelectedItems)];
    exportItem.enabled = (count > 0);

    UIBarButtonItem *flexA = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace
                                                                          target:nil action:nil];
    UIBarButtonItem *flexB = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace
                                                                          target:nil action:nil];
    self.toolbarItems = @[deleteItem, flexA, flexB, exportItem];
}

- (void)selectAllRows {
    for (NSInteger row = 0; row < (NSInteger)self.visibleItems.count; row++) {
        [self.tableView selectRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:0]
                                    animated:NO
                              scrollPosition:UITableViewScrollPositionNone];
    }
    [self updateToolbar];
}

- (NSArray<ZernLogItem *> *)selectedItems {
    NSMutableArray<ZernLogItem *> *items = [NSMutableArray array];
    for (NSIndexPath *indexPath in self.tableView.indexPathsForSelectedRows) {
        if (indexPath.row < (NSInteger)self.visibleItems.count) {
            [items addObject:self.visibleItems[indexPath.row]];
        }
    }
    return items;
}

- (void)deleteSelectedItems {
    NSArray<ZernLogItem *> *items = [self selectedItems];
    if (items.count == 0) {
        return;
    }
    NSString *message = [NSString stringWithFormat:NSLocalizedString(@"delete_confirm_message", nil), (unsigned long)items.count];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"delete_confirm_title", nil)
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"%@ (%lu)",
                                                     NSLocalizedString(@"text_delete", nil), (unsigned long)items.count]
                                              style:UIAlertActionStyleDestructive
                                            handler:^(UIAlertAction * _Nonnull action) {
        [weakSelf performDeleteItems:items];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"text_cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
    if (alert.popoverPresentationController) {
        alert.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItems.firstObject;
    }
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)performDeleteItems:(NSArray<ZernLogItem *> *)items {
    NSFileManager *fm = [NSFileManager defaultManager];
    for (ZernLogItem *item in items) {
        [fm removeItemAtPath:item.filePath error:nil];
    }

    NSMutableArray<NSIndexPath *> *indexPaths = [NSMutableArray array];
    for (ZernLogItem *item in items) {
        NSUInteger row = [self.visibleItems indexOfObjectIdenticalTo:item];
        if (row != NSNotFound) {
            [indexPaths addObject:[NSIndexPath indexPathForRow:(NSInteger)row inSection:0]];
        }
    }
    NSArray<NSIndexPath *> *sorted = [indexPaths sortedArrayUsingComparator:^NSComparisonResult(NSIndexPath *a, NSIndexPath *b) {
        if (a.row == b.row) {
            return NSOrderedSame;
        }
        return a.row > b.row ? NSOrderedAscending : NSOrderedDescending;
    }];

    NSMutableArray<ZernLogItem *> *remaining = [self.allItems mutableCopy];
    for (ZernLogItem *item in items) {
        [remaining removeObjectIdenticalTo:item];
    }
    self.allItems = remaining;

    [self.tableView performBatchUpdates:^{
        for (NSIndexPath *indexPath in sorted) {
            if (indexPath.row < (NSInteger)self.visibleItems.count) {
                [self.visibleItems removeObjectAtIndex:indexPath.row];
            }
        }
        [self.tableView deleteRowsAtIndexPaths:sorted withRowAnimation:UITableViewRowAnimationAutomatic];
    } completion:^(BOOL finished) {
        [self updateSectionHeader];
        [self updateEmptyState];
        [self updateToolbar];
    }];
}

- (void)exportSelectedItems {
    NSArray<ZernLogItem *> *items = [self selectedItems];
    if (items.count == 0) {
        return;
    }
    NSString *exportDir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"ZernExport"];
    [[NSFileManager defaultManager] createDirectoryAtPath:exportDir
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];

    NSMutableArray<NSURL *> *urls = [NSMutableArray array];
    for (ZernLogItem *item in items) {
        NSString *tempPath = [exportDir stringByAppendingPathComponent:item.fileName];
        [[NSFileManager defaultManager] removeItemAtPath:tempPath error:nil];
        if ([[NSFileManager defaultManager] copyItemAtPath:item.filePath toPath:tempPath error:nil]) {
            [urls addObject:[NSURL fileURLWithPath:tempPath]];
        }
    }
    if (urls.count == 0) {
        return;
    }
    UIActivityViewController *activity = [[UIActivityViewController alloc] initWithActivityItems:urls
                                                                          applicationActivities:nil];
    if (activity.popoverPresentationController) {
        activity.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItems.firstObject;
    }
    [self presentViewController:activity animated:YES completion:nil];
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.visibleItems.count;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    if (!self.sectionHeaderLabel) {
        UILabel *label = [[UILabel alloc] init];
        label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
        label.textColor = [UIColor secondaryLabelColor];
        label.translatesAutoresizingMaskIntoConstraints = NO;

        UIView *container = [[UIView alloc] init];
        [container addSubview:label];
        [NSLayoutConstraint activateConstraints:@[
            [label.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:32],
            [label.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-32],
            [label.bottomAnchor constraintEqualToAnchor:container.bottomAnchor constant:-2],
            [label.topAnchor constraintGreaterThanOrEqualToAnchor:container.topAnchor]
        ]];
        self.sectionHeaderLabel = label;
        [self updateSectionHeader];
        return container;
    }
    return self.sectionHeaderLabel.superview;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    return 20.0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:ZernLogCellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:ZernLogCellID];
    }

    ZernLogItem *item = self.visibleItems[indexPath.row];
    ZernParser *parser = [ZernParser sharedParser];

    NSString *title = [item displayTitle];
    NSString *dateText = item.date ? [ZernListDateFormatter() stringFromDate:item.date] : @"--";
    NSString *subtitle = [NSString stringWithFormat:@"%@ · %@ · %@", dateText,
                          [parser titleForKind:item.kind], ZernFileSizeText(item.fileSize)];

    NSString *kw = self.activeKeyword;
    cell.textLabel.attributedText = ZernHighlightedString(title, kw,
                                                          [UIFont preferredFontForTextStyle:UIFontTextStyleBody],
                                                          [UIColor labelColor]);
    cell.textLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    cell.imageView.image = [self iconForItem:item];

    cell.detailTextLabel.attributedText = ZernHighlightedString(subtitle, kw,
                                                                [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote],
                                                                [UIColor secondaryLabelColor]);
    cell.detailTextLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    cell.accessoryType = UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.selecting) {
        [self updateToolbar];
        return;
    }
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row >= (NSInteger)self.visibleItems.count) {
        return;
    }
    ZernLogItem *item = self.visibleItems[indexPath.row];
    NSString *content = [NSString stringWithContentsOfFile:item.filePath
                                                  encoding:NSUTF8StringEncoding
                                                     error:nil];
    if (content.length == 0) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"text_read_fail", nil)
                                                                       message:NSLocalizedString(@"text_read_fail_msg", nil)
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"text_ok", nil) style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    ZernDetailVC *vc = [[ZernDetailVC alloc] init];
    vc.logItem = item;
    vc.rawLogText = content;
    vc.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)tableView:(UITableView *)tableView didDeselectRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.selecting) {
        [self updateToolbar];
    }
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView
trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.selecting || indexPath.row >= (NSInteger)self.visibleItems.count) {
        return nil;
    }
    ZernLogItem *item = self.visibleItems[indexPath.row];
    __weak typeof(self) weakSelf = self;

    UIContextualAction *deleteAction = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
                                                                               title:NSLocalizedString(@"text_delete", nil)
                                                                             handler:^(UIContextualAction * _Nonnull action, __kindof UIView * _Nonnull sourceView, void (^ _Nonnull completionHandler)(BOOL)) {
        BOOL ok = [weakSelf deleteItem:item];
        completionHandler(ok);
    }];
    deleteAction.image = [UIImage systemImageNamed:@"trash"];

    UIContextualAction *shareAction = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal
                                                                              title:NSLocalizedString(@"text_export", nil)
                                                                            handler:^(UIContextualAction * _Nonnull action, __kindof UIView * _Nonnull sourceView, void (^ _Nonnull completionHandler)(BOOL)) {
        [weakSelf exportItem:item];
        completionHandler(YES);
    }];
    shareAction.backgroundColor = [UIColor systemBlueColor];
    shareAction.image = [UIImage systemImageNamed:@"square.and.arrow.up"];

    UISwipeActionsConfiguration *config = [UISwipeActionsConfiguration configurationWithActions:@[deleteAction, shareAction]];
    config.performsFirstActionWithFullSwipe = YES;
    return config;
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView
leadingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.selecting || indexPath.row >= (NSInteger)self.visibleItems.count) {
        return nil;
    }
    if (![self filzaInstalled]) {
        return nil;
    }
    ZernLogItem *item = self.visibleItems[indexPath.row];
    __weak typeof(self) weakSelf = self;
    UIContextualAction *filzaAction = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal
                                                                              title:@"Filza"
                                                                            handler:^(UIContextualAction * _Nonnull action, __kindof UIView * _Nonnull sourceView, void (^ _Nonnull completionHandler)(BOOL)) {
        [weakSelf openInFilza:item.filePath];
        completionHandler(YES);
    }];
    filzaAction.backgroundColor = [UIColor systemIndigoColor];
    filzaAction.image = [UIImage systemImageNamed:@"folder"];
    return [UISwipeActionsConfiguration configurationWithActions:@[filzaAction]];
}

- (UIContextMenuConfiguration *)tableView:(UITableView *)tableView
contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath
                                    point:(CGPoint)point API_AVAILABLE(ios(13.0)) {
    if (self.selecting || indexPath.row >= (NSInteger)self.visibleItems.count) {
        return nil;
    }
    ZernLogItem *item = self.visibleItems[indexPath.row];
    __weak typeof(self) weakSelf = self;
    return [UIContextMenuConfiguration configurationWithIdentifier:nil
                                                   previewProvider:nil
                                                    actionProvider:^UIMenu * _Nullable(NSArray<UIMenuElement *> * _Nonnull suggestedActions) {
        NSMutableArray<UIMenuElement *> *actions = [NSMutableArray array];
        [actions addObject:[UIAction actionWithTitle:NSLocalizedString(@"text_export", nil)
                                               image:[UIImage systemImageNamed:@"square.and.arrow.up"]
                                          identifier:nil
                                             handler:^(UIAction * _Nonnull a) {
            [weakSelf exportItem:item];
        }]];
        if ([weakSelf filzaInstalled]) {
            [actions addObject:[UIAction actionWithTitle:NSLocalizedString(@"text_open_filza", nil)
                                                   image:[UIImage systemImageNamed:@"folder"]
                                              identifier:nil
                                                 handler:^(UIAction * _Nonnull a) {
                [weakSelf openInFilza:item.filePath];
            }]];
        }
        [actions addObject:[UIAction actionWithTitle:NSLocalizedString(@"text_copy_path", nil)
                                               image:[UIImage systemImageNamed:@"doc.on.doc"]
                                          identifier:nil
                                             handler:^(UIAction * _Nonnull a) {
            [UIPasteboard generalPasteboard].string = item.filePath;
        }]];
        UIAction *deleteAct = [UIAction actionWithTitle:NSLocalizedString(@"text_delete", nil)
                                                  image:[UIImage systemImageNamed:@"trash"]
                                             identifier:nil
                                                handler:^(UIAction * _Nonnull a) {
            [weakSelf deleteItem:item];
        }];
        deleteAct.attributes = UIMenuElementAttributesDestructive;
        [actions addObject:deleteAct];
        return [UIMenu menuWithChildren:actions];
    }];
}

#pragma mark - Single delete / export

- (BOOL)deleteItem:(ZernLogItem *)item {
    if (!item) {
        return NO;
    }
    NSError *error = nil;
    if (![[NSFileManager defaultManager] removeItemAtPath:item.filePath error:&error]) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"text_delete_fail", nil)
                                                                       message:error.localizedDescription ?: @""
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"text_ok", nil) style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return NO;
    }

    NSMutableArray<ZernLogItem *> *remaining = [self.allItems mutableCopy];
    [remaining removeObjectIdenticalTo:item];
    self.allItems = remaining;

    NSUInteger row = [self.visibleItems indexOfObjectIdenticalTo:item];
    if (row == NSNotFound) {
        [self applyFilter];
        return YES;
    }

    [self.tableView performBatchUpdates:^{
        [self.visibleItems removeObjectAtIndex:row];
        [self.tableView deleteRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:(NSInteger)row inSection:0]]
                              withRowAnimation:UITableViewRowAnimationAutomatic];
    } completion:^(BOOL finished) {
        [self updateSectionHeader];
        [self updateEmptyState];
    }];
    return YES;
}

- (void)exportItem:(ZernLogItem *)item {
    NSString *tempPath = [NSTemporaryDirectory() stringByAppendingPathComponent:item.fileName];
    [[NSFileManager defaultManager] removeItemAtPath:tempPath error:nil];
    [[NSFileManager defaultManager] copyItemAtPath:item.filePath toPath:tempPath error:nil];

    UIActivityViewController *activity = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:tempPath]]
                                                                          applicationActivities:nil];
    if (activity.popoverPresentationController) {
        activity.popoverPresentationController.sourceView = self.view;
        activity.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds),
                                                                      CGRectGetMidY(self.view.bounds), 1, 1);
    }
    [self presentViewController:activity animated:YES completion:nil];
}

#pragma mark - Filza

- (BOOL)filzaInstalled {
    return [[UIApplication sharedApplication] canOpenURL:[NSURL URLWithString:@"filza://"]];
}

- (void)openInFilza:(NSString *)path {
    NSString *encoded = [path stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"filza://view%@", encoded]];
    if (url) {
        [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
    }
}

#pragma mark - UISearchResultsUpdating

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    self.keyword = searchController.searchBar.text ?: @"";
    [self applyFilter];
}

@end
