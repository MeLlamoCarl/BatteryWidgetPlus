// Battery reading logic ported from AirBattery (lihaoyun6/AirBattery, AGPL-3.0):
// BLEBattery.swift (AirPods/Beats advertisements and the 180F battery service)
// and Supports.swift (headphone model table).

#import "ABScanner.h"
#import "ABPrefs.h"
#import "ABPowerSources.h"
#import "ABLog.h"
#import "ABIDevices.h"
#import <CoreBluetooth/CoreBluetooth.h>

@interface BluetoothDevice : NSObject
- (NSString *)name;
- (unsigned int)vendorId;
- (unsigned int)productId;
@end

@interface BluetoothManager : NSObject
+ (instancetype)sharedInstance;
- (NSArray<BluetoothDevice *> *)pairedDevices;
@end

static const NSTimeInterval kScanInterval = 60;     // how often to scan
static const NSTimeInterval kScanDuration = 12;     // length of each scan
static const NSTimeInterval kGattRefresh = 120;     // GATT battery re-read interval
static const NSTimeInterval kStaleAfter = 900;      // removed from the widget after 15 min without signal

static NSString *HeadphoneModel(NSInteger productID) {
    switch (productID) {
        case 0x2002: return @"AirPods";
        case 0x200e: return @"AirPods Pro";
        case 0x200a: case 0x201f: return @"AirPods Max";
        case 0x200f: return @"AirPods 2";
        case 0x2013: return @"AirPods 3";
        case 0x201b: case 0x2019: return @"AirPods 4";
        case 0x2014: case 0x2024: return @"AirPods Pro 2";
        case 0x2003: return @"Powerbeats 3";
        case 0x200d: return @"Powerbeats 4";
        case 0x200b: return @"Powerbeats Pro";
        case 0x200c: return @"Beats Solo Pro";
        case 0x2011: return @"Beats Studio Buds";
        case 0x2010: return @"Beats Flex";
        case 0x2005: return @"BeatsX";
        case 0x2006: return @"Beats Solo3";
        case 0x2009: return @"Beats Studio3";
        case 0x2017: return @"Beats Studio Pro";
        case 0x2012: return @"Beats Fit Pro";
        case 0x2016: return @"Beats Studio Buds+";
        default: return nil;
    }
}

// Single-battery headphones (no case).
static BOOL IsSingleBatteryHeadphone(NSInteger productID) {
    return productID == 0x200a || productID == 0x201f || productID == 0x200c ||
           productID == 0x2006 || productID == 0x2009 || productID == 0x2017;
}

// AirBattery's precise level byte: 0xff = no data, bit 7 = charging.
static BOOL DecodePrecise(uint8_t raw, NSInteger *level, BOOL *charging) {
    if (raw == 0xff) return NO;
    BOOL c = (raw & 0x80) != 0;
    NSInteger v = raw & 0x7f;
    if (v > 100) return NO;
    *level = v;
    *charging = c;
    return YES;
}

// Coarse level nibble (0-10 = x10 %, 0xf = no data).
static BOOL DecodeCoarse(uint8_t nibble, NSInteger *level) {
    if (nibble > 10) return NO;
    *level = nibble * 10;
    return YES;
}

@interface ABGattDevice : NSObject
@property (nonatomic, strong) CBPeripheral *peripheral;
@property (nonatomic, copy) NSString *model;
@property (nonatomic) BOOL hasBattery;
@property (nonatomic) BOOL checked;
@property (nonatomic) NSInteger pendingLevel;
@property (nonatomic, strong) NSDate *lastRead;
@end

@implementation ABGattDevice
@end

@interface ABScanner () <CBCentralManagerDelegate, CBPeripheralDelegate>
@end

@implementation ABScanner {
    CBCentralManager *_central;
    NSMutableDictionary<NSUUID *, ABGattDevice *> *_gatt;
    NSTimer *_timer;
    NSDictionary<NSNumber *, NSString *> *_pairedHeadphones;
}

// AirPods/Beats paired with this iPad (productId -> name). Like AirBattery's name filter:
// other people's headphone advertisements are not shown.
- (void)refreshPairedHeadphones {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [[NSBundle bundleWithPath:@"/System/Library/PrivateFrameworks/BluetoothManager.framework"] load];
    });
    NSMutableDictionary *paired = [NSMutableDictionary dictionary];
    for (BluetoothDevice *device in [[NSClassFromString(@"BluetoothManager") sharedInstance] pairedDevices]) {
        if (device.vendorId == 0x4c && HeadphoneModel(device.productId)) paired[@(device.productId)] = device.name;
    }
    _pairedHeadphones = paired;
}

