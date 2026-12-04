// abidevice: reads over Wi-Fi (usbmuxd2 + lockdownd) the battery of paired
// iPhones/iPads and their Apple Watches, like ideviceinfo and comptest do in AirBattery.
// Prints one JSON line per device.

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <signal.h>
#include <unistd.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <netdb.h>
#include <time.h>
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <dns_sd.h>
#include <sys/sysctl.h>
#include <libimobiledevice/libimobiledevice.h>
#include <libimobiledevice/lockdown.h>
#include <libimobiledevice/companion_proxy.h>
#include <plist/plist.h>

static char *GetString(plist_t node) {
    char *value = NULL;
    if (node && plist_get_node_type(node) == PLIST_STRING) plist_get_string_val(node, &value);
    return value;
}

static long GetInt(plist_t node, long fallback) {
    uint64_t value = 0;
    if (!node) return fallback;
    if (plist_get_node_type(node) == PLIST_UINT) { plist_get_uint_val(node, &value); return (long)value; }
    return fallback;
}

static int GetBool(plist_t node) {
    uint8_t value = 0;
    if (node && plist_get_node_type(node) == PLIST_BOOLEAN) plist_get_bool_val(node, &value);
    return value;
}

static FILE *gOut;

static void PrintJSONString(const char *s) {
    fputc('"', gOut);
    for (; s && *s; s++) {
        if (*s == '"' || *s == '\\') fputc('\\', gOut);
        if ((unsigned char)*s >= 0x20) fputc(*s, gOut);
    }
    fputc('"', gOut);
}

static void PrintDevice(const char *kind, const char *udid, const char *name, const char *model,
                        long level, int charging, int external, const char *parent) {
    fprintf(gOut, "{\"kind\":\"%s\",\"udid\":", kind);
    PrintJSONString(udid);
    fprintf(gOut, ",\"name\":");
    PrintJSONString(name);
    fprintf(gOut, ",\"model\":");
    PrintJSONString(model);
    fprintf(gOut, ",\"level\":%ld,\"charging\":%s,\"external\":%s,\"parent\":", level, charging ? "true" : "false", external ? "true" : "false");
    PrintJSONString(parent ? parent : "");
    fprintf(gOut, "}\n");
    fflush(gOut);
}

// The iPhone closes the companion_proxy service after each reply, so a new
// connection is opened per query.
static plist_t WatchValue(idevice_t device, const char *watch, const char *key) {
    companion_proxy_client_t client = NULL;
    int se = companion_proxy_client_start_service(device, &client, "abidevice");
    if (se != COMPANION_PROXY_E_SUCCESS) return NULL;
    plist_t value = NULL;
    int ge = companion_proxy_get_value_from_registry(client, watch, key, &value);
    if (ge != COMPANION_PROXY_E_SUCCESS) {
        plist_free(value);
        value = NULL;
    }
    companion_proxy_client_free(client);
    // This libimobiledevice version returns {key: value}; unwrap it.
    if (value && plist_get_node_type(value) == PLIST_DICT) {
        plist_t inner = plist_dict_get_item(value, key);
        plist_t copy = inner ? plist_copy(inner) : NULL;
        plist_free(value);
        value = copy;
    }
    return value;
}

static plist_t PlistFromFile(const char *path);
static int PlistToFile(const char *path, plist_t node, mode_t mode);
#define kWatchCachePath "/var/mobile/Library/Caches/com.mellamocarl.batterywidgetplus/watches.plist"
#define kWatchCacheMaxAge 900

