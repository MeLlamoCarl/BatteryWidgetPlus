#import "ABIDevices.h"
#import "ABPowerSources.h"
#import "ABLog.h"
#import "ABPrefs.h"

static NSString *const kDataPath = @"/var/mobile/Library/Caches/com.mellamocarl.batterywidgetplus.idevices.json";
static NSString *const kPairedPath = @"/var/mobile/Library/Caches/com.mellamocarl.batterywidgetplus/paired.plist";
static const NSTimeInterval kPollInterval = 60;
static const NSTimeInterval kMaxDataAge = 600;

@implementation ABIDevices {
    NSTimer *_timer;
    NSDate *_lastModified;
    NSSet<NSString *> *_recentNames;
}

+ (instancetype)shared {
    static ABIDevices *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [self new]; });
    return shared;
}

- (void)start {
    _recentNames = [NSSet set];
    _timer = [NSTimer scheduledTimerWithTimeInterval:kPollInterval target:self selector:@selector(poll) userInfo:nil repeats:YES];
    [self poll];
}

- (BOOL)hasRecentDeviceNamed:(NSString *)name {
    if (!name) return NO;
    if ([_recentNames containsObject:name]) return YES;
    // A paired iPhone is always shown through Wi-Fi, even if a reading fails for a while:
    // never let its Bluetooth reading in, or it would show up twice.
    if (!ABPrefEnabled(@"WifiEnabled")) return NO;
    NSDictionary *paired = [NSDictionary dictionaryWithContentsOfFile:kPairedPath];
    for (NSDictionary *device in paired.allValues) {
        if ([device isKindOfClass:[NSDictionary class]] && [device[@"Name"] isEqual:name]) return YES;
    }
    return NO;
}

- (void)poll {
    if (!ABPrefEnabled(@"WifiEnabled")) {
        _recentNames = [NSSet set];
        _hasRecentWatch = NO;
        _lastModified = nil;
        [[ABPowerSources shared] removeWhere:^BOOL(NSString *identifier) { return [identifier hasPrefix:@"idevice-"]; }];
        return;
    }
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:kDataPath error:nil];
    NSDate *modified = attrs.fileModificationDate;
    if (!modified || -[modified timeIntervalSinceNow] > kMaxDataAge) {
        _recentNames = [NSSet set];
        _hasRecentWatch = NO;
        return;
    }
    if ([modified isEqualToDate:_lastModified]) return;
    _lastModified = modified;

    NSString *content = [NSString stringWithContentsOfFile:kDataPath encoding:NSUTF8StringEncoding error:nil];
    NSMutableSet *names = [NSMutableSet set];
    BOOL watch = NO;
    for (NSString *line in [content componentsSeparatedByString:@"\n"]) {
        if (!line.length) continue;
        NSDictionary *d = [NSJSONSerialization JSONObjectWithData:[line dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        if (![d isKindOfClass:[NSDictionary class]]) continue;

        ABBattery *battery = [ABBattery new];
        battery.identifier = [@"idevice-" stringByAppendingString:d[@"udid"]];
        battery.name = d[@"name"];
        if ([d[@"kind"] isEqual:@"watch"]) battery.name = [self watchName:battery.name udid:d[@"udid"]];
        battery.modelNumber = d[@"model"];
        battery.level = [d[@"level"] integerValue];
        battery.charging = [d[@"charging"] boolValue];
        [[ABPowerSources shared] publish:battery];
        [[ABPowerSources shared] removeOthersNamed:battery.name keeping:battery.identifier];
        [names addObject:battery.name];
        if ([d[@"kind"] isEqual:@"watch"]) watch = YES;
    }
    _recentNames = names;
    _hasRecentWatch = watch;
    // A direct watch reading replaces the one relayed by AirBattery, even if the names differ.
    if (watch) [[ABPowerSources shared] removeWhere:^BOOL(NSString *identifier) { return [identifier hasPrefix:@"ncwatch-"]; }];
}

// The iPhone sometimes returns a watch's battery without its name ("Apple Watch" then).
// Remember the last real name (ours or AirBattery's) and use it instead.
static NSString *const kWatchNamesKey = @"BWPWatchNames";
static NSString *const kFallbackWatchName = @"Apple Watch";

- (void)rememberWatchName:(NSString *)name udid:(NSString *)udid {
    if (![name isKindOfClass:[NSString class]] || !name.length || [name isEqual:kFallbackWatchName]) return;
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *names = [[defaults dictionaryForKey:kWatchNamesKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    if ([udid isKindOfClass:[NSString class]] && udid.length) names[udid] = name;
    names[@"last"] = name;
    [defaults setObject:names forKey:kWatchNamesKey];
}

- (NSString *)watchName:(NSString *)name udid:(NSString *)udid {
    if (name.length && ![name isEqual:kFallbackWatchName]) {
        [self rememberWatchName:name udid:udid];
        return name;
    }
    NSDictionary *names = [[NSUserDefaults standardUserDefaults] dictionaryForKey:kWatchNamesKey];
    return names[udid] ?: names[@"last"] ?: kFallbackWatchName;
}

@end
