// BatteryWidget+ panel in Settings: sources, pairing an iPhone by cable and
// paired devices. Settings runs as mobile: commands that need root
// (pair, unpair) are dropped into the queue served by the abidevice service.

#import <UIKit/UIKit.h>
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>

static NSString *const kDomain = @"com.mellamocarl.batterywidgetplus";
static NSString *const kPrefsChanged = @"com.mellamocarl.batterywidgetplus/prefs";
static NSString *const kStateDir = @"/var/mobile/Library/Caches/com.mellamocarl.batterywidgetplus";

@interface BWPRootListController : PSListController
@end

@implementation BWPRootListController {
    NSTimer *_timer;
    NSDate *_statusDate;
    NSDictionary *_status;
    BOOL _busy;
}

- (NSString *)statusPath { return [kStateDir stringByAppendingPathComponent:@"status.plist"]; }

- (PSSpecifier *)switchNamed:(NSString *)name key:(NSString *)key {
    return [self switchNamed:name key:key default:YES];
}

- (PSSpecifier *)switchNamed:(NSString *)name key:(NSString *)key default:(BOOL)defaultValue {
    PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:name target:self
        set:@selector(setPreferenceValue:specifier:) get:@selector(readPreferenceValue:)
        detail:nil cell:PSSwitchCell edit:nil];
    [s setProperty:key forKey:@"key"];
    [s setProperty:kDomain forKey:@"defaults"];
    [s setProperty:@(defaultValue) forKey:@"default"];
    [s setProperty:kPrefsChanged forKey:@"PostNotification"];
    return s;
}

- (PSSpecifier *)groupNamed:(NSString *)name footer:(NSString *)footer {
    PSSpecifier *g = [PSSpecifier groupSpecifierWithName:name];
    if (footer) [g setProperty:footer forKey:@"footerText"];
    return g;
}

- (PSSpecifier *)buttonNamed:(NSString *)name action:(SEL)action {
    PSSpecifier *b = [PSSpecifier preferenceSpecifierNamed:name target:self set:nil get:nil detail:nil cell:PSButtonCell edit:nil];
    b.buttonAction = action;
    return b;
}

// Message of the last command, if it's recent and belongs to that operation.
- (NSString *)messageForOperation:(NSString *)operation {
    NSString *message = _status[@"Message"];
    BOOL recent = _statusDate && -[_statusDate timeIntervalSinceNow] < 300;
    if (recent && message.length && ![_status[@"State"] isEqualToString:@"idle"] && [_status[@"Operation"] isEqualToString:operation]) return message;
    return nil;
}

- (BOOL)busyWith:(NSString *)operation {
    return _busy && [_status[@"Operation"] isEqualToString:operation];
}

- (NSString *)pairingFooter {
    NSString *message = [self messageForOperation:@"pair"];
    if (message && [self busyWith:@"pair"]) return [message stringByAppendingString:@"\n\nPairing can take a couple of minutes. Keep the device connected until it finishes."];
    if (message) return message;
    return @"Connect the other iPhone or iPad with a cable and tap the button. On that device, tap “Trust” and enter its passcode. You only need to do this once: after that it's read over Wi‑Fi, along with its Apple Watch, while both are on the same network.";
}

- (NSArray *)specifiers {
    if (!_specifiers) {
        NSMutableArray *specs = [NSMutableArray array];

        [specs addObject:[self groupNamed:@"Sources" footer:@"AirPods, Beats and nearby Bluetooth accessories."]];
        [specs addObject:[self switchNamed:@"Bluetooth" key:@"BluetoothEnabled"]];

        [specs addObject:[self groupNamed:@"Mac (AirBattery)" footer:@"Shows your Mac's battery using AirBattery for macOS. On the Mac, open AirBattery Settings, turn on Nearcast and paste its Group ID here. Both devices must be on the same network."]];
        [specs addObject:[self switchNamed:@"Mac Battery" key:@"MacEnabled"]];
        PSSpecifier *groupID = [PSSpecifier preferenceSpecifierNamed:@"Group ID" target:self
            set:@selector(setPreferenceValue:specifier:) get:@selector(readPreferenceValue:)
            detail:nil cell:PSEditTextCell edit:nil];
        [groupID setProperty:@"NearcastGroupID" forKey:@"key"];
        [groupID setProperty:kDomain forKey:@"defaults"];
        [groupID setProperty:kPrefsChanged forKey:@"PostNotification"];
        [groupID setProperty:@"nc-…" forKey:@"placeholder"];
        [groupID setProperty:@YES forKey:@"noAutoCorrect"];
        [specs addObject:groupID];

        // Optional: read other iPhones, iPads and their Apple Watches over Wi-Fi. Turning it on
        // shows the pairing options.
        BOOL wifi = [[self readPreferenceValue:[self switchNamed:@"" key:@"WifiEnabled" default:NO]] boolValue];
        [specs addObject:[self groupNamed:@"Other Devices" footer:(wifi ? nil
            : @"Show the battery of another iPhone or iPad, and of its Apple Watch, over Wi‑Fi. It needs to be paired once with a cable.")]];
        [specs addObject:[self switchNamed:@"Other Devices over Wi‑Fi" key:@"WifiEnabled" default:NO]];

        if (wifi) {
            [specs addObject:[self groupNamed:@"Pair a Device" footer:[self pairingFooter]]];
            PSSpecifier *pair = [self buttonNamed:([self busyWith:@"pair"] ? @"Pairing…" : @"Pair by Cable") action:@selector(pair)];
            [pair setProperty:@(!_busy) forKey:@"enabled"];
            [specs addObject:pair];

            NSArray *paired = _status[@"Paired"];
            [specs addObject:[self groupNamed:@"Paired Devices" footer:([self messageForOperation:@"unpair"] ?: (paired.count ? @"Tap a device to unpair it." : @"None yet."))]];
            for (NSDictionary *device in paired) {
                // Like Settings > Bluetooth: name on the left, state on the right.
                PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:device[@"Name"] target:self set:nil
                    get:@selector(deviceState:) detail:nil cell:PSTitleValueCell edit:nil];
                [s setProperty:device[@"Online"] forKey:@"online"];
                [s setProperty:@(!_busy) forKey:@"enabled"];
                [s setProperty:device[@"UDID"] forKey:@"udid"];
                [s setProperty:device[@"Name"] forKey:@"deviceName"];
                [specs addObject:s];
            }

        }

        [specs addObject:[self groupNamed:@"Contact" footer:@"BatteryWidget+ by MeLlamoCarl. Licensed under AGPL‑3.0."]];
        PSSpecifier *x = [self buttonNamed:@"X (@mellamocarl69)" action:@selector(openLink:)];
        [x setProperty:@"https://x.com/mellamocarl69" forKey:@"url"];
        [specs addObject:x];
        PSSpecifier *github = [self buttonNamed:@"GitHub (MeLlamoCarl)" action:@selector(openLink:)];
        [github setProperty:@"https://github.com/MeLlamoCarl" forKey:@"url"];
        [specs addObject:github];
        _specifiers = specs;
    }
    return _specifiers;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self send:@"status"];
    [self loadStatus];
    _timer = [NSTimer scheduledTimerWithTimeInterval:1 target:self selector:@selector(loadStatus) userInfo:nil repeats:YES];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [_timer invalidate];
    _timer = nil;
}