// The watch list, retried with a new connection: the iPhone sometimes answers with
// a generic error (-256) and succeeds on the next try.
static plist_t WatchRegistry(idevice_t device, const char *parentName) {
    for (int attempt = 0; attempt < 3; attempt++) {
        if (attempt) sleep(2);
        companion_proxy_client_t client = NULL;
        int se = companion_proxy_client_start_service(device, &client, "abidevice");
        if (se != COMPANION_PROXY_E_SUCCESS) {
            fprintf(stderr, "%s: companion_proxy unavailable (%d)\n", parentName, se);
            continue;
        }
        plist_t registry = NULL;
        int re = companion_proxy_get_device_registry(client, &registry);
        companion_proxy_client_free(client);
        if (re == COMPANION_PROXY_E_SUCCESS && registry && plist_get_node_type(registry) == PLIST_ARRAY) {
            if (plist_array_get_size(registry) == 0) fprintf(stderr, "%s: the iPhone reports no paired watch nearby\n", parentName);
            return registry;
        }
        fprintf(stderr, "%s: no watch registry (%d)\n", parentName, re);
        plist_free(registry);
    }
    return NULL;
}

// Prints the watches of an iPhone. If they can't be read but were read less than
// 15 minutes ago, the last reading is printed instead, so the watch doesn't flicker
// in and out of the widget.
static void ReadWatches(idevice_t device, const char *parentUDID, const char *parentName) {
    if (!parentName) parentName = "?";
    char *buffer = NULL;
    size_t size = 0;
    FILE *saved = gOut;
    gOut = open_memstream(&buffer, &size);
    int printed = 0;

    plist_t registry = WatchRegistry(device, parentName);
    for (uint32_t i = 0; registry && i < plist_array_get_size(registry); i++) {
        char *watch = GetString(plist_array_get_item(registry, i));
        if (!watch) continue;
        plist_t level = WatchValue(device, watch, "BatteryCurrentCapacity");
        long percent = GetInt(level, -1);
        if (percent >= 0) {
            plist_t name = WatchValue(device, watch, "DeviceName");
            plist_t model = WatchValue(device, watch, "ProductType");
            plist_t charging = WatchValue(device, watch, "BatteryIsCharging");
            char *nameStr = GetString(name), *modelStr = GetString(model);
            PrintDevice("watch", watch, nameStr ? nameStr : "Apple Watch", modelStr ? modelStr : "Watch", percent, GetBool(charging), 0, parentName);
            printed++;
            free(nameStr); free(modelStr);
            plist_free(name); plist_free(model); plist_free(charging);
        } else {
            fprintf(stderr, "%s: the iPhone did not return the watch battery\n", watch);
        }
        plist_free(level);
        free(watch);
    }
    plist_free(registry);
    fclose(gOut);
    gOut = saved;

    plist_t cache = PlistFromFile(kWatchCachePath);
    if (!cache || plist_get_node_type(cache) != PLIST_DICT) {
        plist_free(cache);
        cache = plist_new_dict();
    }
    if (printed) {
        fputs(buffer, gOut);
        plist_t entry = plist_new_dict();
        plist_dict_set_item(entry, "Lines", plist_new_string(buffer));
        plist_dict_set_item(entry, "Time", plist_new_uint((uint64_t)time(NULL)));
        plist_dict_set_item(cache, parentUDID, entry);
        PlistToFile(kWatchCachePath, cache, 0644);
    } else {
        plist_t entry = plist_dict_get_item(cache, parentUDID);
        long age = entry ? (long)time(NULL) - GetInt(plist_dict_get_item(entry, "Time"), 0) : -1;
        char *lines = entry ? GetString(plist_dict_get_item(entry, "Lines")) : NULL;
        if (lines && age >= 0 && age < kWatchCacheMaxAge) {
            fprintf(stderr, "%s: using the watch reading from %ld s ago\n", parentName, age);
            fputs(lines, gOut);
        }
        free(lines);
    }
    fflush(gOut);
    plist_free(cache);
    free(buffer);
}

static void RememberDevice(const char *udid, const char *name, const char *model);

