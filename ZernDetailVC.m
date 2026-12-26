#import "ZernDetailVC.h"
#import "ZernCommon.h"

static NSString * const ZernKeyValueCellID = @"ZernKeyValueCell";
static NSString * const ZernBlockCellID = @"ZernBlockCell";
static NSString * const ZernActionCellID = @"ZernActionCell";

static const NSUInteger ZernFramesCollapsed = 12;
static const NSUInteger ZernImagesCollapsed = 8;

#pragma mark - Row / section model

@interface ZernDetailRow : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *value;
@property (nonatomic, assign) BOOL monospaced;
@property (nonatomic, assign) BOOL isAction;
+ (instancetype)rowWithTitle:(NSString *)title value:(NSString *)value monospaced:(BOOL)monospaced;
+ (instancetype)actionRowWithTitle:(NSString *)title;
@end

@implementation ZernDetailRow
+ (instancetype)rowWithTitle:(NSString *)title value:(NSString *)value monospaced:(BOOL)monospaced {
    ZernDetailRow *row = [[ZernDetailRow alloc] init];
    row.title = title ?: @"";
    row.value = value ?: @"";
    row.monospaced = monospaced;
    return row;
}
+ (instancetype)actionRowWithTitle:(NSString *)title {
    ZernDetailRow *row = [[ZernDetailRow alloc] init];
    row.title = title ?: @"";
    row.value = @"";
    row.isAction = YES;
    return row;
}
@end

@interface ZernDetailSection : NSObject
@property (nonatomic, copy) NSString *header;
@property (nonatomic, strong) NSMutableArray<ZernDetailRow *> *rows;
@end

@implementation ZernDetailSection
@end

#pragma mark - Raw text page

@interface ZernRawTextVC : UIViewController
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSString *fileName;
@end

@implementation ZernRawTextVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];
    self.title = self.fileName.length ? self.fileName : NSLocalizedString(@"text_raw_log", nil);

    UITextView *textView = [[UITextView alloc] initWithFrame:CGRectZero];
    textView.translatesAutoresizingMaskIntoConstraints = NO;
    textView.editable = NO;
    textView.alwaysBounceVertical = YES;
    textView.textContainerInset = UIEdgeInsetsMake(12, 12, 24, 12);
    textView.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    textView.text = self.text ?: @"";
    [self.view addSubview:textView];
    [NSLayoutConstraint activateConstraints:@[
        [textView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [textView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [textView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [textView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"square.and.arrow.up"]
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(share)];
}

- (void)share {
    UIActivityViewController *activity = [[UIActivityViewController alloc] initWithActivityItems:@[self.text ?: @""]
                                                                          applicationActivities:nil];
    if (activity.popoverPresentationController) {
        activity.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItem;
    }
    [self presentViewController:activity animated:YES completion:nil];
}

@end

#pragma mark - Detail page

@interface ZernDetailVC () <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray<ZernDetailSection *> *sections;
@property (nonatomic, strong, nullable) ZernParseResult *result;
@property (nonatomic, strong, nullable) ZernCrashReport *crash;
@property (nonatomic, assign) BOOL framesExpanded;
@property (nonatomic, assign) BOOL imagesExpanded;
@property (nonatomic, assign) NSInteger threadSection;
@property (nonatomic, assign) NSInteger imagesSection;

@end

@implementation ZernDetailVC

- (void)viewDidLoad {
    [super viewDidLoad];

    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.title = [self.logItem displayTitle];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.threadSection = -1;
    self.imagesSection = -1;

    UIBarButtonItem *shareItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"square.and.arrow.up"]
                                                                 style:UIBarButtonItemStylePlain
                                                                target:self
                                                                action:@selector(shareLog)];
    __weak typeof(self) weakSelf = self;
    UIAction *rawAction = [UIAction actionWithTitle:NSLocalizedString(@"text_raw_log", nil)
                                              image:[UIImage systemImageNamed:@"doc.plaintext"]
                                         identifier:nil
                                            handler:^(UIAction * _Nonnull action) {
        [weakSelf showRawText];
    }];
    UIAction *reportAction = [UIAction actionWithTitle:NSLocalizedString(@"action_share_report", nil)
                                                 image:[UIImage systemImageNamed:@"doc.text.magnifyingglass"]
                                            identifier:nil
                                               handler:^(UIAction * _Nonnull action) {
        [weakSelf shareReport];
    }];
    UIBarButtonItem *moreItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"ellipsis.circle"]
                                                                 style:UIBarButtonItemStylePlain
                                                                target:nil
                                                                action:nil];
    moreItem.menu = [UIMenu menuWithChildren:@[reportAction, rawAction]];
    self.navigationItem.rightBarButtonItems = @[shareItem, moreItem];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 48.0;
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.tableView.cellLayoutMarginsFollowReadableWidth = NO;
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

    [self buildContent];
}