- (void)start {
    _gatt = [NSMutableDictionary dictionary];
    _central = [[CBCentralManager alloc] initWithDelegate:self queue:dispatch_get_main_queue()];
    _timer = [NSTimer scheduledTimerWithTimeInterval:kScanInterval target:self selector:@selector(scan) userInfo:nil repeats:YES];
    ABLog(@"started");
}

- (void)scan {
    [[ABPowerSources shared] removeStaleOlderThan:kStaleAfter];
    if (!ABPrefEnabled(@"BluetoothEnabled")) {
        if (_central.isScanning) [_central stopScan];
        [[ABPowerSources shared] removeWhere:^BOOL(NSString *identifier) { return ![identifier hasPrefix:@"idevice-"]; }];
        return;
    }
    [self refreshPairedHeadphones];
    if (_central.state != CBManagerStatePoweredOn || _central.isScanning) return;
    [_central scanForPeripheralsWithServices:nil options:@{CBCentralManagerScanOptionAllowDuplicatesKey: @YES}];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kScanDuration * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self->_central stopScan];

    });
}

- (void)centralManagerDidUpdateState:(CBCentralManager *)central {
    ABLog(@"Bluetooth estado=%ld", (long)central.state);
    if (central.state == CBManagerStatePoweredOn) [self scan];
}

- (void)centralManager:(CBCentralManager *)central didDiscoverPeripheral:(CBPeripheral *)peripheral advertisementData:(NSDictionary *)ad RSSI:(NSNumber *)rssi {
    NSData *mfg = ad[CBAdvertisementDataManufacturerDataKey];
    const uint8_t *b = mfg.bytes;
    BOOL isApple = mfg.length > 2 && b[0] == 0x4c && b[1] == 0x00;

    if (isApple && mfg.length == 29 && b[2] == 0x07) {
        [self handleAirPodsOpen:mfg];
        return;
    }
    if (isApple && mfg.length == 25 && b[2] == 0x12) {
        [self handleAirPodsClosed:mfg];
        return;
    }

    // Named devices that may expose the 180F battery service
    // (Apple iPhones or BLE accessories that advertise it).
    NSArray *services = ad[CBAdvertisementDataServiceUUIDsKey];
    BOOL advertisesBattery = [services containsObject:[CBUUID UUIDWithString:@"180F"]];
    if (!peripheral.name || !(isApple || advertisesBattery)) return;
    [self considerGatt:peripheral];
}

#pragma mark - AirPods / Beats (BLEBattery.getAirpods)

- (void)handleAirPodsOpen:(NSData *)data {
    const uint8_t *b = data.bytes;
    NSInteger productID = (b[6] << 8) | b[5];
    NSString *model = HeadphoneModel(productID);
    if (!model) return;
    if ([[ABPowerSources shared] hasNativeDeviceMatchingProductID:productID]) return;

    BOOL flip = ((b[7] >> 4) & 0x02) == 0;
    NSInteger left = -1, right = -1, box = -1;
    BOOL leftC = NO, rightC = NO, boxC = NO;
    NSInteger v; BOOL c;
    if (DecodePrecise(b[flip ? 15 : 14], &v, &c)) { left = v; leftC = c; }
    if (DecodePrecise(b[flip ? 14 : 15], &v, &c)) { right = v; rightC = c; }
    if (DecodePrecise(b[16], &v, &c)) { box = v; boxC = c; }

    // If the precise bytes are missing, fall back to the coarse nibbles.
    uint8_t pods = b[8], flags = b[9];
    if (left < 0 && DecodeCoarse(flip ? (pods & 0x0f) : (pods >> 4), &v)) { left = v; leftC = (flags & (flip ? 0x10 : 0x20)) != 0; }
    if (right < 0 && DecodeCoarse(flip ? (pods >> 4) : (pods & 0x0f), &v)) { right = v; rightC = (flags & (flip ? 0x20 : 0x10)) != 0; }
    if (box < 0 && DecodeCoarse(flags & 0x0f, &v)) { box = v; boxC = (flags & 0x40) != 0; }

    [self publishHeadphones:model productID:productID left:left leftC:leftC right:right rightC:rightC box:box boxC:boxC];
}

