#import <Foundation/Foundation.h>

// Reads the devices the abidevice service fetches over Wi-Fi (lockdownd) and publishes them.
@interface ABIDevices : NSObject
+ (instancetype)shared;
- (void)start;
- (void)poll;
// YES if there is recent Wi-Fi data for a device with that name (so BLE does not duplicate it).
- (BOOL)hasRecentDeviceNamed:(NSString *)name;
- (void)rememberWatchName:(NSString *)name udid:(NSString *)udid;
// YES while the last idevice reading included an Apple Watch.
@property (nonatomic, readonly) BOOL hasRecentWatch;
@end