- (void)buildContent {
    ZernParseResult *result = [[ZernParser sharedParser] parseText:self.rawLogText item:self.logItem];
    ZernCrashReport *crash = [ZernCrashReport reportFromText:self.rawLogText];
    self.result = result;
    self.crash = crash;

    NSMutableArray<ZernDetailSection *> *sections = [NSMutableArray array];

    ZernDetailSection *overview = [[ZernDetailSection alloc] init];
    overview.header = NSLocalizedString(@"detail_section_overview", nil);
    overview.rows = [NSMutableArray array];
    [overview.rows addObject:[ZernDetailRow rowWithTitle:NSLocalizedString(@"detail_row_type", nil)
                                                   value:result.typeName
                                              monospaced:NO]];
    if (self.logItem.procName.length) {
        [overview.rows addObject:[ZernDetailRow rowWithTitle:NSLocalizedString(@"detail_row_process", nil)
                                                       value:self.logItem.procName
                                                  monospaced:NO]];
    }
    if (self.logItem.bundleID.length) {
        [overview.rows addObject:[ZernDetailRow rowWithTitle:@"Bundle ID"
                                                       value:self.logItem.bundleID
                                                  monospaced:NO]];
    }
    if (self.logItem.date) {
        [overview.rows addObject:[ZernDetailRow rowWithTitle:NSLocalizedString(@"detail_row_time", nil)
                                                       value:[ZernFullDateFormatter() stringFromDate:self.logItem.date]
                                                  monospaced:NO]];
    }
    [overview.rows addObject:[ZernDetailRow rowWithTitle:NSLocalizedString(@"detail_row_size", nil)
                                                   value:ZernFileSizeText(self.logItem.fileSize)
                                              monospaced:NO]];
    if (self.logItem.bugType > 0) {
        [overview.rows addObject:[ZernDetailRow rowWithTitle:NSLocalizedString(@"detail_row_bugtype", nil)
                                                       value:[NSString stringWithFormat:@"%ld", (long)self.logItem.bugType]
                                                  monospaced:NO]];
    }
    [sections addObject:overview];

    ZernDetailSection *diag = [[ZernDetailSection alloc] init];
    diag.header = NSLocalizedString(@"detail_section_result", nil);
    diag.rows = [NSMutableArray array];
    if (result.detail.length) {
        [diag.rows addObject:[ZernDetailRow rowWithTitle:NSLocalizedString(@"detail_row_conclusion", nil)
                                                   value:result.detail
                                              monospaced:NO]];
    }
    if (result.tip.length) {
        [diag.rows addObject:[ZernDetailRow rowWithTitle:NSLocalizedString(@"detail_row_suggestion", nil)
                                                   value:result.tip
                                              monospaced:NO]];
    }
    if (result.keywords.count) {
        [diag.rows addObject:[ZernDetailRow rowWithTitle:NSLocalizedString(@"detail_row_keywords", nil)
                                                   value:[result.keywords componentsJoinedByString:@" · "]
                                              monospaced:NO]];
    }
    if (diag.rows.count) {
        [sections addObject:diag];
    }

    NSMutableArray<ZernDetailRow *> *exceptionRows = [NSMutableArray array];
    if (crash.exceptionType.length) {
        [exceptionRows addObject:[ZernDetailRow rowWithTitle:NSLocalizedString(@"detail_row_exception", nil)
                                                       value:crash.exceptionType
                                                  monospaced:YES]];
    }
    if (crash.terminationReason.length) {
        [exceptionRows addObject:[ZernDetailRow rowWithTitle:NSLocalizedString(@"detail_row_termination", nil)
                                                       value:crash.terminationReason
                                                  monospaced:YES]];
    }
    if (exceptionRows.count) {
        ZernDetailSection *section = [[ZernDetailSection alloc] init];
        section.header = NSLocalizedString(@"detail_section_exception", nil);
        section.rows = exceptionRows;
        [sections addObject:section];
    }

    if (crash.threadFrames.count) {
        ZernDetailSection *section = [[ZernDetailSection alloc] init];
        section.header = crash.triggeredThread > 0
            ? [NSString stringWithFormat:NSLocalizedString(@"detail_section_thread_fmt", nil),
               (long)crash.triggeredThread, (unsigned long)crash.threadFrames.count]
            : [NSString stringWithFormat:NSLocalizedString(@"detail_section_thread_all", nil),
               (unsigned long)crash.threadFrames.count];
        section.rows = [NSMutableArray array];

        NSUInteger limit = self.framesExpanded ? crash.threadFrames.count
                                               : MIN(ZernFramesCollapsed, crash.threadFrames.count);
        for (NSUInteger i = 0; i < limit; i++) {
            NSArray<NSString *> *frames = crash.threadFrames[i];
            [section.rows addObject:[ZernDetailRow rowWithTitle:[NSString stringWithFormat:@"%lu", (unsigned long)(i + 1)]
                                                          value:[frames componentsJoinedByString:@"\n"]
                                                     monospaced:YES]];
        }
        if (crash.threadFrames.count > ZernFramesCollapsed) {
            [section.rows addObject:[ZernDetailRow actionRowWithTitle:self.framesExpanded
                                                                      ? NSLocalizedString(@"detail_show_less", nil)
                                                                      : [NSString stringWithFormat:NSLocalizedString(@"detail_show_all_frames", nil),
                                                                         (unsigned long)crash.threadFrames.count]]];
        }
        self.threadSection = (NSInteger)sections.count;
        [sections addObject:section];
    }

    if (crash.imageLines.count) {
        ZernDetailSection *section = [[ZernDetailSection alloc] init];
        section.header = [NSString stringWithFormat:NSLocalizedString(@"detail_section_images_fmt", nil),
                          (unsigned long)crash.imageLines.count];
        section.rows = [NSMutableArray array];
        NSUInteger limit = self.imagesExpanded ? crash.imageLines.count
                                               : MIN(ZernImagesCollapsed, crash.imageLines.count);
        for (NSUInteger i = 0; i < limit; i++) {
            [section.rows addObject:[ZernDetailRow rowWithTitle:@""
                                                          value:crash.imageLines[i]
                                                     monospaced:YES]];
        }
        if (crash.imageLines.count > ZernImagesCollapsed) {
            [section.rows addObject:[ZernDetailRow actionRowWithTitle:self.imagesExpanded
                                                                      ? NSLocalizedString(@"detail_show_less", nil)
                                                                      : [NSString stringWithFormat:NSLocalizedString(@"detail_show_images", nil),
                                                                         (unsigned long)crash.imageLines.count]]];
        }
        self.imagesSection = (NSInteger)sections.count;
        [sections addObject:section];
    }

    self.sections = sections;
    [self.tableView reloadData];
}

