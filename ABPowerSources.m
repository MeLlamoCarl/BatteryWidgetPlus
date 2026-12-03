#import "ABPowerSources.h"
#import "ABLog.h"

typedef int IOReturn;
typedef void *IOPSPowerSourceID;
IOReturn IOPSCreatePowerSource(IOPSPowerSourceID *outPS);
IOReturn IOPSSetPowerSourceDetails(IOPSPowerSourceID whichPS, CFDictionaryRef details);
IOReturn IOPSReleasePowerSource(IOPSPowerSourceID whichPS);

static NSString *const kIdentifierPrefix = @"airbattery-";
static const NSInteger kAppleBluetoothVendorID = 0x004C;

@interface BCBatteryDevice : NSObject
- (NSString *)accessoryIdentifier;
- (NSInteger)productIdentifier;
- (BOOL)isInternal;
- (BOOL)isConnected;
@end

@interface BCBatteryDeviceController : NSObject
- (NSArray<BCBatteryDevice *> *)connectedDevices;
@end

@implementation ABBattery
@end

@interface ABPublished : NSObject
@property (nonatomic) IOPSPowerSourceID ps;
@property (nonatomic, copy) NSDictionary *details;
@property (nonatomic, strong) NSDate *updated;
@end

@implementation ABPublished
@end

@implementation ABPowerSources {
    NSMutableDictionary<NSString *, ABPublished *> *_published;
    BCBatteryDeviceController *_deviceController;
}

+ (instancetype)shared {
    static ABPowerSources *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [self new]; });
    return shared;
}

- (instancetype)init {
    if ((self = [super init])) {
        _published = [NSMutableDictionary dictionary];
        Class controllerClass = NSClassFromString(@"BCBatteryDeviceController");
        if (controllerClass) _deviceController = [controllerClass new];
    }
    return self;
}

- (NSDictionary *)detailsFor:(ABBattery *)b {
    NSMutableDictionary *d = [@{
        @"Name": b.name,
        @"Type": @"Accessory Source",
        @"Transport Type": @"Bluetooth LE",
        @"Accessory Identifier": [kIdentifierPrefix stringByAppendingString:b.identifier],
        @"Group Identifier": [kIdentifierPrefix stringByAppendingString:b.groupID ?: b.identifier],
        @"Power Source State": b.charging ? @"AC Power" : @"Battery Power",
        @"Is Present": @YES,
        @"Is Charging": @(b.charging),
        @"Current Capacity": @(MAX(0, MIN(100, b.level))),
        @"Max Capacity": @100,
    } mutableCopy];
    if (b.part) d[@"Part Identifier"] = b.part;
    if (b.category) d[@"Accessory Category"] = b.category;
    if (b.modelNumber) d[@"Model Number"] = b.modelNumber;
    if (b.productID) {
        d[@"Vendor ID"] = @(kAppleBluetoothVendorID);
        d[@"Product ID"] = @(b.productID);
    }
    return d;
}

- (void)publish:(ABBattery *)battery {
    NSDictionary *details = [self detailsFor:battery];
    ABPublished *entry = _published[battery.identifier];
    if (!entry) {
        IOPSPowerSourceID ps = NULL;
        IOReturn r = IOPSCreatePowerSource(&ps);
        if (r != 0 || !ps) {
            ABLog(@"IOPSCreatePowerSource failed (0x%x) for %@", r, battery.name);
            return;
        }
        entry = [ABPublished new];
        entry.ps = ps;
        _published[battery.identifier] = entry;
        ABLog(@"new: %@ %@ %ld%%%@ model=%@", battery.name, battery.part ?: @"", (long)battery.level, battery.charging ? @" ⚡" : @"", battery.modelNumber);
    }
    entry.updated = [NSDate date];
    if ([entry.details isEqualToDictionary:details]) return;
    IOReturn r = IOPSSetPowerSourceDetails(entry.ps, (__bridge CFDictionaryRef)details);
    if (r != 0) ABLog(@"IOPSSetPowerSourceDetails failed (0x%x) for %@", r, battery.name);
    entry.details = details;
}

- (void)removeStaleOlderThan:(NSTimeInterval)age {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:-age];
    for (NSString *key in _published.allKeys) {
        ABPublished *entry = _published[key];
        if ([entry.updated compare:limit] == NSOrderedAscending) {
            ABLog(@"no signal, removing: %@", entry.details[@"Name"]);
            IOPSReleasePowerSource(entry.ps);
            [_published removeObjectForKey:key];
        }
    }
}

- (void)removeOthersNamed:(NSString *)name keeping:(NSString *)identifier {
    for (NSString *key in _published.allKeys) {
        if ([key isEqualToString:identifier]) continue;
        ABPublished *entry = _published[key];
        if (![entry.details[@"Name"] isEqualToString:name]) continue;
        ABLog(@"duplicate, removing: %@ (%@)", name, key);
        IOPSReleasePowerSource(entry.ps);
        [_published removeObjectForKey:key];
    }
}

- (void)removeWhere:(BOOL (^)(NSString *identifier))test {
    for (NSString *key in _published.allKeys) {
        if (!test(key)) continue;
        ABLog(@"source turned off, removing: %@", _published[key].details[@"Name"]);
        IOPSReleasePowerSource(_published[key].ps);
        [_published removeObjectForKey:key];
    }
}

// If iOS already shows that model natively (AirPods connected to this iPad),
// don't duplicate it.
- (BOOL)hasNativeDeviceMatchingProductID:(NSInteger)productID {
    for (BCBatteryDevice *device in [_deviceController connectedDevices]) {
        if ([device isInternal]) continue;
        if ([[device accessoryIdentifier] hasPrefix:kIdentifierPrefix]) continue;
        if ([device productIdentifier] == productID) return YES;
    }
    return NO;
}

@end
