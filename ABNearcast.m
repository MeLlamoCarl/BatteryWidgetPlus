#import "ABNearcast.h"
#import "ABPowerSources.h"
#import "ABPrefs.h"
#import "ABLog.h"
#import "ABIDevices.h"
#import <MultipeerConnectivity/MultipeerConnectivity.h>
#import <CommonCrypto/CommonHMAC.h>
#import <CommonCrypto/CommonCryptor.h>
#import <UIKit/UIKit.h>

// AES-GCM one-shot decryption from CommonCrypto (SPI, available since iOS 13).
extern CCCryptorStatus CCCryptorGCMOneshotDecrypt(CCAlgorithm alg, const void *key, size_t keyLength,
    const void *iv, size_t ivLength, const void *aData, size_t aDataLength,
    const void *dataIn, size_t dataInLength, void *dataOut, const void *tagIn, size_t tagLength);

static NSString *const kServiceType = @"airbattery-nc";
static NSString *const kMacPrefix = @"mac-";
static NSString *const kWatchPrefix = @"ncwatch-";
// AirBattery keeps showing a device for 20 minutes after its last reading; so do we.
static const NSTimeInterval kMaxWatchAge = 1200;
// AirBattery only sends its list when asked, so it's asked again every minute.
static const NSTimeInterval kRefreshInterval = 60;

@interface ABNearcast () <MCSessionDelegate, MCNearbyServiceAdvertiserDelegate>
@end

@implementation ABNearcast {
    NSString *_groupID;
    NSData *_key;
    MCPeerID *_me;
    MCSession *_session;
    MCNearbyServiceAdvertiser *_advertiser;
    NSTimer *_refreshTimer;
}

+ (instancetype)shared {
    static ABNearcast *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [self new]; });
    return shared;
}

// AirBattery's key: HKDF-SHA256 with salt = first 15 characters of the Group ID,
// input key = the next 8, empty info, 32 bytes (a single HKDF block).
static NSData *DeriveKey(NSString *groupID) {
    NSData *salt = [[groupID substringToIndex:15] dataUsingEncoding:NSUTF8StringEncoding];
    NSData *ikm = [[groupID substringWithRange:NSMakeRange(15, 8)] dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char prk[CC_SHA256_DIGEST_LENGTH], okm[CC_SHA256_DIGEST_LENGTH];
    CCHmac(kCCHmacAlgSHA256, salt.bytes, salt.length, ikm.bytes, ikm.length, prk);
    unsigned char counter = 1;
    CCHmac(kCCHmacAlgSHA256, prk, sizeof(prk), &counter, 1, okm);
    return [NSData dataWithBytes:okm length:sizeof(okm)];
}

static BOOL IsValidGroupID(NSString *groupID) {
    return [groupID hasPrefix:@"nc-"] && groupID.length >= 23;
}

// content = base64(nonce[12] + ciphertext + tag[16]), like CryptoKit's sealedBox.combined.
- (NSData *)decrypt:(NSString *)content {
    NSData *box = [[NSData alloc] initWithBase64EncodedString:content options:0];
    if (box.length <= 28) return nil;
    const unsigned char *bytes = box.bytes;
    size_t length = box.length - 28;
    NSMutableData *plain = [NSMutableData dataWithLength:length];
    CCCryptorStatus status = CCCryptorGCMOneshotDecrypt(kCCAlgorithmAES, _key.bytes, _key.length,
        bytes, 12, NULL, 0, bytes + 12, length, plain.mutableBytes, bytes + 12 + length, 16);
    return status == kCCSuccess ? plain : nil;
}

- (void)applySettings {
    NSString *groupID = nil;
    if (ABPrefEnabled(@"MacEnabled")) {
        id value = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("NearcastGroupID"), CFSTR("com.mellamocarl.batterywidgetplus")));
        if ([value isKindOfClass:[NSString class]]) {
            groupID = [value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        }
    }
    if (!IsValidGroupID(groupID)) groupID = nil;
    if ((groupID == _groupID) || [groupID isEqualToString:_groupID]) return;

    [self stop];
    _groupID = groupID;
    if (!groupID) return;

    _key = DeriveKey(groupID);
    _me = [[MCPeerID alloc] initWithDisplayName:[UIDevice currentDevice].name];
    _session = [[MCSession alloc] initWithPeer:_me securityIdentity:nil encryptionPreference:MCEncryptionNone];
    _session.delegate = self;
    // AirBattery invites the peers its browser finds and only accepts invitations
    // from those, so advertising is enough.
    _advertiser = [[MCNearbyServiceAdvertiser alloc] initWithPeer:_me discoveryInfo:nil serviceType:kServiceType];
    _advertiser.delegate = self;
    [_advertiser startAdvertisingPeer];
    _refreshTimer = [NSTimer scheduledTimerWithTimeInterval:kRefreshInterval target:self selector:@selector(refresh) userInfo:nil repeats:YES];
    ABLog(@"Nearcast: started");
}

