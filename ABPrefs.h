#import <Foundation/Foundation.h>

// Panel settings (domain com.mellamocarl.batterywidgetplus). Every source is on by default,
// except reading other devices over Wi-Fi, which needs pairing and is optional.
static inline BOOL ABPrefEnabled(NSString *key) {
    CFPreferencesAppSynchronize(CFSTR("com.mellamocarl.batterywidgetplus"));
    id value = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, CFSTR("com.mellamocarl.batterywidgetplus")));
    return value ? [value boolValue] : ![key isEqualToString:@"WifiEnabled"];
}