static int ReadDevice(const char *udid, enum idevice_options lookup) {
    idevice_t device = NULL;
    if (idevice_new_with_options(&device, udid, lookup) != IDEVICE_E_SUCCESS) return 0;
    lockdownd_client_t lockdown = NULL;
    if (lockdownd_client_new_with_handshake(device, &lockdown, "abidevice") != LOCKDOWN_E_SUCCESS) {
        fprintf(stderr, "%s: could not open lockdownd\n", udid);
        idevice_free(device);
        return 0;
    }

    plist_t name = NULL, model = NULL, battery = NULL;
    lockdownd_get_value(lockdown, NULL, "DeviceName", &name);
    lockdownd_get_value(lockdown, NULL, "ProductType", &model);
    lockdownd_get_value(lockdown, "com.apple.mobile.battery", NULL, &battery);
    char *nameStr = GetString(name), *modelStr = GetString(model);

    if (battery && plist_get_node_type(battery) == PLIST_DICT) {
        long level = GetInt(plist_dict_get_item(battery, "BatteryCurrentCapacity"), -1);
        if (level >= 0) {
            PrintDevice("idevice", udid, nameStr ? nameStr : "iPhone", modelStr ? modelStr : "",
                        level, GetBool(plist_dict_get_item(battery, "BatteryIsCharging")),
                        GetBool(plist_dict_get_item(battery, "ExternalConnected")), NULL);
        }
    }
    lockdownd_client_free(lockdown);

    if (nameStr) RememberDevice(udid, nameStr, modelStr);
    ReadWatches(device, udid, nameStr);

    free(nameStr); free(modelStr);
    plist_free(name); plist_free(model); plist_free(battery);
    idevice_free(device);
    return 1;
}

// If usbmuxd2 stops responding ("Unable to retrieve device list"), the process is killed;
// launchd (KeepAlive) brings it back up. Only on an error, not when the iPhone isn't nearby.
static int RestartUsbmuxd(void) {
    FILE *f = fopen("/var/run/usbmuxd.pid", "r");
    if (!f) return 0;
    int pid = 0;
    int ok = fscanf(f, "%d", &pid) == 1 && pid > 1;
    fclose(f);
    if (!ok || kill(pid, SIGKILL) != 0) return 0;
    fprintf(stderr, "usbmuxd2 (pid %d) reiniciado\n", pid);
    sleep(15);
    return 1;
}


// ---------------------------------------------------------------------------
// Pairing from the Settings panel.
// The panel (user mobile) drops a command into kQueueDir; launchd runs
// "abidevice --queue" as root. The result goes to kStatusPath, which the panel reads.

#define kStateDir "/var/mobile/Library/Caches/com.mellamocarl.batterywidgetplus"
#define kQueueDir kStateDir "/queue"
#define kStatusPath kStateDir "/status.plist"
#define kPairedPath kStateDir "/paired.plist"
#define kFixmacStamp kStateDir "/fixmac.stamp"
#define kLockdownDir "/var/db/lockdown"
// Rootless jailbreaks keep tweak preferences under /var/jb; rootful ones under /var/mobile.
#define kPrefsPath "/var/jb/var/mobile/Library/Preferences/com.mellamocarl.batterywidgetplus.plist"
#define kPrefsPathRootful "/var/mobile/Library/Preferences/com.mellamocarl.batterywidgetplus.plist"

static plist_t ReadPlistFile(const char *path) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    fseek(f, 0, SEEK_SET);
    plist_t result = NULL;
    if (size > 0 && size < 4 * 1024 * 1024) {
        char *data = malloc(size);
        if (fread(data, 1, size, f) == (size_t)size) plist_from_memory(data, (uint32_t)size, &result);
        free(data);
    }
    fclose(f);
    return result;
}

// Atomic write; mode 0644 so the panel (mobile) can read it.
static int WritePlistFile(const char *path, plist_t node, mode_t mode) {
    char *xml = NULL;
    uint32_t length = 0;
    if (plist_to_xml(node, &xml, &length) != PLIST_ERR_SUCCESS || !xml) return 0;
    char tmp[1024];
    snprintf(tmp, sizeof(tmp), "%s.tmp", path);
    FILE *f = fopen(tmp, "wb");
    int ok = f && fwrite(xml, 1, length, f) == length;
    if (f) fclose(f);
    free(xml);
    if (!ok) return 0;
    chmod(tmp, mode);
    return rename(tmp, path) == 0;
}

static plist_t PlistFromFile(const char *path) { return ReadPlistFile(path); }
static int PlistToFile(const char *path, plist_t node, mode_t mode) { return WritePlistFile(path, node, mode); }