- (void)stop {
    if (!_advertiser) return;
    [_refreshTimer invalidate];
    _refreshTimer = nil;
    [_advertiser stopAdvertisingPeer];
    _advertiser.delegate = nil;
    _advertiser = nil;
    [_session disconnect];
    _session.delegate = nil;
    _session = nil;
    [[ABPowerSources shared] removeWhere:^BOOL(NSString *identifier) { return [identifier hasPrefix:kMacPrefix] || [identifier hasPrefix:kWatchPrefix]; }];
    ABLog(@"Nearcast: stopped");
}

#pragma mark - Multipeer

- (void)advertiser:(MCNearbyServiceAdvertiser *)advertiser didReceiveInvitationFromPeer:(MCPeerID *)peerID
       withContext:(NSData *)context invitationHandler:(void (^)(BOOL, MCSession *))invitationHandler {
    invitationHandler(YES, _session);
}

- (void)advertiser:(MCNearbyServiceAdvertiser *)advertiser didNotStartAdvertisingPeer:(NSError *)error {
    ABLog(@"Nearcast: could not advertise: %@", error);
}

- (void)session:(MCSession *)session peer:(MCPeerID *)peerID didChangeState:(MCSessionState)state {
    ABLog(@"Nearcast: %@ %@", peerID.displayName, state == MCSessionStateConnected ? @"connected" : state == MCSessionStateConnecting ? @"connecting" : @"disconnected");
    if (state == MCSessionStateConnected) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self requestResend:peerID]; });
    }
}

- (void)refresh {
    for (MCPeerID *peer in _session.connectedPeers) [self requestResend:peer];
}

// Same envelope MultipeerKit uses: {"type": "Data", "payload": base64(NCMessage JSON)}.
- (void)requestResend:(MCPeerID *)peer {
    if (!_groupID) return;
    NSDictionary *message = @{@"id": [_groupID substringToIndex:15], @"sender": _me.displayName, @"command": @"resend", @"content": @""};
    NSData *inner = [NSJSONSerialization dataWithJSONObject:message options:0 error:nil];
    NSDictionary *envelope = @{@"type": @"Data", @"payload": [inner base64EncodedStringWithOptions:0]};
    NSData *data = [NSJSONSerialization dataWithJSONObject:envelope options:0 error:nil];
    [_session sendData:data toPeers:@[peer] withMode:MCSessionSendDataReliable error:nil];
}

- (void)session:(MCSession *)session didReceiveData:(NSData *)data fromPeer:(MCPeerID *)peerID {
    dispatch_async(dispatch_get_main_queue(), ^{ [self handleData:data from:peerID]; });
}

