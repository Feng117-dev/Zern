#import "ZernLiveVC.h"
#import "ZernCommon.h"
#import "ZernLiveLogger.h"

static NSString * const ZernLiveCellID = @"ZernLiveCell";
static const NSUInteger ZernLiveMaxLines = 5000;
static const NSTimeInterval ZernLiveReloadInterval = 0.5;

#pragma mark - Level labels

static NSString *ZernLiveLevelText(ZernLiveLevel level) {
    switch (level) {
        case ZernLiveLevelInfo:  return NSLocalizedString(@"live_level_info", nil);
        case ZernLiveLevelDebug: return NSLocalizedString(@"live_level_debug", nil);
        case ZernLiveLevelError: return NSLocalizedString(@"live_level_error_word", nil);
        case ZernLiveLevelFault: return NSLocalizedString(@"live_level_fault", nil);
        default:                 return NSLocalizedString(@"live_level_default", nil);
    }
}

static UIColor *ZernLiveLevelColor(ZernLiveLevel level) {
    switch (level) {
        case ZernLiveLevelFault: return [UIColor systemRedColor];
        case ZernLiveLevelError: return [UIColor systemOrangeColor];
        case ZernLiveLevelDebug: return [UIColor tertiaryLabelColor];
        case ZernLiveLevelInfo:  return [UIColor systemBlueColor];
        default:                 return [UIColor secondaryLabelColor];
    }
}

#pragma mark - Single item detail

@interface ZernLiveDetailVC : UIViewController <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic, strong) ZernLiveLine *line;
@property (nonatomic, strong) NSArray<NSArray<NSString *> *> *rows;
@property (nonatomic, copy) NSString *messageText;
@property (nonatomic, strong) UIBarButtonItem *duplicateItem;
@property (nonatomic, strong) UIButton *duplicateButton;

@end

@implementation ZernLiveDetailVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.title = self.line.process.length ? self.line.process : NSLocalizedString(@"text_tab_live", nil);
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;

    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.dateFormat = @"yyyy-MM-dd HH:mm:ss.SSS";

    NSMutableArray<NSArray<NSString *> *> *rows = [NSMutableArray array];
    [rows addObject:@[NSLocalizedString(@"live_detail_time", nil), [formatter stringFromDate:self.line.date ?: [NSDate date]]]];
    [rows addObject:@[NSLocalizedString(@"live_detail_process", nil), self.line.process.length ? self.line.process : @"-"]];
    if (self.line.pid > 0) {
        [rows addObject:@[NSLocalizedString(@"live_detail_pid", nil), [NSString stringWithFormat:@"%ld", (long)self.line.pid]]];
    }
    if (self.line.subsystemText.length) {
        [rows addObject:@[NSLocalizedString(@"live_detail_subsystem", nil), self.line.subsystemText]];
    }
    if (self.line.categoryText.length) {
        [rows addObject:@[NSLocalizedString(@"live_detail_category", nil), self.line.categoryText]];
    }
    [rows addObject:@[NSLocalizedString(@"live_detail_level", nil), ZernLiveLevelText(self.line.level)]];
    self.rows = rows;
    self.messageText = self.line.message.length ? self.line.message : (self.line.summary ?: @"");

    UITableView *tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    tableView.translatesAutoresizingMaskIntoConstraints = NO;
    tableView.dataSource = self;
    tableView.delegate = self;
    tableView.rowHeight = UITableViewAutomaticDimension;
    tableView.estimatedRowHeight = 44;
    tableView.cellLayoutMarginsFollowReadableWidth = NO;
    if (@available(iOS 15.0, *)) {
        tableView.sectionHeaderTopPadding = 0.0;
    }
    [self.view addSubview:tableView];
    [NSLayoutConstraint activateConstraints:@[
        [tableView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    UIButton *copyButton = [UIButton buttonWithType:UIButtonTypeSystem];
    copyButton.frame = CGRectMake(0, 0, 30, 30);
    UIImage *copyIcon = [UIImage systemImageNamed:@"doc.on.doc"
                                withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:19
                                                                                                 weight:UIImageSymbolWeightRegular]];
    [copyButton setImage:copyIcon forState:UIControlStateNormal];
    copyButton.tintColor = self.view.tintColor;
    copyButton.accessibilityLabel = NSLocalizedString(@"action_copy", nil);
    [copyButton addTarget:self action:@selector(copyText) forControlEvents:UIControlEventTouchUpInside];
    self.duplicateButton = copyButton;
    self.duplicateItem = [[UIBarButtonItem alloc] initWithCustomView:copyButton];

    UIBarButtonItem *shareItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"square.and.arrow.up"]
                                                                 style:UIBarButtonItemStylePlain
                                                                target:self
                                                                action:@selector(shareText)];
    self.navigationItem.rightBarButtonItems = @[shareItem, self.duplicateItem];
}

