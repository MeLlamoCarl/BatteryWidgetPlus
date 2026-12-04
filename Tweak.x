// BatteryWidget+: brings the devices AirBattery shows on macOS to the iOS Batteries
// widget, reading them over Bluetooth and Wi-Fi from the iPad itself.
//
// SpringBoard: scans and publishes each battery as a power source (IOPS),
// which is where BatteryCenter builds the widget list from.
// Widget extension and renderer (WidgetRenderer): give the right icon to devices BatteryCenter
// can't draw (iPhone, iPad, Mac), based on their model number.

#import <UIKit/UIKit.h>
#import "ABScanner.h"
#import "ABIDevices.h"
#import "ABNearcast.h"
#import "ABLog.h"

@interface BCBatteryDevice : NSObject
- (NSString *)modelNumber;
- (BOOL)isInternal;
@end


static NSString *GlyphForModel(NSString *model) {
    if ([model hasPrefix:@"iPhone"]) return @"iphone";
    if ([model hasPrefix:@"iPad"]) return @"ipad";
    if ([model hasPrefix:@"Watch"]) return @"applewatch";
    // Laptops report "MacBookPro18,3" or, on newer models, "Mac14,2"; desktops have no battery.
    if ([model hasPrefix:@"Mac"]) return @"laptopcomputer";
    if ([model hasPrefix:@"iPod"]) return @"ipodtouch";
    return nil;
}

%group Widget
%hook BCBatteryDevice

- (NSString *)batteryWidgetGlyphName:(BOOL *)arg {
    if (![self isInternal]) {
        NSString *glyph = GlyphForModel([self modelNumber]);
        if (glyph) return glyph;
    }
    return %orig;
}

%end
%end

static ABScanner *gScanner;

// Reading iPhones and their watches over Wi-Fi is only useful on an iPad: an iPhone already
// shows its own Apple Watch in the widget.
static BOOL IsIPad(void) {
    return [UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPad;
}

static void PrefsChanged(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef info) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!gScanner) return;
        if (IsIPad()) [[ABIDevices shared] poll];
        [gScanner scan];
        [[ABNearcast shared] applySettings];
    });
}

%ctor {
    NSString *bundleID = [NSBundle mainBundle].bundleIdentifier;
    if ([bundleID isEqualToString:@"com.apple.springboard"]) {
        ABLog(@"loaded in SpringBoard");
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (IsIPad()) [[ABIDevices shared] start];
            gScanner = [ABScanner new];
            [gScanner start];
            [[ABNearcast shared] applySettings];
        });
        // The Settings panel posts a notification when a switch changes: apply it right away.
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, PrefsChanged,
            CFSTR("com.mellamocarl.batterywidgetplus/prefs"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    } else {
        %init(Widget);
    }
}