static void EnsureStateDir(void) {
    mkdir(kStateDir, 0755);
    mkdir(kQueueDir, 0777);
    chmod(kQueueDir, 0777);
}

static int PrefEnabled(const char *key) {
    plist_t prefs = ReadPlistFile(kPrefsPath);
    if (!prefs) prefs = ReadPlistFile(kPrefsPathRootful);
    plist_t value = prefs ? plist_dict_get_item(prefs, key) : NULL;
    int enabled = value ? GetBool(value) : 1;
    plist_free(prefs);
    return enabled;
}

// paired.plist: {udid: {Name, Model}} — names of the paired devices.
static void RememberDevice(const char *udid, const char *name, const char *model) {
    plist_t paired = ReadPlistFile(kPairedPath);
    if (!paired || plist_get_node_type(paired) != PLIST_DICT) {
        plist_free(paired);
        paired = plist_new_dict();
    }
    plist_t entry = plist_dict_get_item(paired, udid);
    char *oldName = entry ? GetString(plist_dict_get_item(entry, "Name")) : NULL;
    int changed = !oldName || strcmp(oldName, name) != 0;
    free(oldName);
    if (changed) {
        plist_t item = plist_new_dict();
        plist_dict_set_item(item, "Name", plist_new_string(name));
        plist_dict_set_item(item, "Model", plist_new_string(model ? model : ""));
        plist_dict_set_item(paired, udid, item);
        EnsureStateDir();
        WritePlistFile(kPairedPath, paired, 0644);
    }
    plist_free(paired);
}

static char *PairedName(const char *udid) {
    plist_t paired = ReadPlistFile(kPairedPath);
    plist_t entry = paired ? plist_dict_get_item(paired, udid) : NULL;
    char *name = entry ? GetString(plist_dict_get_item(entry, "Name")) : NULL;
    plist_free(paired);
    return name;
}

// The pair records usbmuxd2 saved (except this iPad's own).
static int ListPairRecords(char udids[][64], int max) {
    DIR *dir = opendir(kLockdownDir);
    if (!dir) return 0;
    int n = 0;
    struct dirent *e;
    while ((e = readdir(dir)) && n < max) {
        size_t len = strlen(e->d_name);
        if (len < 7 || len >= 64 || strcmp(e->d_name + len - 6, ".plist") != 0) continue;
        if (strncmp(e->d_name, "SystemConfiguration", 19) == 0) continue;
        memcpy(udids[n], e->d_name, len - 6);
        udids[n][len - 6] = 0;
        n++;
    }
    closedir(dir);
    return n;
}

// status.plist: state of the last command and the list of paired devices.
static const char *gOperation = "";

static void WriteStatus(const char *state, const char *message, char online[][64], int onlineCount) {
    plist_t status = plist_new_dict();
    plist_dict_set_item(status, "Operation", plist_new_string(gOperation));
    plist_dict_set_item(status, "State", plist_new_string(state));
    plist_dict_set_item(status, "Message", plist_new_string(message ? message : ""));
    plist_dict_set_item(status, "Time", plist_new_uint((uint64_t)time(NULL)));
    plist_t list = plist_new_array();
    char udids[32][64];
    int count = ListPairRecords(udids, 32);
    for (int i = 0; i < count; i++) {
        plist_t item = plist_new_dict();
        char *name = PairedName(udids[i]);
        plist_dict_set_item(item, "UDID", plist_new_string(udids[i]));
        plist_dict_set_item(item, "Name", plist_new_string(name ? name : udids[i]));
        int isOnline = 0;
        for (int j = 0; j < onlineCount; j++) if (strcmp(online[j], udids[i]) == 0) isOnline = 1;
        plist_dict_set_item(item, "Online", plist_new_bool(isOnline));
        plist_array_append_item(list, item);
        free(name);
    }
    plist_dict_set_item(status, "Paired", list);
    EnsureStateDir();
    WritePlistFile(kStatusPath, status, 0644);
    plist_free(status);
}

