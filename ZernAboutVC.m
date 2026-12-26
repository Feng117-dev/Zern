#import "ZernAboutVC.h"
#import "ZernCommon.h"
#import "ZernFeedbackVC.h"

@interface ZernAboutVC () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@end

@implementation ZernAboutVC

- (void)viewDidLoad {
    [super viewDidLoad];

    self.title = NSLocalizedString(@"text_tab_about", nil);
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 48.0;
    [self.view addSubview:self.tableView];

    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? NSLocalizedString(@"text_info", nil) : NSLocalizedString(@"text_other", nil);
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return nil;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? 4 : 2;
}

static CGFloat const kAboutAccessoryBox = 22.0;

- (UIView *)accessoryWithSymbol:(NSString *)symbolName
                      pointSize:(CGFloat)pointSize
                         weight:(UIFontWeight)weight {
    UIView *box = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kAboutAccessoryBox, kAboutAccessoryBox)];
    UIImageConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:pointSize weight:weight];
    UIImage *image = [UIImage systemImageNamed:symbolName withConfiguration:config];
    UIImageView *imageView = [[UIImageView alloc] initWithImage:[image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
    imageView.tintColor = [UIColor tertiaryLabelColor];
    imageView.contentMode = UIViewContentModeCenter;
    imageView.frame = box.bounds;
    imageView.clipsToBounds = NO;
    [box addSubview:imageView];
    return box;
}

- (UIView *)paperAccessory {
    return [self accessoryWithSymbol:@"doc.text" pointSize:21.0 weight:UIImageSymbolWeightRegular];
}

- (UIView *)pencilAccessory {
    return [self accessoryWithSymbol:@"pencil" pointSize:21.0 weight:UIImageSymbolWeightRegular];
}

- (UIView *)grayArrowAccessory {
    return [self accessoryWithSymbol:@"chevron.right" pointSize:21.0 weight:UIImageSymbolWeightSemibold];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"about"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"about"];
    }
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.accessoryView = nil;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    cell.textLabel.textColor = [UIColor labelColor];

    if (indexPath.section == 0) {
        NSArray<NSString *> *titles = @[
            NSLocalizedString(@"text_author", nil),
            NSLocalizedString(@"text_version", nil),
            NSLocalizedString(@"text_support_ios", nil),
            NSLocalizedString(@"text_feature_intro", nil)
        ];
        NSArray<NSString *> *values = @[@"Feng", @"2.0", @"iOS 15.0+", @""];
        cell.textLabel.text = titles[indexPath.row];
        cell.detailTextLabel.text = values[indexPath.row];
        if (indexPath.row == 3) {
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.accessoryView = [self paperAccessory];
        }
        if (indexPath.row == 0) {
            cell.detailTextLabel.textColor = [UIColor systemBlueColor];
        }
    } else {
        BOOL isGithub = (indexPath.row == 0);
        cell.textLabel.text = isGithub ? NSLocalizedString(@"text_github", nil) : NSLocalizedString(@"text_feedback", nil);
        cell.detailTextLabel.text = @"";
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.accessoryView = isGithub ? [self grayArrowAccessory] : [self pencilAccessory];
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];

    if (indexPath.section == 0) {
        if (indexPath.row == 3) {
            [self showFeatureIntro];
        }
        return;
    }
    if (indexPath.row == 0) {
        NSURL *url = [NSURL URLWithString:@"https://github.com/Feng117-dev/Zern"];
        if (url) {
            [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
        }
    } else {
        [self presentFeedbackPanel];
    }
}

- (void)showFeatureIntro {
    NSString *message = NSLocalizedString(@"text_feature_content", nil);
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"text_feature_intro", nil)
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"text_ok", nil) style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)presentFeedbackPanel {
    ZernFeedbackVC *vc = [[ZernFeedbackVC alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    if (@available(iOS 15.0, *)) {
        UISheetPresentationController *sheet = nav.sheetPresentationController;
        sheet.detents = @[[UISheetPresentationControllerDetent mediumDetent],
                          [UISheetPresentationControllerDetent largeDetent]];
        sheet.prefersGrabberVisible = YES;
    }
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)showFeedback {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"text_feedback_title", nil)
                                                                   message:NSLocalizedString(@"feedback_message", nil)
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"text_ok", nil) style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