- (void)openLink:(PSSpecifier *)specifier {
    NSURL *url = [NSURL URLWithString:[specifier propertyForKey:@"url"]];
    [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
}

- (void)loadStatus {
    NSDate *modified = [[NSFileManager defaultManager] attributesOfItemAtPath:[self statusPath] error:nil].fileModificationDate;
    if (!modified || [modified isEqualToDate:_statusDate]) return;
    _statusDate = modified;
    _status = [NSDictionary dictionaryWithContentsOfFile:[self statusPath]];
    NSString *state = _status[@"State"];
    _busy = [state isEqualToString:@"working"] || [state isEqualToString:@"waiting"];
    [self reloadSpecifiers];
}

- (void)send:(NSString *)command {
    NSString *queue = [kStateDir stringByAppendingPathComponent:@"queue"];
    NSString *path = [queue stringByAppendingPathComponent:[NSUUID UUID].UUIDString];
    NSError *error = nil;
    if (![command writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:&error]) {
        [self alert:@"Couldn’t Send the Command" message:@"Reinstall BatteryWidget+ and try again."];
    }
}

- (void)alert:(NSString *)title message:(NSString *)message {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)pair {
    if (_busy) return;
    _busy = YES;
    _status = @{@"State": @"working", @"Operation": @"pair", @"Message": @"Sending the command…", @"Paired": _status[@"Paired"] ?: @[]};
    _statusDate = [NSDate date];
    [self reloadSpecifiers];
    [self send:@"pair"];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    [super setPreferenceValue:value specifier:specifier];
    if ([[specifier propertyForKey:@"key"] isEqualToString:@"WifiEnabled"]) [self reloadSpecifiers];
}

- (NSString *)deviceState:(PSSpecifier *)specifier {
    return [[specifier propertyForKey:@"online"] boolValue] ? @"Connected" : @"Not Connected";
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    PSSpecifier *specifier = [self specifierAtIndexPath:indexPath];
    if ([specifier propertyForKey:@"udid"]) {
        [tableView deselectRowAtIndexPath:indexPath animated:YES];
        [self unpair:specifier];
        return;
    }
    [super tableView:tableView didSelectRowAtIndexPath:indexPath];
}

- (void)unpair:(PSSpecifier *)specifier {
    if (_busy) return;
    NSString *udid = [specifier propertyForKey:@"udid"];
    NSString *name = [specifier propertyForKey:@"deviceName"];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"Unpair “%@”?", name]
        message:@"It will stop showing in the widget. To see it again you'll need to pair it by cable again."
        preferredStyle:UIAlertControllerStyleActionSheet];
    [a addAction:[UIAlertAction actionWithTitle:@"Unpair" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        self->_busy = YES;
        self->_status = @{@"State": @"working", @"Operation": @"unpair", @"Message": @"Unpairing…", @"Paired": self->_status[@"Paired"] ?: @[]};
        self->_statusDate = [NSDate date];
        [self reloadSpecifiers];
        [self send:[@"unpair " stringByAppendingString:udid]];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    UITableViewCell *cell = [specifier propertyForKey:@"cellObject"];
    a.popoverPresentationController.sourceView = cell ?: self.view;
    a.popoverPresentationController.sourceRect = cell ? cell.bounds : CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
    [self presentViewController:a animated:YES completion:nil];
}

@end