- (void)handleAirPodsClosed:(NSData *)data {
    const uint8_t *b = data.bytes;
    // The lid-closed (Find My) message is only sent by AirPods Pro 2.
    NSInteger productID = 0x2014;
    if ([[ABPowerSources shared] hasNativeDeviceMatchingProductID:productID]) return;
    NSInteger left = -1, right = -1, box = -1, v;
    BOOL leftC = NO, rightC = NO, boxC = NO, c;
    if (DecodePrecise(b[12], &v, &c)) { box = v; boxC = c; }
    if (DecodePrecise(b[13], &v, &c)) { left = v; leftC = c; }
    if (DecodePrecise(b[14], &v, &c)) { right = v; rightC = c; }
    [self publishHeadphones:HeadphoneModel(productID) productID:productID left:left leftC:leftC right:right rightC:rightC box:box boxC:boxC];
}

- (void)publishHeadphones:(NSString *)model productID:(NSInteger)productID
                     left:(NSInteger)left leftC:(BOOL)leftC
                    right:(NSInteger)right rightC:(BOOL)rightC
                      box:(NSInteger)box boxC:(BOOL)boxC {
    NSString *pairedName = _pairedHeadphones[@(productID)];
    if (!pairedName) return;
    model = pairedName;
    NSString *group = [NSString stringWithFormat:@"%04lx", (long)productID];
    ABPowerSources *sources = [ABPowerSources shared];

    if (IsSingleBatteryHeadphone(productID)) {
        NSInteger level = MAX(left, right);
        if (level < 0) return;
        ABBattery *one = [self batteryWithID:group group:group name:model part:nil productID:productID];
        one.category = @"Headphone";
        one.level = level;
        one.charging = leftC || rightC;
        [sources publish:one];
        return;
    }

    if (left >= 0) {
        ABBattery *l = [self batteryWithID:[group stringByAppendingString:@"-L"] group:group name:model part:@"Left" productID:productID];
        l.category = @"Headphone";
        l.level = left;
        l.charging = leftC;
        [sources publish:l];
    }
    if (right >= 0) {
        ABBattery *r = [self batteryWithID:[group stringByAppendingString:@"-R"] group:group name:model part:@"Right" productID:productID];
        r.category = @"Headphone";
        r.level = right;
        r.charging = rightC;
        [sources publish:r];
    }
    if (box >= 0) {
        ABBattery *k = [self batteryWithID:[group stringByAppendingString:@"-C"] group:group name:model part:@"Case" productID:productID];
        k.category = @"Audio Battery Case";
        k.level = box;
        k.charging = boxC;
        [sources publish:k];
    }
}

- (ABBattery *)batteryWithID:(NSString *)identifier group:(NSString *)group name:(NSString *)name part:(NSString *)part productID:(NSInteger)productID {
    ABBattery *battery = [ABBattery new];
    battery.identifier = identifier;
    battery.groupID = group;
    battery.name = name;
    battery.part = part;
    battery.productID = productID;
    return battery;
}

#pragma mark - 180F battery service (BLEBattery 2A19/2A24)

- (void)considerGatt:(CBPeripheral *)peripheral {
    ABGattDevice *device = _gatt[peripheral.identifier];
    if (!device) {
        device = [ABGattDevice new];
        device.peripheral = peripheral;
        device.pendingLevel = -1;
        _gatt[peripheral.identifier] = device;
    }
    if (device.checked && !device.hasBattery) return;
    if (device.lastRead && -[device.lastRead timeIntervalSinceNow] < kGattRefresh) return;
    if (peripheral.state != CBPeripheralStateDisconnected) return;
    device.lastRead = [NSDate date];
    peripheral.delegate = self;
    [_central connectPeripheral:peripheral options:nil];
}

- (void)centralManager:(CBCentralManager *)central didConnectPeripheral:(CBPeripheral *)peripheral {
    [peripheral discoverServices:@[[CBUUID UUIDWithString:@"180F"], [CBUUID UUIDWithString:@"180A"]]];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (peripheral.state != CBPeripheralStateDisconnected) [central cancelPeripheralConnection:peripheral];
    });
}

- (void)peripheral:(CBPeripheral *)peripheral didDiscoverServices:(NSError *)error {
    ABGattDevice *device = _gatt[peripheral.identifier];
    BOOL battery = NO;
    for (CBService *service in peripheral.services) {
        if ([service.UUID isEqual:[CBUUID UUIDWithString:@"180F"]]) battery = YES;
        [peripheral discoverCharacteristics:@[[CBUUID UUIDWithString:@"2A19"], [CBUUID UUIDWithString:@"2A24"]] forService:service];
    }
    if (!device.checked) {
        device.checked = YES;
        device.hasBattery = battery;
        ABLog(@"%@: %@", peripheral.name, battery ? @"exposes battery" : @"no battery service, ignored");
    }
    if (!battery) [_central cancelPeripheralConnection:peripheral];
}