- (NSString *)fullText {
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.dateFormat = @"yyyy-MM-dd HH:mm:ss.SSS";
    NSMutableString *text = [NSMutableString string];
    [text appendFormat:@"%@  %@\n", [formatter stringFromDate:self.line.date ?: [NSDate date]],
     self.line.process.length ? self.line.process : @"-"];
    if (self.line.pid > 0) {
        [text appendFormat:@"PID %ld\n", (long)self.line.pid];
    }
    if (self.line.subsystemText.length) {
        [text appendFormat:@"%@ %@\n", NSLocalizedString(@"live_detail_subsystem", nil), self.line.subsystemText];
    }
    if (self.line.categoryText.length) {
        [text appendFormat:@"%@ %@\n", NSLocalizedString(@"live_detail_category", nil), self.line.categoryText];
    }
    [text appendFormat:@"\n%@", self.messageText ?: @""];
    return text;
}

- (void)copyText {
    if (!self.duplicateButton.enabled) {
        return;
    }
    [UIPasteboard generalPasteboard].string = [self fullText];

    self.duplicateButton.enabled = NO;
    [UIView animateWithDuration:0.2
                          delay:0
                        options:(UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction)
                     animations:^{
        self.duplicateButton.alpha = 0.45;
    } completion:nil];

    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIButton *button = weakSelf.duplicateButton;
        if (!button) {
            return;
        }
        [UIView transitionWithView:button
                          duration:0.35
                           options:(UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction)
                        animations:^{
            button.enabled = YES;
            button.alpha = 1.0;
        } completion:nil];
    });
}

- (void)shareText {
    UIActivityViewController *activity = [[UIActivityViewController alloc] initWithActivityItems:@[[self fullText]]
                                                                          applicationActivities:nil];
    if (activity.popoverPresentationController) {
        activity.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItems.firstObject;
    }
    [self presentViewController:activity animated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? (NSInteger)self.rows.count : 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? NSLocalizedString(@"detail_section_overview", nil) : NSLocalizedString(@"live_detail_message", nil);
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cellID = @"ZernLiveDetailCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellID];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    if (indexPath.section == 0) {
        NSArray<NSString *> *row = self.rows[indexPath.row];
        cell.textLabel.text = row[0];
        cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
        cell.textLabel.textColor = [UIColor secondaryLabelColor];
        cell.detailTextLabel.text = row[1];
        cell.detailTextLabel.numberOfLines = 0;
        cell.detailTextLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        cell.detailTextLabel.textColor = [UIColor labelColor];
    } else {
        cell.textLabel.text = nil;
        cell.detailTextLabel.text = self.messageText;
        cell.detailTextLabel.numberOfLines = 0;
        cell.detailTextLabel.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
        cell.detailTextLabel.textColor = [UIColor labelColor];
    }
    return cell;
}

- (UIContextMenuConfiguration *)tableView:(UITableView *)tableView
contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath
                                    point:(CGPoint)point {
    NSString *text = indexPath.section == 0 ? self.rows[indexPath.row][1] : self.messageText;
    if (text.length == 0) {
        return nil;
    }
    return [UIContextMenuConfiguration configurationWithIdentifier:nil
                                                   previewProvider:nil
                                                    actionProvider:^UIMenu * _Nullable(NSArray<UIMenuElement *> * _Nonnull suggestedActions) {
        UIAction *copy = [UIAction actionWithTitle:NSLocalizedString(@"text_copy", nil)
                                            image:[UIImage systemImageNamed:@"doc.on.doc"]
                                       identifier:nil
                                          handler:^(UIAction * _Nonnull action) {
            [UIPasteboard generalPasteboard].string = text;
        }];
        return [UIMenu menuWithChildren:@[copy]];
    }];
}

@end

#pragma mark - Live page

@interface ZernLiveVC () <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIView *statusBar;
@property (nonatomic, strong) UILabel *statusDot;
@property (nonatomic, strong) UILabel *statusLabel;

@property (nonatomic, strong) NSMutableArray<ZernLiveLine *> *lines;
@property (nonatomic, strong) NSMutableArray<ZernLiveLine *> *visibleLines;
@property (nonatomic, assign) BOOL paused;
@property (nonatomic, assign) BOOL needsReload;
@property (nonatomic, assign) BOOL followTail;
@property (nonatomic, assign) BOOL autoPauseOnError;

@property (nonatomic, assign) BOOL regexEnabled;

@property (nonatomic, strong) NSMutableSet<NSString *> *subsystemFilter;
@property (nonatomic, strong) UIButton *jumpButton;
@property (nonatomic, assign) BOOL jumpVisible;

@property (nonatomic, assign) NSInteger levelFilter;
@property (nonatomic, strong) NSMutableSet<NSString *> *processFilter;
@property (nonatomic, copy) NSString *keyword;

@property (nonatomic, strong) NSTimer *reloadTimer;
@property (nonatomic, strong) UIBarButtonItem *pauseItem;
@property (nonatomic, strong) UIBarButtonItem *filterItem;

@end

@implementation ZernLiveVC

- (void)viewDidLoad {
    [super viewDidLoad];

    self.title = NSLocalizedString(@"text_tab_live", nil);
    self.view.backgroundColor = [UIColor systemBackgroundColor];
    self.lines = [NSMutableArray array];
    self.visibleLines = [NSMutableArray array];
    self.processFilter = [NSMutableSet set];
    self.subsystemFilter = [NSMutableSet set];
    self.keyword = @"";
    self.followTail = YES;
    self.levelFilter = 0;

    [self setupNavigationItems];
    [self setupTableView];
    [self setupStatusBar];
    [self connectLogger];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [[ZernLiveLogger sharedLogger] start];
    [self startReloadTimer];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self stopReloadTimer];
}