// Keeps the "online" list from the last reading when writing command states.
static int gOnlineCount;
static char gOnline[32][64];

static void Status(const char *state, const char *message) {
    fprintf(stderr, "[%s] %s\n", state, message ? message : "");
    WriteStatus(state, message, gOnline, gOnlineCount);
}

// --- Private Wi-Fi address ---------------------------------------------------
// usbmuxd2 matches each _apple-mobdev2._tcp advertisement ("<mac>@<ipv6>") by the MAC
// stored in the record, but the iPhone advertises its private MAC for that network.
// Each candidate is asked for its name (lockdownd answers DeviceName without pairing)
// and the matching record is corrected.

#define kMaxCandidates 16
static char gCandidates[kMaxCandidates][128];
static int gCandidateCount;

static void BrowseReply(DNSServiceRef ref, DNSServiceFlags flags, uint32_t iface, DNSServiceErrorType err,
                        const char *name, const char *type, const char *domain, void *ctx) {
    if (err || !(flags & kDNSServiceFlagsAdd) || gCandidateCount >= kMaxCandidates) return;
    for (int i = 0; i < gCandidateCount; i++) if (strcmp(gCandidates[i], name) == 0) return;
    snprintf(gCandidates[gCandidateCount++], 128, "%s", name);
}

static void PumpService(DNSServiceRef ref, int seconds, int *done) {
    int fd = DNSServiceRefSockFD(ref);
    time_t end = time(NULL) + seconds;
    while (time(NULL) < end && !(done && *done)) {
        fd_set set;
        FD_ZERO(&set);
        FD_SET(fd, &set);
        struct timeval tv = {1, 0};
        if (select(fd + 1, &set, NULL, NULL, &tv) > 0) DNSServiceProcessResult(ref);
    }
}

struct ResolveResult { int done; char host[256]; uint16_t port; };

static void ResolveReply(DNSServiceRef ref, DNSServiceFlags flags, uint32_t iface, DNSServiceErrorType err,
                         const char *fullname, const char *host, uint16_t port, uint16_t txtLen,
                         const unsigned char *txt, void *ctx) {
    struct ResolveResult *r = ctx;
    if (err) return;
    snprintf(r->host, sizeof(r->host), "%s", host);
    r->port = ntohs(port);
    r->done = 1;
}

// Asks lockdownd for DeviceName without pairing (protocol: big-endian length + XML plist).
static char *QueryDeviceName(const char *host, uint16_t port) {
    struct addrinfo hints = {0}, *res = NULL;
    hints.ai_socktype = SOCK_STREAM;
    char portStr[8];
    snprintf(portStr, sizeof(portStr), "%u", port ? port : 62078);
    if (getaddrinfo(host, portStr, &hints, &res) != 0) return NULL;
    char *name = NULL;
    for (struct addrinfo *ai = res; ai && !name; ai = ai->ai_next) {
        int s = socket(ai->ai_family, ai->ai_socktype, 0);
        if (s < 0) continue;
        struct timeval tv = {4, 0};
        setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
        setsockopt(s, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));
        if (connect(s, ai->ai_addr, ai->ai_addrlen) == 0) {
            plist_t req = plist_new_dict();
            plist_dict_set_item(req, "Request", plist_new_string("GetValue"));
            plist_dict_set_item(req, "Key", plist_new_string("DeviceName"));
            plist_dict_set_item(req, "Label", plist_new_string("abidevice"));
            char *xml = NULL;
            uint32_t len = 0;
            plist_to_xml(req, &xml, &len);
            plist_free(req);
            uint32_t be = htonl(len);
            if (xml && send(s, &be, 4, 0) == 4 && send(s, xml, len, 0) == (ssize_t)len) {
                uint32_t rlen = 0;
                if (recv(s, &rlen, 4, MSG_WAITALL) == 4) {
                    rlen = ntohl(rlen);
                    if (rlen > 0 && rlen < 65536) {
                        char *buf = malloc(rlen);
                        if (recv(s, buf, rlen, MSG_WAITALL) == (ssize_t)rlen) {
                            plist_t reply = NULL;
                            plist_from_memory(buf, rlen, &reply);
                            if (reply) name = GetString(plist_dict_get_item(reply, "Value"));
                            plist_free(reply);
                        }
                        free(buf);
                    }
                }
            }
            free(xml);
        }
        close(s);
    }
    freeaddrinfo(res);
    return name;
}