- (void)peripheral:(CBPeripheral *)peripheral didDiscoverCharacteristicsForService:(CBService *)service error:(NSError *)error {
    for (CBCharacteristic *characteristic in service.characteristics) {
        [peripheral readValueForCharacteristic:characteristic];
    }
}

- (void)peripheral:(CBPeripheral *)peripheral didUpdateValueForCharacteristic:(CBCharacteristic *)characteristic error:(NSError *)error {
    ABGattDevice *device = _gatt[peripheral.identifier];
    if (error || !characteristic.value.length || !device) return;

    if ([characteristic.UUID isEqual:[CBUUID UUIDWithString:@"2A24"]]) {
        device.model = [[NSString alloc] initWithData:characteristic.value encoding:NSUTF8StringEncoding];
        [self publishGattDevice:device];
        return;
    }
    if (![characteristic.UUID isEqual:[CBUUID UUIDWithString:@"2A19"]]) return;

    NSInteger level = ((const uint8_t *)characteristic.value.bytes)[0];
    if (level > 100) return;
    // Like AirBattery: if the level rises compared to the previous reading, assume charging.
    device.pendingLevel = level;
    [self publishGattDevice:device];
}

// The 180F service only carries the percentage. Like AirBattery, charging is inferred:
// if the level rises it's charging, and stays so until it drops or an hour passes without rising.
// It's saved to disk so it isn't lost when SpringBoard restarts.
- (BOOL)chargingFor:(NSString *)identifier level:(NSInteger)level {
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:@"com.mellamocarl.batterywidgetplus"];
    NSString *key = [@"gatt-" stringByAppendingString:identifier];
    NSDictionary *previous = [defaults dictionaryForKey:key];
    NSInteger lastLevel = previous ? [previous[@"level"] integerValue] : -1;
    BOOL wasCharging = [previous[@"charging"] boolValue];
    NSDate *lastRise = previous[@"rise"];

    BOOL charging;
    if (lastLevel < 0) charging = NO;
    else if (level > lastLevel) { charging = YES; lastRise = [NSDate date]; }
    else if (level < lastLevel) charging = NO;
    else charging = wasCharging && lastRise && -[lastRise timeIntervalSinceNow] < 3600;

    NSMutableDictionary *state = [@{@"level": @(level), @"charging": @(charging)} mutableCopy];
    if (lastRise) state[@"rise"] = lastRise;
    [defaults setObject:state forKey:key];
    return charging;
}

// Published once both the level (2A19) and the model (2A24) have arrived, in any order;
// the model is what lets the widget pick the icon.
- (void)publishGattDevice:(ABGattDevice *)device {
    CBPeripheral *peripheral = device.peripheral;
    BOOL hasModelCharacteristic = NO;
    for (CBService *service in peripheral.services) {
        for (CBCharacteristic *c in service.characteristics) {
            if ([c.UUID isEqual:[CBUUID UUIDWithString:@"2A24"]]) hasModelCharacteristic = YES;
        }
    }
    if (device.pendingLevel < 0 || (hasModelCharacteristic && !device.model)) return;
    // If the same device already comes in over Wi-Fi (with real charging state), don't publish it over BLE.
    if ([[ABIDevices shared] hasRecentDeviceNamed:peripheral.name]) {
        device.pendingLevel = -1;
        [_central cancelPeripheralConnection:peripheral];
        return;
    }

    NSInteger level = device.pendingLevel;
    device.pendingLevel = -1;
    BOOL charging = [self chargingFor:peripheral.identifier.UUIDString level:level];
    ABLog(@"%@: %ld%%%@", peripheral.name, (long)level, charging ? @" charging" : @"");

    ABBattery *battery = [self batteryWithID:peripheral.identifier.UUIDString group:nil name:peripheral.name part:nil productID:0];
    battery.modelNumber = device.model;
    battery.level = level;
    battery.charging = charging;
    [[ABPowerSources shared] publish:battery];
    [_central cancelPeripheralConnection:peripheral];
}

// Devices with a GATT battery still count as present while they advertise.
- (void)centralManager:(CBCentralManager *)central didFailToConnectPeripheral:(CBPeripheral *)peripheral error:(NSError *)error {
    ABLog(@"could not connect to %@: %@", peripheral.name, error.localizedDescription);
}

@end