- (void)dealloc {
    [self stopReloadTimer];
    [ZernLiveLogger sharedLogger].onLine = nil;
    [ZernLiveLogger sharedLogger].onSourceChange = nil;
    [ZernLiveLogger sharedLogger].onTick = nil;
}

#pragma mark - UI

- (void)setupNavigationItems {
    self.pauseItem = [[UIBarButtonItem alloc] initWithImage:[UIImage imageNamed:@"pause.fill"]
                                                      style:UIBarButtonItemStylePlain
                                                     target:self
                                                     action:@selector(togglePause)];
    if (!self.pauseItem.image) {
        self.pauseItem.image = [UIImage systemImageNamed:@"pause.fill"];
    }
    self.pauseItem.accessibilityLabel = NSLocalizedString(@"live_pause", nil);

    self.filterItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"line.3.horizontal.decrease.circle"]
                                                       style:UIBarButtonItemStylePlain
                                                      target:nil
                                                      action:nil];
    self.filterItem.menu = [self buildFilterMenu];

    UIBarButtonItem *clearItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"trash"]
                                                                  style:UIBarButtonItemStylePlain
                                                                 target:self
                                                                 action:@selector(clearLines)];
    clearItem.accessibilityLabel = NSLocalizedString(@"live_clear", nil);

    self.navigationItem.leftBarButtonItem = clearItem;
    self.navigationItem.rightBarButtonItems = @[self.pauseItem, self.filterItem];
}