static int SetRecordMAC(const char *udid, const char *mac) {
    char path[256];
    snprintf(path, sizeof(path), kLockdownDir "/%s.plist", udid);
    plist_t record = ReadPlistFile(path);
    if (!record) return 0;
    char *current = GetString(plist_dict_get_item(record, "WiFiMACAddress"));
    int changed = !current || strcasecmp(current, mac) != 0;
    if (changed) {
        plist_dict_set_item(record, "WiFiMACAddress", plist_new_string(mac));
        changed = WritePlistFile(path, record, 0600);
        fprintf(stderr, "%s: WiFiMACAddress %s -> %s\n", udid, current ? current : "(nada)", mac);
    }
    free(current);
    plist_free(record);
    return changed;
}

static int RestartUsbmuxd(void);

// Fixes the MAC of the given records (matched by name). Returns how many changed.
static int FixMACs(char udids[][64], int count) {
    if (count == 0) return 0;
    gCandidateCount = 0;
    DNSServiceRef browse = NULL;
    if (DNSServiceBrowse(&browse, 0, 0, "_apple-mobdev2._tcp", NULL, BrowseReply, NULL) != kDNSServiceErr_NoError) return 0;
    PumpService(browse, 10, NULL);
    DNSServiceRefDeallocate(browse);

    int fixed = 0;
    for (int c = 0; c < gCandidateCount; c++) {
        char mac[32] = "";
        const char *at = strchr(gCandidates[c], '@');
        if (!at || at - gCandidates[c] >= (long)sizeof(mac)) continue;
        memcpy(mac, gCandidates[c], at - gCandidates[c]);

        struct ResolveResult r = {0};
        DNSServiceRef resolve = NULL;
        if (DNSServiceResolve(&resolve, 0, 0, gCandidates[c], "_apple-mobdev2._tcp", "local.", ResolveReply, &r) != kDNSServiceErr_NoError) continue;
        PumpService(resolve, 4, &r.done);
        DNSServiceRefDeallocate(resolve);
        if (!r.done) continue;

        char *name = QueryDeviceName(r.host, 62078);
        fprintf(stderr, "candidate %s at %s: %s\n", mac, r.host, name ? name : "(no reply)");
        if (!name) continue;
        for (int i = 0; i < count; i++) {
            char *known = PairedName(udids[i]);
            if (known && strcmp(known, name) == 0 && SetRecordMAC(udids[i], mac)) fixed++;
            free(known);
        }
        free(name);
    }
    if (fixed) RestartUsbmuxd();
    return fixed;
}

// --- Commands ----------------------------------------------------------------

