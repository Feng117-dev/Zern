#import "ZernFeedbackVC.h"
#import "ZernCommon.h"
#import "ZernParser.h"
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <sys/utsname.h>

static NSString * const ZernFBCellID = @"ZernFBCell";

typedef NS_ENUM(NSInteger, ZernFBSection) {
    ZernFBSectionType = 0,
    ZernFBSectionBody,
    ZernFBSectionContact,
    ZernFBSectionAttach,
    ZernFBSectionAction
};

@interface ZernFeedbackVC () <UITableViewDataSource, UITableViewDelegate,
                              PHPickerViewControllerDelegate,
                              UIDocumentPickerDelegate,
                              UITextViewDelegate,
                              UITextFieldDelegate>

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UITextView *bodyTextView;
@property (nonatomic, strong) UILabel *placeholderLabel;
@property (nonatomic, strong) UITextField *contactField;
@property (nonatomic, strong) NSMutableArray<NSURL *> *attachments;
@property (nonatomic, assign) NSInteger typeIndex;
@property (nonatomic, assign) BOOL includeDiagnostics;
@property (nonatomic, assign) BOOL includeLastLog;

@end

@implementation ZernFeedbackVC

- (instancetype)init {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _attachments = [NSMutableArray array];
        _typeIndex = 0;
        _includeDiagnostics = YES;
        _includeLastLog = NO;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.title = NSLocalizedString(@"fb_title", nil);
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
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

#pragma mark - Types

- (NSArray<NSString *> *)typeTitles {
    return @[NSLocalizedString(@"fb_type_issue", nil), NSLocalizedString(@"fb_type_suggestion", nil), NSLocalizedString(@"fb_type_other", nil)];
}

- (void)chooseType {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"fb_section_type", nil)
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSInteger i = 0; i < 3; i++) {
        __weak typeof(self) weakSelf = self;
        UIAlertAction *action = [UIAlertAction actionWithTitle:[self typeTitles][i]
                                                        style:UIAlertActionStyleDefault
                                                      handler:^(UIAlertAction * _Nonnull a) {
            weakSelf.typeIndex = i;
            [weakSelf.tableView reloadSections:[NSIndexSet indexSetWithIndex:ZernFBSectionType]
                              withRowAnimation:UITableViewRowAnimationNone];
        }];
        if (i == self.typeIndex) {
            action.accessibilityTraits = UIAccessibilityTraitSelected;
        }
        [sheet addAction:action];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"text_cancel", nil)
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.sourceView = self.tableView;
        sheet.popoverPresentationController.sourceRect = [self.tableView rectForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:ZernFBSectionType]];
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

#pragma mark - Attachments

- (void)pickImages {
    PHPickerConfiguration *config = [[PHPickerConfiguration alloc] init];
    config.selectionLimit = 5;
    config.filter = [PHPickerFilter imagesFilter];
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (results.count == 0) {
        return;
    }
    __weak typeof(self) weakSelf = self;
    __block NSInteger pending = (NSInteger)results.count;
    for (PHPickerResult *result in results) {
        NSItemProvider *provider = result.itemProvider;
        [provider loadFileRepresentationForTypeIdentifier:@"public.image"
                                        completionHandler:^(NSURL * _Nullable url, NSError * _Nullable error) {
            NSURL *saved = nil;
            if (url) {
                NSString *name = [NSString stringWithFormat:@"feedback-%@.%@",
                                  [[NSUUID UUID] UUIDString],
                                  url.pathExtension.length ? url.pathExtension : @"jpg"];
                NSURL *destination = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:name]];
                [[NSFileManager defaultManager] removeItemAtURL:destination error:nil];
                if ([[NSFileManager defaultManager] copyItemAtURL:url toURL:destination error:nil]) {
                    saved = destination;
                }
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                if (saved) {
                    [weakSelf.attachments addObject:saved];
                }
                pending -= 1;
                if (pending <= 0) {
                    [weakSelf reloadAttachSection];
                }
            });
        }];
    }
}

