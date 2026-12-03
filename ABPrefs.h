#import <Foundation/Foundation.h>

// Panel settings (domain com.mellamocarl.batterywidgetplus). On by default.
static inline BOOL ABPrefEnabled(NSString *key) {
    CFPreferencesAppSynchronize(CFSTR("com.mellamocarl.batterywidgetplus"));
    id value = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, CFSTR("com.mellamocarl.batterywidgetplus")));
    return value ? [value boolValue] : YES;
}