static void CommandPair(void) {
    Status("working", "Looking for an iPhone connected by cable…");
    idevice_info_t *devices = NULL;
    int count = 0;
    char udid[64] = "";
    if (idevice_get_device_list_extended(&devices, &count) == IDEVICE_E_SUCCESS) {
        for (int i = 0; i < count; i++) {
            if (devices[i]->conn_type == CONNECTION_USBMUXD) {
                snprintf(udid, sizeof(udid), "%s", devices[i]->udid);
                break;
            }
        }
        idevice_device_list_extended_free(devices);
    }
    if (!udid[0]) {
        Status("error", "No iPhone is connected to the iPad by cable.");
        return;
    }

    idevice_t device = NULL;
    lockdownd_client_t client = NULL;
    if (idevice_new_with_options(&device, udid, IDEVICE_LOOKUP_USBMUX) != IDEVICE_E_SUCCESS ||
        lockdownd_client_new(device, &client, "abidevice") != LOCKDOWN_E_SUCCESS) {
        Status("error", "Could not talk to the iPhone. Unplug it and plug it back in.");
        if (device) idevice_free(device);
        return;
    }

    lockdownd_error_t err = LOCKDOWN_E_UNKNOWN_ERROR;
    for (int attempt = 0; attempt < 40; attempt++) {
        err = lockdownd_pair(client, NULL);
        if (err == LOCKDOWN_E_PASSWORD_PROTECTED) Status("waiting", "Unlock the iPhone.");
        else if (err == LOCKDOWN_E_PAIRING_DIALOG_RESPONSE_PENDING) Status("waiting", "On the iPhone, tap “Trust” and enter the passcode.");
        else break;
        sleep(3);
    }
    lockdownd_client_free(client);
    client = NULL;

    if (err == LOCKDOWN_E_USER_DENIED_PAIRING) {
        Status("error", "“Don’t Trust” was tapped on the iPhone. Unplug it and try again.");
        idevice_free(device);
        return;
    }
    if (err != LOCKDOWN_E_SUCCESS) {
        char message[128];
        snprintf(message, sizeof(message), "Pairing failed (error %d). Try again.", err);
        Status("error", message);
        idevice_free(device);
        return;
    }

    Status("working", "Paired. Turning on the Wi‑Fi connection…");
    if (lockdownd_client_new_with_handshake(device, &client, "abidevice") == LOCKDOWN_E_SUCCESS) {
        lockdownd_set_value(client, "com.apple.mobile.wireless_lockdown", "EnableWifiConnections", plist_new_bool(1));
        plist_t name = NULL, model = NULL;
        lockdownd_get_value(client, NULL, "DeviceName", &name);
        lockdownd_get_value(client, NULL, "ProductType", &model);
        char *nameStr = GetString(name), *modelStr = GetString(model);
        if (nameStr) RememberDevice(udid, nameStr, modelStr);
        free(nameStr); free(modelStr);
        plist_free(name); plist_free(model);
        lockdownd_client_free(client);
    }
    idevice_free(device);

    Status("working", "Looking for the iPhone on the Wi‑Fi network…");
    char one[1][64];
    snprintf(one[0], 64, "%s", udid);
    FixMACs(one, 1);
    Status("done", "Done. You can unplug the cable; the iPhone will show up in the widget in a few minutes.");
}

static void CommandUnpair(const char *udid) {
    char path[256];
    snprintf(path, sizeof(path), kLockdownDir "/%s.plist", udid);
    if (strchr(udid, '/') || access(path, F_OK) != 0) {
        Status("error", "That device is no longer paired.");
        return;
    }
    Status("working", "Desvinculando…");
    idevice_t device = NULL;
    lockdownd_client_t client = NULL;
    if (idevice_new_with_options(&device, udid, IDEVICE_LOOKUP_USBMUX | IDEVICE_LOOKUP_NETWORK) == IDEVICE_E_SUCCESS) {
        if (lockdownd_client_new(device, &client, "abidevice") == LOCKDOWN_E_SUCCESS) {
            lockdownd_unpair(client, NULL);
            lockdownd_client_free(client);
        }
        idevice_free(device);
    }
    unlink(path);
    for (int i = 0; i < gOnlineCount; i++) if (strcmp(gOnline[i], udid) == 0) gOnline[i][0] = 0;
    RestartUsbmuxd();
    Status("done", "Equipo desvinculado.");
}