- (void)pickFiles {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeData]
                                                                                                        asCopy:YES];
    picker.delegate = self;
    picker.allowsMultipleSelection = YES;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (urls.count == 0) {
        return;
    }
    [self.attachments addObjectsFromArray:urls];
    [self reloadAttachSection];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
}

- (void)reloadAttachSection {
    [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:ZernFBSectionAttach]
                  withRowAnimation:UITableViewRowAnimationAutomatic];
}

- (void)removeAttachmentAtRow:(NSInteger)row {
    NSInteger index = row - 4;
    if (index < 0 || index >= (NSInteger)self.attachments.count) {
        return;
    }
    [self.attachments removeObjectAtIndex:index];
    [self reloadAttachSection];
}

#pragma mark - Content assembly

- (NSString *)bodyText {
    return [self.bodyTextView.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

- (NSString *)latestLogPath {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *latest = nil;
    NSDate *latestDate = nil;
    for (NSString *dir in [ZernParser logDirectories]) {
        for (NSString *name in [fm contentsOfDirectoryAtPath:dir error:nil]) {
            if (![name hasSuffix:@".ips"]) {
                continue;
            }
            NSString *path = [dir stringByAppendingPathComponent:name];
            NSDictionary *attrs = [fm attributesOfItemAtPath:path error:nil];
            NSDate *date = attrs[NSFileModificationDate];
            if (!date) {
                continue;
            }
            if (!latestDate || [date compare:latestDate] == NSOrderedDescending) {
                latestDate = date;
                latest = path;
            }
        }
    }
    return latest;
}

- (NSString *)diagnosticsText {
    NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
    NSString *version = info[@"CFBundleShortVersionString"] ?: @"-";
    NSString *build = info[@"CFBundleVersion"] ?: @"-";
    UIDevice *device = [UIDevice currentDevice];

    struct utsname systemInfo;
    uname(&systemInfo);
    NSString *machine = [NSString stringWithUTF8String:systemInfo.machine] ?: @"-";

    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL jb = [fm fileExistsAtPath:@"/var/jb"] || [fm fileExistsAtPath:@"/.installed_trollstore"];

    NSInteger ipsCount = 0;
    for (NSString *dir in [ZernParser logDirectories]) {
        for (NSString *name in [fm contentsOfDirectoryAtPath:dir error:nil]) {
            if ([name hasSuffix:@".ips"]) {
                ipsCount += 1;
            }
        }
    }

    NSMutableString *text = [NSMutableString string];
    [text appendFormat:@"Zern %@ (%@)\n", version, build];
    [text appendFormat:@"%@ %@ (%@)\n", device.systemName, device.systemVersion, machine];
    [text appendFormat:@"%@ %@\n", NSLocalizedString(@"fb_diag_env", nil), jb ? NSLocalizedString(@"fb_diag_env_jb", nil) : NSLocalizedString(@"fb_diag_env_stock", nil)];
    NSString *latest = [self latestLogPath];
    [text appendFormat:@"%@ %ld%@\n", NSLocalizedString(@"fb_diag_ips", nil), (long)ipsCount,
     latest.length ? [NSString stringWithFormat:ZernKnow(@"kn_0001"), NSLocalizedString(@"fb_diag_latest", nil), latest.lastPathComponent] : @""];
    return text;
}

- (NSString *)composedText {
    NSMutableString *text = [NSMutableString string];
    [text appendFormat:ZernKnow(@"kn_0002"), NSLocalizedString(@"fb_section_type", nil), [self typeTitles][self.typeIndex]];
    [text appendFormat:@"\n%@\n", [self bodyText]];
    NSString *contact = [self.contactField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (contact.length) {
        [text appendFormat:ZernKnow(@"kn_0003"), NSLocalizedString(@"fb_section_contact", nil), contact];
    }
    if (self.attachments.count) {
        [text appendFormat:ZernKnow(@"kn_0004"), NSLocalizedString(@"fb_section_attach", nil)];
        for (NSURL *url in self.attachments) {
            [text appendFormat:@"- %@\n", url.lastPathComponent];
        }
    }
    if (self.includeDiagnostics) {
        [text appendFormat:@"\n--- %@ ---\n%@", NSLocalizedString(@"fb_diag_title", nil), [self diagnosticsText]];
    }
    return text;
}

- (NSArray<NSURL *> *)attachmentURLsForSend {
    NSMutableArray<NSURL *> *urls = [NSMutableArray arrayWithArray:self.attachments];
    if (self.includeLastLog) {
        NSString *path = [self latestLogPath];
        if (path.length) {
            urls = urls ?: [NSMutableArray array];
            [urls addObject:[NSURL fileURLWithPath:path]];
        }
    }
    return urls;
}

#pragma mark - Send

- (void)sendToGithub {
    if ([self bodyText].length == 0) {
        [self warnNeedContent];
        return;
    }
    NSString *title = [NSString stringWithFormat:@"[%@] %@", [self typeTitles][self.typeIndex],
                       [[self bodyText] componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]].firstObject ?: @""];
    if (title.length > 80) {
        title = [[title substringToIndex:80] stringByAppendingString:@"…"];
    }
    NSString *body = [self composedText];
    if (body.length > 5000) {
        body = [[body substringToIndex:5000] stringByAppendingString:@"\n…"];
    }

    NSURLComponents *components = [NSURLComponents componentsWithString:@"https://github.com/Feng117-dev/Zern/issues/new"];
    components.queryItems = @[[NSURLQueryItem queryItemWithName:@"title" value:title],
                              [NSURLQueryItem queryItemWithName:@"body" value:body]];

    NSURL *url = components.URL;
    if (!url) {
        [self warnOpenFailed];
        return;
    }
    [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];

    if ([self attachmentURLsForSend].count > 0) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"fb_github_attach_title", nil)
                                                                       message:NSLocalizedString(@"fb_github_attach_msg", nil)
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"text_ok", nil) style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    }
}