- (NSArray<NSString *> *)knownProcesses {
    NSMutableSet<NSString *> *set = [NSMutableSet set];
    for (ZernLiveLine *line in self.lines) {
        if (line.process.length) {
            [set addObject:line.process];
        } else if (line.title.length) {
            [set addObject:line.title];
        }
        if (set.count >= 40) {
            break;
        }
    }
    return [set.allObjects sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
}

- (NSArray<NSString *> *)knownSubsystems {
    NSMutableSet<NSString *> *set = [NSMutableSet set];
    for (ZernLiveLine *line in self.lines) {
        if (line.subsystemText.length) {
            [set addObject:line.subsystemText];
        }
        if (set.count >= 24) {
            break;
        }
    }
    return [set.allObjects sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
}

- (UIMenu *)buildFilterMenu {
    __weak typeof(self) weakSelf = self;

    NSMutableArray<UIMenuElement *> *processActions = [NSMutableArray array];
    NSArray<NSString *> *processes = [self knownProcesses];
    for (NSString *name in processes) {
        UIAction *action = [UIAction actionWithTitle:name image:nil identifier:nil handler:^(UIAction * _Nonnull a) {
            if ([weakSelf.processFilter containsObject:name]) {
                [weakSelf.processFilter removeObject:name];
            } else {
                [weakSelf.processFilter addObject:name];
            }
            weakSelf.filterItem.menu = [weakSelf buildFilterMenu];
            [weakSelf rebuildVisibleLines];
        }];
        action.state = [self.processFilter containsObject:name] ? UIMenuElementStateOn : UIMenuElementStateOff;
        [processActions addObject:action];
    }

    UIAction *allProcesses = [UIAction actionWithTitle:NSLocalizedString(@"live_process_all", nil)
                                                 image:[UIImage systemImageNamed:@"square.stack.3d.up"]
                                            identifier:nil
                                               handler:^(UIAction * _Nonnull a) {
        [weakSelf.processFilter removeAllObjects];
        weakSelf.filterItem.menu = [weakSelf buildFilterMenu];
        [weakSelf rebuildVisibleLines];
    }];
    allProcesses.state = self.processFilter.count == 0 ? UIMenuElementStateOn : UIMenuElementStateOff;

    UIMenu *processMenu;
    if (processActions.count) {
        processMenu = [UIMenu menuWithTitle:NSLocalizedString(@"live_process", nil)
                                      image:[UIImage systemImageNamed:@"app.connected.to.app.below.fill"]
                                 identifier:nil
                                    options:0
                                  children:[@[allProcesses] arrayByAddingObjectsFromArray:processActions]];
    } else {
        processMenu = [UIMenu menuWithTitle:NSLocalizedString(@"live_process", nil)
                                      image:[UIImage systemImageNamed:@"app.connected.to.app.below.fill"]
                                 identifier:nil
                                    options:0
                                  children:@[allProcesses]];
    }

    NSArray<NSArray *> *levels = @[
        @[NSLocalizedString(@"live_level_all", nil), @0],
        @[NSLocalizedString(@"live_level_error", nil), @1],
        @[NSLocalizedString(@"live_level_fault", nil), @2],
        @[NSLocalizedString(@"live_level_debug", nil), @3]
    ];
    NSMutableArray<UIMenuElement *> *levelActions = [NSMutableArray array];
    for (NSArray *pair in levels) {
        NSInteger value = [pair[1] integerValue];
        UIAction *action = [UIAction actionWithTitle:pair[0] image:nil identifier:nil handler:^(UIAction * _Nonnull a) {
            weakSelf.levelFilter = value;
            weakSelf.filterItem.menu = [weakSelf buildFilterMenu];
            [weakSelf rebuildVisibleLines];
        }];
        action.state = (self.levelFilter == value) ? UIMenuElementStateOn : UIMenuElementStateOff;
        [levelActions addObject:action];
    }
    UIMenu *levelMenu = [UIMenu menuWithTitle:NSLocalizedString(@"live_level", nil)
                                       image:[UIImage systemImageNamed:@"exclamationmark.triangle"]
                                  identifier:nil
                                     options:0
                                    children:levelActions];

    NSMutableArray<UIMenuElement *> *subsystemActions = [NSMutableArray array];
    for (NSString *name in [self knownSubsystems]) {
        UIAction *action = [UIAction actionWithTitle:name image:nil identifier:nil handler:^(UIAction * _Nonnull a) {
            if ([weakSelf.subsystemFilter containsObject:name]) {
                [weakSelf.subsystemFilter removeObject:name];
            } else {
                [weakSelf.subsystemFilter addObject:name];
            }
            weakSelf.filterItem.menu = [weakSelf buildFilterMenu];
            [weakSelf rebuildVisibleLines];
        }];
        action.state = [self.subsystemFilter containsObject:name] ? UIMenuElementStateOn : UIMenuElementStateOff;
        [subsystemActions addObject:action];
    }
    UIAction *allSubsystems = [UIAction actionWithTitle:NSLocalizedString(@"live_subsystem_all", nil)
                                                  image:[UIImage systemImageNamed:@"square.stack.3d.up"]
                                             identifier:nil
                                                handler:^(UIAction * _Nonnull a) {
        [weakSelf.subsystemFilter removeAllObjects];
        weakSelf.filterItem.menu = [weakSelf buildFilterMenu];
        [weakSelf rebuildVisibleLines];
    }];
    allSubsystems.state = self.subsystemFilter.count == 0 ? UIMenuElementStateOn : UIMenuElementStateOff;

    NSMutableArray<UIMenuElement *> *subsystemChildren = [NSMutableArray arrayWithObject:allSubsystems];
    [subsystemChildren addObjectsFromArray:subsystemActions];
    UIMenu *subsystemMenu = [UIMenu menuWithTitle:NSLocalizedString(@"live_subsystem", nil)
                                            image:[UIImage systemImageNamed:@"shippingbox"]
                                       identifier:nil
                                          options:0
                                         children:subsystemChildren];

    UIAction *regexAction = [UIAction actionWithTitle:NSLocalizedString(@"live_regex", nil)
                                                image:[UIImage systemImageNamed:@"textformat.abc.dottedunderline"]
                                           identifier:nil
                                              handler:^(UIAction * _Nonnull action) {
        weakSelf.regexEnabled = !weakSelf.regexEnabled;
        weakSelf.filterItem.menu = [weakSelf buildFilterMenu];
        [weakSelf rebuildVisibleLines];
    }];
    regexAction.state = self.regexEnabled ? UIMenuElementStateOn : UIMenuElementStateOff;

    UIAction *keywordAction = [UIAction actionWithTitle:self.keyword.length
                                                         ? [NSString stringWithFormat:@"%@: %@",
                                                            NSLocalizedString(@"live_filter_keyword", nil), self.keyword]
                                                         : NSLocalizedString(@"live_filter_keyword", nil)
                                                  image:[UIImage systemImageNamed:@"text.magnifyingglass"]
                                             identifier:nil
                                                handler:^(UIAction * _Nonnull action) {
        [weakSelf askKeyword];
    }];

    UIAction *clearFilter = [UIAction actionWithTitle:NSLocalizedString(@"live_filter_clear", nil)
                                                image:[UIImage systemImageNamed:@"xmark.circle"]
                                           identifier:nil
                                              handler:^(UIAction * _Nonnull action) {
        weakSelf.keyword = @"";
        weakSelf.levelFilter = 0;
        weakSelf.regexEnabled = NO;
        [weakSelf.processFilter removeAllObjects];
        [weakSelf.subsystemFilter removeAllObjects];
        weakSelf.filterItem.menu = [weakSelf buildFilterMenu];
        [weakSelf rebuildVisibleLines];
    }];
    clearFilter.attributes = UIMenuElementAttributesDestructive;

    UIAction *followAction = [UIAction actionWithTitle:NSLocalizedString(@"live_follow", nil)
                                                 image:[UIImage systemImageNamed:@"arrow.down.to.line"]
                                            identifier:nil
                                               handler:^(UIAction * _Nonnull action) {
        weakSelf.followTail = !weakSelf.followTail;
        weakSelf.filterItem.menu = [weakSelf buildFilterMenu];
        if (weakSelf.followTail) {
            [weakSelf scrollToBottomIfFollowing];
        }
    }];
    followAction.state = self.followTail ? UIMenuElementStateOn : UIMenuElementStateOff;

    UIAction *exportAction = [UIAction actionWithTitle:NSLocalizedString(@"live_export", nil)
                                                 image:[UIImage systemImageNamed:@"square.and.arrow.up"]
                                            identifier:nil
                                               handler:^(UIAction * _Nonnull action) {
        [weakSelf exportCurrentLog];
    }];

    UIAction *autoPauseAction = [UIAction actionWithTitle:NSLocalizedString(@"live_autopause", nil)
                                                    image:[UIImage systemImageNamed:@"pause.circle"]
                                               identifier:nil
                                                  handler:^(UIAction * _Nonnull action) {
        weakSelf.autoPauseOnError = !weakSelf.autoPauseOnError;
        weakSelf.filterItem.menu = [weakSelf buildFilterMenu];
    }];
    autoPauseAction.state = self.autoPauseOnError ? UIMenuElementStateOn : UIMenuElementStateOff;

    UIAction *diagAction = [UIAction actionWithTitle:NSLocalizedString(@"live_diagnostics", nil)
                                               image:[UIImage systemImageNamed:@"stethoscope"]
                                          identifier:nil
                                             handler:^(UIAction * _Nonnull action) {
        [weakSelf showDiagnostics];
    }];

    return [UIMenu menuWithChildren:@[processMenu, levelMenu, subsystemMenu,
                                      keywordAction, regexAction, clearFilter,
                                      followAction, autoPauseAction, exportAction, diagAction]];
}

- (void)askKeyword {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"live_filter_keyword", nil)
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField * _Nonnull textField) {
        textField.placeholder = NSLocalizedString(@"live_filter_keyword_placeholder", nil);
        textField.text = self.keyword;
        textField.clearButtonMode = UITextFieldViewModeWhileEditing;
        textField.autocapitalizationType = UITextAutocapitalizationTypeNone;
        textField.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"text_cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"text_ok", nil) style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction * _Nonnull action) {
        weakSelf.keyword = alert.textFields.firstObject.text ?: @"";
        weakSelf.filterItem.menu = [weakSelf buildFilterMenu];
        [weakSelf rebuildVisibleLines];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)setupTableView {
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 58.0;
    self.tableView.separatorInset = UIEdgeInsetsMake(0, 16, 0, 16);
    self.tableView.backgroundColor = [UIColor systemBackgroundColor];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.tableView.cellLayoutMarginsFollowReadableWidth = NO;
    [self.view addSubview:self.tableView];
}

- (void)setupStatusBar {
    self.statusBar = [[UIView alloc] init];
    self.statusBar.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusBar.backgroundColor = [UIColor secondarySystemBackgroundColor];

    self.statusDot = [[UILabel alloc] init];
    self.statusDot.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusDot.backgroundColor = [UIColor systemGreenColor];
    self.statusDot.layer.cornerRadius = 3.5;
    self.statusDot.clipsToBounds = YES;

    self.statusLabel = [[UILabel alloc] init];
    self.statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption2];
    self.statusLabel.textColor = [UIColor secondaryLabelColor];
    self.statusLabel.lineBreakMode = NSLineBreakByTruncatingTail;

    [self.statusBar addSubview:self.statusDot];
    [self.statusBar addSubview:self.statusLabel];
    [self.view addSubview:self.statusBar];

    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.statusBar.topAnchor],

        [self.statusBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.statusBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.statusBar.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],
        [self.statusBar.heightAnchor constraintEqualToConstant:26],

        [self.statusDot.leadingAnchor constraintEqualToAnchor:self.statusBar.leadingAnchor constant:12],
        [self.statusDot.centerYAnchor constraintEqualToAnchor:self.statusBar.centerYAnchor],
        [self.statusDot.widthAnchor constraintEqualToConstant:7],
        [self.statusDot.heightAnchor constraintEqualToConstant:7],

        [self.statusLabel.leadingAnchor constraintEqualToAnchor:self.statusDot.trailingAnchor constant:6],
        [self.statusLabel.trailingAnchor constraintEqualToAnchor:self.statusBar.trailingAnchor constant:-12],
        [self.statusLabel.centerYAnchor constraintEqualToAnchor:self.statusBar.centerYAnchor]
    ]];

    self.jumpButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.jumpButton.translatesAutoresizingMaskIntoConstraints = NO;
    UIImage *jumpImage = [UIImage systemImageNamed:@"arrow.down.circle.fill"
                                  withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:28
                                                                                                   weight:UIImageSymbolWeightRegular]];
    [self.jumpButton setImage:jumpImage forState:UIControlStateNormal];
    self.jumpButton.tintColor = [UIColor secondaryLabelColor];
    self.jumpButton.backgroundColor = [UIColor secondarySystemBackgroundColor];
    self.jumpButton.layer.cornerRadius = 22.0;
    self.jumpButton.layer.shadowColor = [UIColor blackColor].CGColor;
    self.jumpButton.layer.shadowOpacity = 0.12;
    self.jumpButton.layer.shadowRadius = 6.0;
    self.jumpButton.layer.shadowOffset = CGSizeMake(0, 2);
    self.jumpButton.accessibilityLabel = NSLocalizedString(@"live_jump_latest", nil);
    self.jumpButton.hidden = YES;
    self.jumpButton.alpha = 0.0;
    self.jumpVisible = NO;
    [self.jumpButton addTarget:self action:@selector(jumpToLatest) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.jumpButton];

    [NSLayoutConstraint activateConstraints:@[
        [self.jumpButton.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        [self.jumpButton.bottomAnchor constraintEqualToAnchor:self.statusBar.topAnchor constant:-12],
        [self.jumpButton.widthAnchor constraintEqualToConstant:44],
        [self.jumpButton.heightAnchor constraintEqualToConstant:44]
    ]];

    [self updateStatusBar];
}

