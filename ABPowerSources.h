#import <Foundation/Foundation.h>

// A battery to show in the widget. Several parts (left, right, case)
// share a groupID so iOS groups them as one device.
@interface ABBattery : NSObject
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *groupID;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *part;      // @"Left", @"Right", @"Case" or nil
@property (nonatomic, copy) NSString *category;  // IOPS Accessory Category
@property (nonatomic, copy) NSString *modelNumber;
@property (nonatomic) NSInteger productID;       // 0 if unknown
@property (nonatomic) NSInteger level;           // 0-100
@property (nonatomic) BOOL charging;
@end

@interface ABPowerSources : NSObject
+ (instancetype)shared;
- (void)publish:(ABBattery *)battery;
- (void)removeStaleOlderThan:(NSTimeInterval)age;
// Removes other entries with that name (e.g. the BLE reading once the Wi-Fi one arrives).
- (void)removeOthersNamed:(NSString *)name keeping:(NSString *)identifier;
// Removes the entries whose identifier passes the test (when a source is turned off).
- (void)removeWhere:(BOOL (^)(NSString *identifier))test;
- (BOOL)hasNativeDeviceMatchingProductID:(NSInteger)productID;
@end