#pragma mark - Actions

- (void)shareLog {
    NSURL *url = [NSURL fileURLWithPath:self.logItem.filePath];
    NSArray *items = url ? @[url] : @[self.rawLogText ?: @""];
    UIActivityViewController *activity = [[UIActivityViewController alloc] initWithActivityItems:items
                                                                          applicationActivities:nil];
    if (activity.popoverPresentationController) {
        activity.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItems.firstObject;
    }
    [self presentViewController:activity animated:YES completion:nil];
}

- (NSString *)reportText {
    ZernParseResult *result = self.result;
    ZernCrashReport *crash = self.crash;

    NSMutableString *text = [NSMutableString string];
    [text appendFormat:@"Zern %@\n", NSLocalizedString(@"action_share_report", nil)];
    [text appendFormat:@"%@: %@\n", NSLocalizedString(@"detail_row_type", nil), result.typeName ?: @"-"];
    [text appendFormat:@"%@: %@\n", NSLocalizedString(@"detail_row_process", nil), self.logItem.procName ?: @"-"];
    if (self.logItem.bundleID.length) {
        [text appendFormat:@"Bundle ID: %@\n", self.logItem.bundleID];
    }
    if (self.logItem.date) {
        [text appendFormat:@"%@: %@\n", NSLocalizedString(@"detail_row_time", nil),
         [ZernFullDateFormatter() stringFromDate:self.logItem.date]];
    }
    [text appendFormat:@"%@: %@\n", NSLocalizedString(@"detail_row_size", nil), ZernFileSizeText(self.logItem.fileSize)];
    if (result.detail.length) {
        [text appendFormat:@"\n%@:\n%@\n", NSLocalizedString(@"detail_row_conclusion", nil), result.detail];
    }
    if (result.tip.length) {
        [text appendFormat:@"\n%@:\n%@\n", NSLocalizedString(@"detail_row_suggestion", nil), result.tip];
    }
    if (result.keywords.count) {
        [text appendFormat:@"\n%@: %@\n", NSLocalizedString(@"detail_row_keywords", nil),
         [result.keywords componentsJoinedByString:@", "]];
    }
    if (crash.exceptionType.length) {
        [text appendFormat:@"\n%@: %@\n", NSLocalizedString(@"detail_row_exception", nil), crash.exceptionType];
    }
    if (crash.terminationReason.length) {
        [text appendFormat:@"%@: %@\n", NSLocalizedString(@"detail_row_termination", nil), crash.terminationReason];
    }
    if (crash.threadFrames.count) {
        [text appendFormat:@"\n%@ %lu\n", NSLocalizedString(@"detail_section_thread_all", nil),
         (unsigned long)crash.threadFrames.count];
        NSUInteger limit = MIN((NSUInteger)20, crash.threadFrames.count);
        for (NSUInteger i = 0; i < limit; i++) {
            [text appendFormat:@"#%lu  %@\n", (unsigned long)(i + 1),
             [crash.threadFrames[i] componentsJoinedByString:@" | "]];
        }
    }
    return text;
}