- (void)jumpToLatest {
    self.followTail = YES;
    [self.tableView layoutIfNeeded];
    NSInteger rows = (NSInteger)self.visibleLines.count;
    if (rows > 0) {
        @try {
            [self.tableView scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:rows - 1 inSection:0]
                                  atScrollPosition:UITableViewScrollPositionBottom
                                          animated:YES];
        } @catch (__unused NSException *exception) {
        }
    }
    [self updateJumpButton];
    [self updateStatusBar];
}

- (void)updateJumpButton {
    BOOL shouldShow = self.visibleLines.count > 0 && ![self isNearBottom];
    if (shouldShow == self.jumpVisible) {
        return;
    }
    self.jumpVisible = shouldShow;

    if (shouldShow) {
        self.jumpButton.hidden = NO;
        self.jumpButton.alpha = 0.0;
        self.jumpButton.transform = CGAffineTransformMakeScale(0.88, 0.88);
        [UIView animateWithDuration:0.24
                              delay:0
                            options:(UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction)
                         animations:^{
            self.jumpButton.alpha = 1.0;
            self.jumpButton.transform = CGAffineTransformIdentity;
        } completion:nil];
    } else {
        [UIView animateWithDuration:0.2
                              delay:0
                            options:(UIViewAnimationOptionCurveEaseIn | UIViewAnimationOptionAllowUserInteraction)
                         animations:^{
            self.jumpButton.alpha = 0.0;
            self.jumpButton.transform = CGAffineTransformMakeScale(0.88, 0.88);
        } completion:^(BOOL finished) {
            if (!self.jumpVisible) {
                self.jumpButton.hidden = YES;
                self.jumpButton.transform = CGAffineTransformIdentity;
            }
        }];
    }
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if (scrollView.isDragging || scrollView.isDecelerating || scrollView.isTracking) {
        [self updateJumpButton];
    }
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
    if (!decelerate) {
        [self updateJumpButton];
    }
}

