#import <Foundation/Foundation.h>

// Receives the Mac's own battery from AirBattery for macOS through its Nearcast
// feature (Multipeer Connectivity, service "airbattery-nc"), using the user's Group ID.
@interface ABNearcast : NSObject
+ (instancetype)shared;
// Starts, stops or restarts according to the current settings.
- (void)applySettings;
@end