- (void)shareReport {
    UIActivityViewController *activity = [[UIActivityViewController alloc] initWithActivityItems:@[[self reportText]]
                                                                          applicationActivities:nil];
    if (activity.popoverPresentationController) {
        activity.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItems.firstObject;
    }
    [self presentViewController:activity animated:YES completion:nil];
}

- (void)showRawText {
    ZernRawTextVC *vc = [[ZernRawTextVC alloc] init];
    vc.text = self.rawLogText;
    vc.fileName = self.logItem.fileName;
    vc.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:vc animated:YES];
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return (NSInteger)self.sections.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.sections[section].rows.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return self.sections[section].header;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    ZernDetailRow *row = self.sections[indexPath.section].rows[indexPath.row];

    if (row.isAction) {
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:ZernActionCellID];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:ZernActionCellID];
        }
        cell.textLabel.text = row.title;
        cell.textLabel.textColor = tableView.tintColor;
        cell.textLabel.textAlignment = NSTextAlignmentCenter;
        cell.textLabel.numberOfLines = 0;
        cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        return cell;
    }

    if (row.monospaced) {
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:ZernBlockCellID];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:ZernBlockCellID];
        }
        cell.textLabel.text = row.title.length ? row.title : nil;
        cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
        cell.textLabel.textColor = [UIColor secondaryLabelColor];
        cell.textLabel.numberOfLines = 1;
        cell.detailTextLabel.text = row.value;
        cell.detailTextLabel.numberOfLines = 0;
        cell.detailTextLabel.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
        cell.detailTextLabel.textColor = [UIColor labelColor];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }

    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:ZernKeyValueCellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:ZernKeyValueCellID];
    }
    cell.textLabel.text = row.title;
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    cell.textLabel.textColor = [UIColor secondaryLabelColor];
    cell.textLabel.numberOfLines = 1;
    cell.detailTextLabel.text = row.value;
    cell.detailTextLabel.numberOfLines = 0;
    cell.detailTextLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.detailTextLabel.textColor = [UIColor labelColor];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    ZernDetailRow *row = self.sections[indexPath.section].rows[indexPath.row];

    if (row.isAction) {
        if ((NSInteger)indexPath.section == self.imagesSection) {
            self.imagesExpanded = !self.imagesExpanded;
        } else if ((NSInteger)indexPath.section == self.threadSection) {
            self.framesExpanded = !self.framesExpanded;
        }
        [self buildContent];
        return;
    }
    if (row.value.length == 0) {
        return;
    }
    [UIPasteboard generalPasteboard].string = row.value;
}

- (UIContextMenuConfiguration *)tableView:(UITableView *)tableView
contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath
                                    point:(CGPoint)point {
    ZernDetailRow *row = self.sections[indexPath.section].rows[indexPath.row];
    if (row.isAction || row.value.length == 0) {
        return nil;
    }
    return [UIContextMenuConfiguration configurationWithIdentifier:nil
                                                   previewProvider:nil
                                                    actionProvider:^UIMenu * _Nullable(NSArray<UIMenuElement *> * _Nonnull suggestedActions) {
        UIAction *copy = [UIAction actionWithTitle:NSLocalizedString(@"text_copy", nil)
                                            image:[UIImage systemImageNamed:@"doc.on.doc"]
                                       identifier:nil
                                          handler:^(UIAction * _Nonnull action) {
            [UIPasteboard generalPasteboard].string = row.value;
        }];
        return [UIMenu menuWithChildren:@[copy]];
    }];
}

@end