#pragma mark - Data

- (void)connectLogger {
    __weak typeof(self) weakSelf = self;
    ZernLiveLogger *logger = [ZernLiveLogger sharedLogger];

    logger.onSourceChange = ^(NSString *sourceName) {
        [weakSelf updateStatusBar];
    };
    logger.onLine = ^(ZernLiveLine *line) {
        [weakSelf appendLine:line];
    };
    logger.onTick = ^{
        [weakSelf updateStatusBar];
    };

    [logger start];
    [self updateStatusBar];
}

- (void)appendLine:(ZernLiveLine *)line {
    if (!line) {
        return;
    }
    [self.lines addObject:line];
    if (self.lines.count > ZernLiveMaxLines) {
        [self.lines removeObjectsInRange:NSMakeRange(0, self.lines.count - ZernLiveMaxLines)];
    }

    if ([self linePassesFilter:line]) {
        [self.visibleLines addObject:line];
        if (self.visibleLines.count > ZernLiveMaxLines) {
            [self.visibleLines removeObjectsInRange:NSMakeRange(0, self.visibleLines.count - ZernLiveMaxLines)];
        }
        if (!self.paused) {
            self.needsReload = YES;
        }
        if (self.autoPauseOnError && !self.paused && line.level >= ZernLiveLevelError) {
            self.paused = YES;
            self.pauseItem.image = [UIImage systemImageNamed:@"play.fill"];
            self.pauseItem.accessibilityLabel = NSLocalizedString(@"live_resume", nil);
            [self.tableView reloadData];
            [self scrollToBottomIfFollowing];
        }
    }
    [self updateStatusBar];
}

- (BOOL)linePassesFilter:(ZernLiveLine *)line {
    if (self.processFilter.count > 0) {
        NSString *name = line.process.length ? line.process : line.title;
        if (!name || ![self.processFilter containsObject:name]) {
            return NO;
        }
    }

    switch (self.levelFilter) {
        case 1:
            if (line.level < ZernLiveLevelError) {
                return NO;
            }
            break;
        case 2:
            if (line.level != ZernLiveLevelFault) {
                return NO;
            }
            break;
        case 3:
            return YES;
        default:
            if (line.level == ZernLiveLevelDebug) {
                return NO;
            }
            break;
    }

    if (self.subsystemFilter.count > 0) {
        if (!line.subsystemText.length || ![self.subsystemFilter containsObject:line.subsystemText]) {
            return NO;
        }
    }

    if (self.keyword.length > 0) {
        NSString *haystack = [NSString stringWithFormat:@"%@ %@ %@ %@",
                              line.title ?: @"", line.process ?: @"", line.subsystemText ?: @"",
                              line.summary ?: @""];
        if (self.regexEnabled) {
            NSError *error = nil;
            NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:self.keyword
                                                                                  options:NSRegularExpressionCaseInsensitive
                                                                                    error:&error];
            if (regex) {
                NSRange full = NSMakeRange(0, haystack.length);
                if ([regex firstMatchInString:haystack options:0 range:full] == nil) {
                    return NO;
                }
            } else if ([haystack rangeOfString:self.keyword options:NSCaseInsensitiveSearch].location == NSNotFound) {
                return NO;
            }
        } else if ([haystack rangeOfString:self.keyword options:NSCaseInsensitiveSearch].location == NSNotFound) {
            return NO;
        }
    }
    return YES;
}