static void RunQueue(void) {
    DIR *dir = opendir(kQueueDir);
    if (!dir) return;
    char commands[8][256];
    int n = 0;
    struct dirent *e;
    while ((e = readdir(dir)) && n < 8) {
        if (e->d_name[0] == '.') continue;
        char path[512];
        snprintf(path, sizeof(path), kQueueDir "/%s", e->d_name);
        FILE *f = fopen(path, "r");
        commands[n][0] = 0;
        if (f) {
            if (fgets(commands[n], sizeof(commands[n]), f)) commands[n][strcspn(commands[n], "\r\n")] = 0;
            fclose(f);
        }
        unlink(path);
        if (commands[n][0]) n++;
    }
    closedir(dir);

    // The "online" list from the previous reading.
    plist_t old = ReadPlistFile(kStatusPath);
    plist_t list = old ? plist_dict_get_item(old, "Paired") : NULL;
    for (uint32_t i = 0; list && i < plist_array_get_size(list) && gOnlineCount < 32; i++) {
        plist_t item = plist_array_get_item(list, i);
        if (!GetBool(plist_dict_get_item(item, "Online"))) continue;
        char *udid = GetString(plist_dict_get_item(item, "UDID"));
        if (udid) snprintf(gOnline[gOnlineCount++], 64, "%s", udid);
        free(udid);
    }
    plist_free(old);

    for (int i = 0; i < n; i++) {
        fprintf(stderr, "orden: %s\n", commands[i]);
        if (strcmp(commands[i], "pair") == 0) { gOperation = "pair"; CommandPair(); }
        else if (strncmp(commands[i], "unpair ", 7) == 0) { gOperation = "unpair"; CommandUnpair(commands[i] + 7); }
        else if (strcmp(commands[i], "status") == 0) Status("idle", "");
    }
}

// Reading iPhones over Wi-Fi is only useful on an iPad (an iPhone already shows its own watch).
static int IsIPad(void) {
    char machine[64] = "";
    size_t size = sizeof(machine);
    sysctlbyname("hw.machine", machine, &size, NULL, 0);
    return strncmp(machine, "iPad", 4) == 0;
}

int main(int argc, char **argv) {
    gOut = stdout;
    if (argc > 1 && strcmp(argv[1], "--queue") == 0) {
    // Pairing waits for the user to tap “Trust”: allow more time.
        alarm(240);
        EnsureStateDir();
        RunQueue();
        return 0;
    }

    // Never hang: launchd runs it again in 2 minutes.
    alarm(90);
    if (!PrefEnabled("WifiEnabled") || !IsIPad()) return 0;
    // With a path argument, write there (atomically) instead of to standard output.
    char tmpPath[1024] = "";
    if (argc > 1) {
        snprintf(tmpPath, sizeof(tmpPath), "%s.tmp", argv[1]);
        if (!freopen(tmpPath, "w", stdout)) return 1;
    }
    idevice_info_t *devices = NULL;
    int count = 0;
    if (idevice_get_device_list_extended(&devices, &count) != IDEVICE_E_SUCCESS) {
        if (!RestartUsbmuxd() || idevice_get_device_list_extended(&devices, &count) != IDEVICE_E_SUCCESS) return 1;
    }
    for (int i = 0; i < count; i++) {
        if (devices[i]->conn_type != CONNECTION_NETWORK) continue;
        if (ReadDevice(devices[i]->udid, IDEVICE_LOOKUP_NETWORK) && gOnlineCount < 32)
            snprintf(gOnline[gOnlineCount++], 64, "%s", devices[i]->udid);
    }
    idevice_device_list_extended_free(devices);
    if (argc > 1) {
        fclose(stdout);
        chmod(tmpPath, 0644);
        rename(tmpPath, argv[1]);
    }

    // Paired devices that don't show up over Wi‑Fi: their private MAC may have changed
    // (another network, or "rotate address"). Retried at most every 10 minutes.
    char missing[32][64];
    int missingCount = 0;
    char udids[32][64];
    int recordCount = ListPairRecords(udids, 32);
    for (int i = 0; i < recordCount; i++) {
        int online = 0;
        for (int j = 0; j < gOnlineCount; j++) if (strcmp(gOnline[j], udids[i]) == 0) online = 1;
        char *name = online ? NULL : PairedName(udids[i]);
        if (name) snprintf(missing[missingCount++], 64, "%s", udids[i]);
        free(name);
    }
    struct stat st;
    if (missingCount && (stat(kFixmacStamp, &st) != 0 || time(NULL) - st.st_mtime > 600)) {
        EnsureStateDir();
        FILE *stamp = fopen(kFixmacStamp, "w");
        if (stamp) fclose(stamp);
        FixMACs(missing, missingCount);
    }
    WriteStatus("idle", "", gOnline, gOnlineCount);
    return 0;
}