- (void)sendToMail {
    if ([self bodyText].length == 0) {
        [self warnNeedContent];
        return;
    }
    NSMutableArray *items = [NSMutableArray arrayWithObject:[self composedText]];
    [items addObjectsFromArray:[self attachmentURLsForSend]];

    UIActivityViewController *activity = [[UIActivityViewController alloc] initWithActivityItems:items
                                                                          applicationActivities:nil];
    if (activity.popoverPresentationController) {
        activity.popoverPresentationController.sourceView = self.tableView;
        activity.popoverPresentationController.sourceRect = [self.tableView rectForRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:ZernFBSectionAction]];
    }
    [self presentViewController:activity animated:YES completion:nil];
}

- (void)warnNeedContent {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"fb_need_content_title", nil)
                                                                   message:NSLocalizedString(@"fb_need_content_msg", nil)
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"text_ok", nil) style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)warnOpenFailed {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"fb_open_failed_title", nil)
                                                                   message:NSLocalizedString(@"fb_open_failed_msg", nil)
                                                            preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"text_copy", nil) style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction * _Nonnull action) {
        [UIPasteboard generalPasteboard].string = [weakSelf composedText];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"text_ok", nil) style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 5;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case ZernFBSectionType:    return NSLocalizedString(@"fb_section_type", nil);
        case ZernFBSectionBody:    return NSLocalizedString(@"fb_section_body", nil);
        case ZernFBSectionContact: return NSLocalizedString(@"fb_section_contact", nil);
        case ZernFBSectionAttach:  return NSLocalizedString(@"fb_section_attach", nil);
        default:                   return nil;
    }
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case ZernFBSectionType:    return 1;
        case ZernFBSectionBody:    return 1;
        case ZernFBSectionContact: return 1;
        case ZernFBSectionAttach:  return 4 + (NSInteger)self.attachments.count;
        default:                   return 3;
    }
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == ZernFBSectionBody) {
        return 170.0;
    }
    return UITableViewAutomaticDimension;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {

    if (indexPath.section == ZernFBSectionAction) {
        static NSString *const actionCellID = @"ZernFBActionCell";
        UITableViewCell *actionCell = [tableView dequeueReusableCellWithIdentifier:actionCellID];
        if (!actionCell) {
            actionCell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:actionCellID];
            actionCell.textLabel.hidden = YES;
            UILabel *label = [[UILabel alloc] init];
            label.tag = 9411;
            label.translatesAutoresizingMaskIntoConstraints = NO;
            label.textAlignment = NSTextAlignmentCenter;
            label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
            [actionCell.contentView addSubview:label];
            [NSLayoutConstraint activateConstraints:@[
                [label.leadingAnchor constraintEqualToAnchor:actionCell.contentView.leadingAnchor constant:16],
                [label.trailingAnchor constraintEqualToAnchor:actionCell.contentView.trailingAnchor constant:-16],
                [label.centerYAnchor constraintEqualToAnchor:actionCell.contentView.centerYAnchor],
                [label.topAnchor constraintGreaterThanOrEqualToAnchor:actionCell.contentView.topAnchor constant:11]
            ]];
        }
        UILabel *label = [actionCell.contentView viewWithTag:9411];
        label.text = indexPath.row == 0 ? NSLocalizedString(@"fb_send_github", nil)
                    : (indexPath.row == 1 ? NSLocalizedString(@"fb_send_mail", nil) : NSLocalizedString(@"text_cancel", nil));
        label.textColor = indexPath.row == 2 ? [UIColor systemRedColor] : [UIColor systemBlueColor];
        actionCell.selectionStyle = UITableViewCellSelectionStyleDefault;
        return actionCell;
    }

    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:ZernFBCellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:ZernFBCellID];
    }
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.accessoryView = nil;
    cell.textLabel.textColor = [UIColor labelColor];
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    cell.detailTextLabel.text = nil;
    cell.textLabel.attributedText = nil;

    if (indexPath.section == ZernFBSectionType) {
        cell.textLabel.text = NSLocalizedString(@"fb_section_type", nil);
        cell.detailTextLabel.text = [self typeTitles][self.typeIndex];
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (indexPath.section == ZernFBSectionBody) {
        if (!self.bodyTextView) {
            UITextView *textView = [[UITextView alloc] init];
            textView.translatesAutoresizingMaskIntoConstraints = NO;
            textView.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
            textView.backgroundColor = [UIColor clearColor];
            textView.textContainerInset = UIEdgeInsetsMake(4, 0, 4, 0);
            textView.delegate = self;
            [cell.contentView addSubview:textView];
            [NSLayoutConstraint activateConstraints:@[
                [textView.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:8],
                [textView.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:14],
                [textView.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-12],
                [textView.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-8]
            ]];

            UILabel *placeholder = [[UILabel alloc] init];
            placeholder.translatesAutoresizingMaskIntoConstraints = NO;
            placeholder.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
            placeholder.textColor = [UIColor placeholderTextColor];
            placeholder.numberOfLines = 0;
            placeholder.text = NSLocalizedString(@"fb_body_placeholder", nil);
            [cell.contentView addSubview:placeholder];
            [NSLayoutConstraint activateConstraints:@[
                [placeholder.topAnchor constraintEqualToAnchor:textView.topAnchor constant:4],
                [placeholder.leadingAnchor constraintEqualToAnchor:textView.leadingAnchor constant:5],
                [placeholder.trailingAnchor constraintEqualToAnchor:textView.trailingAnchor constant:-5]
            ]];
            self.bodyTextView = textView;
            self.placeholderLabel = placeholder;
        }
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (indexPath.section == ZernFBSectionContact) {
        if (!self.contactField) {
            UITextField *field = [[UITextField alloc] init];
            field.translatesAutoresizingMaskIntoConstraints = NO;
            field.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
            field.placeholder = NSLocalizedString(@"fb_contact_placeholder", nil);
            field.keyboardType = UIKeyboardTypeEmailAddress;
            field.autocapitalizationType = UITextAutocapitalizationTypeNone;
            field.autocorrectionType = UITextAutocorrectionTypeNo;
            field.clearButtonMode = UITextFieldViewModeWhileEditing;
            field.delegate = self;
            [cell.contentView addSubview:field];
            [NSLayoutConstraint activateConstraints:@[
                [field.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:18],
                [field.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-18],
                [field.centerYAnchor constraintEqualToAnchor:cell.contentView.centerYAnchor],
                [field.heightAnchor constraintEqualToConstant:44]
            ]];
            self.contactField = field;
            cell.textLabel.text = @"";
        }
    } else if (indexPath.section == ZernFBSectionAttach) {
        NSInteger row = indexPath.row;
        if (row == 0) {
            cell.textLabel.text = NSLocalizedString(@"fb_add_image", nil);
            cell.imageView.image = [UIImage systemImageNamed:@"photo"];
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        } else if (row == 1) {
            cell.textLabel.text = NSLocalizedString(@"fb_add_file", nil);
            cell.imageView.image = [UIImage systemImageNamed:@"doc"];
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        } else if (row == 2) {
            cell.textLabel.text = NSLocalizedString(@"fb_attach_diagnostics", nil);
            cell.imageView.image = [UIImage systemImageNamed:@"info.circle"];
            UISwitch *toggle = [[UISwitch alloc] init];
            toggle.on = self.includeDiagnostics;
            [toggle addTarget:self action:@selector(diagnosticsSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = toggle;
        } else if (row == 3) {
            cell.textLabel.text = NSLocalizedString(@"fb_attach_lastlog", nil);
            cell.imageView.image = [UIImage systemImageNamed:@"exclamationmark.triangle"];
            UISwitch *toggle = [[UISwitch alloc] init];
            toggle.on = self.includeLastLog;
            [toggle addTarget:self action:@selector(lastLogSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = toggle;
        } else {
            NSInteger index = row - 4;
            if (index < (NSInteger)self.attachments.count) {
                NSURL *url = self.attachments[index];
                cell.textLabel.text = url.lastPathComponent;
                cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
                cell.imageView.image = [UIImage systemImageNamed:@"paperclip"];
                UIButton *remove = [UIButton buttonWithType:UIButtonTypeSystem];
                remove.frame = CGRectMake(0, 0, 30, 30);
                [remove setImage:[UIImage systemImageNamed:@"xmark.circle.fill"] forState:UIControlStateNormal];
                remove.tintColor = [UIColor tertiaryLabelColor];
                remove.tag = index;
                [remove addTarget:self action:@selector(removeAttachmentTapped:) forControlEvents:UIControlEventTouchUpInside];
                cell.accessoryView = remove;
            }
        }
    }
    return cell;
}

- (void)diagnosticsSwitchChanged:(UISwitch *)sender {
    self.includeDiagnostics = sender.isOn;
}

- (void)lastLogSwitchChanged:(UISwitch *)sender {
    self.includeLastLog = sender.isOn;
}

- (void)removeAttachmentTapped:(UIButton *)sender {
    NSInteger index = sender.tag;
    if (index < 0 || index >= (NSInteger)self.attachments.count) {
        return;
    }
    [self.attachments removeObjectAtIndex:index];
    [self reloadAttachSection];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];

    if (indexPath.section == ZernFBSectionType) {
        [self chooseType];
        return;
    }
    if (indexPath.section == ZernFBSectionAttach) {
        if (indexPath.row == 0) {
            [self pickImages];
        } else if (indexPath.row == 1) {
            [self pickFiles];
        }
        return;
    }
    if (indexPath.section == ZernFBSectionAction) {
        if (indexPath.row == 0) {
            [self sendToGithub];
        } else if (indexPath.row == 1) {
            [self sendToMail];
        } else {
            [self dismissViewControllerAnimated:YES completion:nil];
        }
    }
}

#pragma mark - Text delegate

- (void)textViewDidChange:(UITextView *)textView {
    self.placeholderLabel.hidden = textView.text.length > 0;
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

@end