- (void)rebuildVisibleLines {
    [self.visibleLines removeAllObjects];
    for (ZernLiveLine *line in self.lines) {
        if ([self linePassesFilter:line]) {
            [self.visibleLines addObject:line];
        }
    }
    self.needsReload = NO;
    [self.tableView reloadData];
    [self scrollToBottomIfFollowing];
    [self updateStatusBar];
    [self updateJumpButton];
}

#pragma mark - Refresh cadence

- (void)startReloadTimer {
    if (self.reloadTimer) {
        return;
    }
    self.reloadTimer = [NSTimer scheduledTimerWithTimeInterval:ZernLiveReloadInterval
                                                       target:self
                                                     selector:@selector(tickReload)
                                                     userInfo:nil
                                                      repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:self.reloadTimer forMode:NSRunLoopCommonModes];
}

- (void)stopReloadTimer {
    [self.reloadTimer invalidate];
    self.reloadTimer = nil;
}

- (void)tickReload {
    if (self.paused || !self.needsReload) {
        return;
    }
    self.needsReload = NO;

    BOOL follow = self.followTail && [self isNearBottom];
    [self.tableView reloadData];
    if (follow) {
        [self scrollToBottomIfFollowing];
    }
}

- (BOOL)isNearBottom {
    CGFloat offset = self.tableView.contentOffset.y;
    CGFloat maxOffset = MAX(0, self.tableView.contentSize.height - self.tableView.bounds.size.height
                           + self.tableView.adjustedContentInset.bottom);
    if (maxOffset <= 0) {
        return YES;
    }
    return (maxOffset - offset) < 80.0;
}

- (void)scrollToBottomIfFollowing {
    if (!self.followTail) {
        return;
    }
    NSInteger count = (NSInteger)self.visibleLines.count;
    if (count == 0) {
        return;
    }
    [self.tableView scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:count - 1 inSection:0]
                          atScrollPosition:UITableViewScrollPositionBottom
                                  animated:NO];
}

#pragma mark - Actions

- (void)togglePause {
    self.paused = !self.paused;
    self.pauseItem.image = [UIImage systemImageNamed:self.paused ? @"play.fill" : @"pause.fill"];
    self.pauseItem.accessibilityLabel = self.paused ? NSLocalizedString(@"live_resume", nil) : NSLocalizedString(@"live_pause", nil);

    if (!self.paused) {
        self.needsReload = YES;
        [self tickReload];
    }
    [self updateStatusBar];
}

- (void)clearLines {
    [self.lines removeAllObjects];
    [self.visibleLines removeAllObjects];
    self.needsReload = NO;
    [self.tableView reloadData];
    [self updateStatusBar];
}

- (void)exportCurrentLog {
    if (self.visibleLines.count == 0) {
        return;
    }
    NSMutableString *text = [NSMutableString string];
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.dateFormat = @"yyyy-MM-dd HH:mm:ss.SSS";
    for (ZernLiveLine *line in self.visibleLines) {
        [text appendFormat:@"%@  %@%@  %@\n",
         [formatter stringFromDate:line.date ?: [NSDate date]],
         line.process.length ? line.process : @"-",
         line.pid > 0 ? [NSString stringWithFormat:@"[%ld]", (long)line.pid] : @"",
         line.message ?: line.summary ?: @""];
    }

    NSDateFormatter *nameFormatter = [[NSDateFormatter alloc] init];
    nameFormatter.dateFormat = @"yyyyMMdd-HHmmss";
    NSString *fileName = [NSString stringWithFormat:@"Zern-Stream-%@.log", [nameFormatter stringFromDate:[NSDate date]]];
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:fileName];
    [text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];

    UIActivityViewController *activity = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:path]]
                                                                          applicationActivities:nil];
    if (activity.popoverPresentationController) {
        activity.popoverPresentationController.barButtonItem = self.filterItem;
    }
    [self presentViewController:activity animated:YES completion:nil];
}

- (void)showDiagnostics {
    NSString *text = [[ZernLiveLogger sharedLogger] diagnosticsText];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"live_diagnostics", nil)
                                                                   message:text
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"text_copy", nil) style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction * _Nonnull action) {
        [UIPasteboard generalPasteboard].string = text;
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"text_ok", nil) style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - Status bar

- (void)updateStatusBar {
    ZernLiveLogger *logger = [ZernLiveLogger sharedLogger];
    NSString *stateText = self.paused ? NSLocalizedString(@"live_status_paused", nil) : NSLocalizedString(@"live_status_live", nil);
    NSString *followText = self.followTail ? NSLocalizedString(@"live_follow_on", nil) : NSLocalizedString(@"live_follow_off", nil);

    NSString *text = [NSString stringWithFormat:@"%@ · %@ · %lu %@ · %@ %ld · %@ %.2f · %@ %@",
                      stateText, followText,
                      (unsigned long)self.visibleLines.count,
                      NSLocalizedString(@"text_unit_count", nil),
                      NSLocalizedString(@"live_watching", nil), (long)logger.trackedFileCount,
                      NSLocalizedString(@"live_load", nil), logger.loadAverage,
                      NSLocalizedString(@"live_free", nil), logger.freeMemoryText ?: @"-"];
    self.statusLabel.text = text;
    self.statusDot.backgroundColor = self.paused ? [UIColor systemOrangeColor] : [UIColor systemGreenColor];

    [self updateEmptyState];
}