- (void)handleData:(NSData *)data from:(MCPeerID *)peerID {
    if (!_groupID) return;
    NSDictionary *envelope = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![envelope isKindOfClass:[NSDictionary class]] || ![envelope[@"payload"] isKindOfClass:[NSString class]]) return;
    NSData *innerData = [[NSData alloc] initWithBase64EncodedString:envelope[@"payload"] options:0];
    NSDictionary *message = innerData ? [NSJSONSerialization JSONObjectWithData:innerData options:0 error:nil] : nil;
    if (![message isKindOfClass:[NSDictionary class]]) return;
    if (![message[@"id"] isEqual:[_groupID substringToIndex:15]] || [message[@"command"] length]) return;

    NSData *plain = [self decrypt:message[@"content"]];
    NSArray *devices = plain ? [NSJSONSerialization JSONObjectWithData:plain options:0 error:nil] : nil;
    if (![devices isKindOfClass:[NSArray class]]) {
        ABLog(@"Nearcast: could not decrypt data from %@ (wrong Group ID?)", peerID.displayName);
        return;
    }
    for (NSDictionary *d in devices) {
        if (![d isKindOfClass:[NSDictionary class]]) continue;
        if ([d[@"deviceType"] isEqual:@"Watch"]) {
            [self publishWatch:d];
            continue;
        }
        // Apart from Apple Watches, only the Mac's own battery: the device reads everything else itself.
        if (![d[@"deviceID"] isEqual:@"@MacInternalBattery"]) continue;
        if (![d[@"hasBattery"] boolValue]) continue;
        ABBattery *battery = [ABBattery new];
        NSString *sender = [message[@"sender"] description] ?: peerID.displayName;
        battery.identifier = [kMacPrefix stringByAppendingString:sender];
        battery.name = [d[@"deviceName"] length] ? d[@"deviceName"] : peerID.displayName;
        NSString *model = d[@"deviceModel"];
        battery.modelNumber = [model isKindOfClass:[NSString class]] && model.length ? model : @"MacBook";
        battery.level = [d[@"batteryLevel"] integerValue];
        battery.charging = [d[@"isCharging"] integerValue] != 0;
        [[ABPowerSources shared] publish:battery];
    }
}

// An Apple Watch the Mac reads through its iPhone. The iPhone's watch service often refuses
// connections from this device while it answers the Mac, so the Mac's reading is used as a
// fallback; a recent reading of our own always wins.
- (void)publishWatch:(NSDictionary *)d {
    NSString *name = d[@"deviceName"];
    if (![name isKindOfClass:[NSString class]] || !name.length) return;
    NSTimeInterval updated = [d[@"lastUpdate"] doubleValue];
    if (updated <= 0 || [NSDate date].timeIntervalSince1970 - updated > kMaxWatchAge) return;
    [[ABIDevices shared] rememberWatchName:name udid:[d[@"deviceID"] description]];
    if ([ABIDevices shared].hasRecentWatch || [[ABIDevices shared] hasRecentDeviceNamed:name]) return;
    ABBattery *battery = [ABBattery new];
    battery.identifier = [kWatchPrefix stringByAppendingString:[d[@"deviceID"] description] ?: name];
    battery.name = name;
    NSString *model = d[@"deviceModel"];
    battery.modelNumber = [model isKindOfClass:[NSString class]] && model.length ? model : @"Watch";
    battery.level = [d[@"batteryLevel"] integerValue];
    battery.charging = [d[@"isCharging"] integerValue] != 0;
    [[ABPowerSources shared] publish:battery];
    [[ABPowerSources shared] removeOthersNamed:name keeping:battery.identifier];
}

- (void)session:(MCSession *)session didReceiveStream:(NSInputStream *)stream withName:(NSString *)streamName fromPeer:(MCPeerID *)peerID {}
- (void)session:(MCSession *)session didStartReceivingResourceWithName:(NSString *)resourceName fromPeer:(MCPeerID *)peerID withProgress:(NSProgress *)progress {}
- (void)session:(MCSession *)session didFinishReceivingResourceWithName:(NSString *)resourceName fromPeer:(MCPeerID *)peerID atURL:(NSURL *)localURL withError:(NSError *)error {}

@end