- (void)updateEmptyState {
    if (self.visibleLines.count > 0) {
        self.tableView.backgroundView = nil;
        return;
    }
    UILabel *label = [[UILabel alloc] init];
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentCenter;
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    label.textColor = [UIColor secondaryLabelColor];

    ZernLiveLogger *logger = [ZernLiveLogger sharedLogger];
    NSString *head = self.paused ? NSLocalizedString(@"live_empty_paused", nil) : NSLocalizedString(@"live_empty", nil);
    if (logger.privateStreamActive && logger.privateEventCount == 0) {
        label.text = [head stringByAppendingFormat:@"\n\n%@", NSLocalizedString(@"live_empty_nostream", nil)];
    } else {
        label.text = head;
    }
    self.tableView.backgroundView = label;
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.visibleLines.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:ZernLiveCellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:ZernLiveCellID];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    ZernLiveLine *line = self.visibleLines[indexPath.row];

    cell.textLabel.text = line.title;
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.textLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    cell.textLabel.numberOfLines = 1;

    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.dateFormat = @"HH:mm:ss";
    NSString *subtitle = [NSString stringWithFormat:@"%@ · %@",
                          [formatter stringFromDate:line.date ?: [NSDate date]],
                          line.summary ?: @""];
    UIFont *subtitleFont = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    UIColor *subtitleColor = line.level >= ZernLiveLevelError
        ? ZernLiveLevelColor(line.level)
        : [UIColor secondaryLabelColor];
    cell.detailTextLabel.attributedText = ZernHighlightedString(subtitle,
                                                               self.regexEnabled ? @"" : (self.keyword ?: @""),
                                                               subtitleFont,
                                                               subtitleColor);
    cell.detailTextLabel.numberOfLines = 2;
    return cell;
}

- (UIContextMenuConfiguration *)tableView:(UITableView *)tableView
contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath
                                    point:(CGPoint)point {
    if (indexPath.row >= (NSInteger)self.visibleLines.count) {
        return nil;
    }
    ZernLiveLine *line = self.visibleLines[indexPath.row];
    __weak typeof(self) weakSelf = self;
    NSString *processName = line.process.length ? line.process : line.title;

    return [UIContextMenuConfiguration configurationWithIdentifier:nil
                                                   previewProvider:nil
                                                    actionProvider:^UIMenu * _Nullable(NSArray<UIMenuElement *> * _Nonnull suggestedActions) {
        NSMutableArray<UIMenuElement *> *actions = [NSMutableArray array];

        UIAction *copy = [UIAction actionWithTitle:NSLocalizedString(@"text_copy", nil)
                                            image:[UIImage systemImageNamed:@"doc.on.doc"]
                                       identifier:nil
                                          handler:^(UIAction * _Nonnull action) {
            [UIPasteboard generalPasteboard].string = line.message.length ? line.message : line.summary;
        }];
        [actions addObject:copy];

        if (processName.length) {
            UIAction *onlyProcess = [UIAction actionWithTitle:NSLocalizedString(@"live_ctx_only_process", nil)
                                                        image:[UIImage systemImageNamed:@"line.3.horizontal.decrease"]
                                                   identifier:nil
                                                      handler:^(UIAction * _Nonnull action) {
                [weakSelf.processFilter removeAllObjects];
                [weakSelf.processFilter addObject:processName];
                weakSelf.filterItem.menu = [weakSelf buildFilterMenu];
                [weakSelf rebuildVisibleLines];
            }];
            [actions addObject:onlyProcess];
        }

        if (line.subsystemText.length) {
            UIAction *onlySubsystem = [UIAction actionWithTitle:NSLocalizedString(@"live_ctx_only_subsystem", nil)
                                                          image:[UIImage systemImageNamed:@"shippingbox"]
                                                     identifier:nil
                                                        handler:^(UIAction * _Nonnull action) {
                [weakSelf.subsystemFilter removeAllObjects];
                [weakSelf.subsystemFilter addObject:line.subsystemText];
                weakSelf.filterItem.menu = [weakSelf buildFilterMenu];
                [weakSelf rebuildVisibleLines];
            }];
            [actions addObject:onlySubsystem];
        }

        NSString *text = line.summary ?: line.message;
        if (text.length) {
            UIAction *search = [UIAction actionWithTitle:NSLocalizedString(@"live_ctx_search", nil)
                                                   image:[UIImage systemImageNamed:@"magnifyingglass"]
                                              identifier:nil
                                                 handler:^(UIAction * _Nonnull action) {
                NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                weakSelf.keyword = trimmed.length > 24 ? [trimmed substringToIndex:24] : trimmed;
                weakSelf.filterItem.menu = [weakSelf buildFilterMenu];
                [weakSelf rebuildVisibleLines];
            }];
            [actions addObject:search];
        }

        return [UIMenu menuWithChildren:actions];
    }];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row >= (NSInteger)self.visibleLines.count) {
        return;
    }
    ZernLiveDetailVC *vc = [[ZernLiveDetailVC alloc] init];
    vc.line = self.visibleLines[indexPath.row];
    vc.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:vc animated:YES];
}

@end
