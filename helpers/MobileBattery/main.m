#import <Foundation/Foundation.h>
#include <libimobiledevice/companion_proxy.h>
#include <libimobiledevice/libimobiledevice.h>
#include <libimobiledevice/lockdown.h>
#include <plist/plist.h>
#include <usbmuxd.h>
#include <stdlib.h>

static const NSInteger kMaximumPhones = 8;
static const NSInteger kMaximumWatches = 8;

static NSString *StringFromPlist(plist_t node) {
    if (!node || plist_get_node_type(node) != PLIST_STRING) return nil;
    char *value = NULL;
    plist_get_string_val(node, &value);
    if (!value) return nil;
    NSString *result = [NSString stringWithUTF8String:value];
    free(value);
    if (result.length == 0 || result.length > 256) return nil;
    return result;
}

static NSNumber *PercentFromPlist(plist_t node) {
    if (!node) return nil;
    long value = -1;
    switch (plist_get_node_type(node)) {
        case PLIST_INT: {
            int64_t raw = 0;
            plist_get_int_val(node, &raw);
            value = (long)raw;
            break;
        }
        case PLIST_STRING: {
            char *text = NULL;
            plist_get_string_val(node, &text);
            if (!text) return nil;
            char *end = NULL;
            value = strtol(text, &end, 10);
            BOOL whole = end && end != text && *end == '\0';
            free(text);
            if (!whole) return nil;
            break;
        }
        default:
            return nil;
    }
    if (value < 0 || value > 100) return nil;
    return @(value);
}

static NSNumber *BoolFromPlist(plist_t node) {
    if (!node || plist_get_node_type(node) != PLIST_BOOLEAN) return nil;
    uint8_t value = 0;
    plist_get_bool_val(node, &value);
    // @YES/@NO stay JSON booleans. @(value != 0) becomes the number 1, which the app ignores.
    return value ? @YES : @NO;
}

static plist_t UnwrappedValue(plist_t node, const char *key) {
    if (!node) return NULL;
    if (key && plist_get_node_type(node) == PLIST_DICT) {
        plist_t inner = plist_dict_get_item(node, key);
        if (inner) return inner;
    }
    return node;
}

static plist_t LockdownValue(lockdownd_client_t client, const char *domain, const char *key) {
    plist_t node = NULL;
    if (lockdownd_get_value(client, domain, key, &node) != LOCKDOWN_E_SUCCESS) {
        plist_free(node);
        return NULL;
    }
    return node;
}

static BOOL CopyHostID(NSString *udid, NSString **hostID, NSString **reason) {
    char *recordData = NULL;
    uint32_t recordSize = 0;
    if (usbmuxd_read_pair_record(udid.UTF8String, &recordData, &recordSize) != 0 || !recordData || recordSize == 0) {
        free(recordData);
        *reason = @"trust-required";
        return NO;
    }
    plist_t record = NULL;
    plist_err_t parsed = plist_from_memory(recordData, recordSize, &record, NULL);
    free(recordData);
    if (parsed != PLIST_ERR_SUCCESS || !record || plist_get_node_type(record) != PLIST_DICT) {
        plist_free(record);
        *reason = @"trust-required";
        return NO;
    }
    NSString *host = StringFromPlist(plist_dict_get_item(record, "HostID"));
    NSString *recordBUID = StringFromPlist(plist_dict_get_item(record, "SystemBUID"));
    plist_free(record);

    char *systemBUID = NULL;
    int buidStatus = usbmuxd_read_buid(&systemBUID);
    NSString *daemonBUID = systemBUID ? [NSString stringWithUTF8String:systemBUID] : nil;
    free(systemBUID);
    if (host.length == 0 || recordBUID.length == 0 || buidStatus != 0 || ![recordBUID isEqualToString:daemonBUID]) {
        *reason = @"host-identity-missing";
        return NO;
    }
    *hostID = host;
    return YES;
}

static BOOL ClassIs(NSString *deviceClass, NSString *name) {
    return deviceClass && [deviceClass caseInsensitiveCompare:name] == NSOrderedSame;
}

static NSString *MobileKind(NSString *deviceClass, NSString *productType) {
    if (ClassIs(deviceClass, @"iPhone") || [productType hasPrefix:@"iPhone"]) return @"phone";
    if (ClassIs(deviceClass, @"iPad") || [productType hasPrefix:@"iPad"]) return @"pad";
    if (ClassIs(deviceClass, @"iPod") || [productType hasPrefix:@"iPod"]) return @"pod";
    if (ClassIs(deviceClass, @"Watch") || [productType hasPrefix:@"Watch"]) return @"watch";
    if (ClassIs(deviceClass, @"RealityDevice") || ClassIs(deviceClass, @"AppleVision")
        || [productType hasPrefix:@"Reality"] || [productType hasPrefix:@"AppleVision"]) {
        return @"vision";
    }
    return nil;
}

static companion_proxy_client_t OpenCompanion(idevice_t device, lockdownd_client_t lockdown) {
    lockdownd_service_descriptor_t service = NULL;
    if (lockdownd_start_service(lockdown, COMPANION_PROXY_SERVICE_NAME, &service) != LOCKDOWN_E_SUCCESS || !service) {
        lockdownd_service_descriptor_free(service);
        return NULL;
    }
    companion_proxy_client_t client = NULL;
    companion_proxy_error_t status = companion_proxy_client_new(device, service, &client);
    lockdownd_service_descriptor_free(service);
    if (status != COMPANION_PROXY_E_SUCCESS) {
        if (client) companion_proxy_client_free(client);
        return NULL;
    }
    return client;
}

static NSArray<NSString *> *WatchIdentifiers(idevice_t device, lockdownd_client_t lockdown) {
    companion_proxy_client_t client = OpenCompanion(device, lockdown);
    if (!client) return @[];
    plist_t registry = NULL;
    companion_proxy_error_t status = companion_proxy_get_device_registry(client, &registry);
    companion_proxy_client_free(client);
    if (status == COMPANION_PROXY_E_NO_DEVICES || status != COMPANION_PROXY_E_SUCCESS || !registry) {
        plist_free(registry);
        return @[];
    }
    NSMutableArray<NSString *> *identifiers = [NSMutableArray array];
    if (plist_get_node_type(registry) == PLIST_ARRAY) {
        uint32_t count = plist_array_get_size(registry);
        for (uint32_t index = 0; index < count && identifiers.count < kMaximumWatches; index++) {
            NSString *identifier = StringFromPlist(plist_array_get_item(registry, index));
            if (identifier) [identifiers addObject:identifier];
        }
    }
    plist_free(registry);
    return identifiers;
}

static plist_t CompanionValue(idevice_t device, lockdownd_client_t lockdown, NSString *watchID, const char *key) {
    companion_proxy_client_t client = OpenCompanion(device, lockdown);
    if (!client) return NULL;
    plist_t response = NULL;
    companion_proxy_error_t status = companion_proxy_get_value_from_registry(client, watchID.UTF8String, key, &response);
    companion_proxy_client_free(client);
    if (status != COMPANION_PROXY_E_SUCCESS) {
        plist_free(response);
        return NULL;
    }
    return response;
}

static void ReadWatch(idevice_t device, lockdownd_client_t lockdown, NSString *phoneID, NSString *watchID, NSMutableArray *devices) {
    plist_t percentNode = CompanionValue(device, lockdown, watchID, "BatteryCurrentCapacity");
    NSNumber *percent = PercentFromPlist(UnwrappedValue(percentNode, "BatteryCurrentCapacity"));
    plist_free(percentNode);
    if (!percent) return;

    plist_t nameNode = CompanionValue(device, lockdown, watchID, "DeviceName");
    NSString *name = StringFromPlist(UnwrappedValue(nameNode, "DeviceName"));
    plist_free(nameNode);
    plist_t typeNode = CompanionValue(device, lockdown, watchID, "ProductType");
    NSString *productType = StringFromPlist(UnwrappedValue(typeNode, "ProductType"));
    plist_free(typeNode);
    NSString *kind = @"watch";
    if (productType.length > 0) kind = MobileKind(nil, productType) ?: @"device";

    plist_t chargingNode = CompanionValue(device, lockdown, watchID, "BatteryIsCharging");
    NSNumber *charging = BoolFromPlist(UnwrappedValue(chargingNode, "BatteryIsCharging"));
    plist_free(chargingNode);
    if (!charging) {
        plist_t alternate = CompanionValue(device, lockdown, watchID, "IsCharging");
        charging = BoolFromPlist(UnwrappedValue(alternate, "IsCharging"));
        plist_free(alternate);
    }
    plist_t externalNode = CompanionValue(device, lockdown, watchID, "ExternalConnected");
    NSNumber *external = BoolFromPlist(UnwrappedValue(externalNode, "ExternalConnected"));
    plist_free(externalNode);
    plist_t fullNode = CompanionValue(device, lockdown, watchID, "FullyCharged");
    NSNumber *fullyCharged = BoolFromPlist(UnwrappedValue(fullNode, "FullyCharged"));
    plist_free(fullNode);

    NSMutableDictionary *watch = [NSMutableDictionary dictionary];
    watch[@"id"] = [NSString stringWithFormat:@"%@/%@", phoneID, watchID];
    watch[@"kind"] = kind;
    watch[@"percent"] = percent;
    watch[@"charging"] = charging ?: @NO;
    watch[@"external"] = external ?: @NO;
    watch[@"fullyCharged"] = fullyCharged ?: @NO;
    if (name) watch[@"name"] = name;
    [devices addObject:watch];
}

static void ReadPhone(NSString *udid, enum idevice_connection_type connection, NSMutableArray *devices, NSMutableArray *unavailable) {
    NSString *reason = nil;
    NSString *hostID = nil;
    if (!CopyHostID(udid, &hostID, &reason)) {
        [unavailable addObject:@{@"id": udid, @"reason": reason ?: @"trust-required"}];
        return;
    }

    enum idevice_options options = connection == CONNECTION_NETWORK ? IDEVICE_LOOKUP_NETWORK : IDEVICE_LOOKUP_USBMUX;
    idevice_t device = NULL;
    lockdownd_client_t lockdown = NULL;
    char *sessionID = NULL;
    NSString *deviceClass = nil;
    NSString *productType = nil;
    NSString *name = nil;
    NSString *kind = nil;
    NSNumber *percent = nil;
    NSNumber *charging = nil;
    NSNumber *external = nil;
    NSNumber *fullyCharged = nil;
    plist_t classNode = NULL;
    plist_t modelNode = NULL;
    plist_t nameNode = NULL;
    plist_t percentNode = NULL;
    plist_t chargingNode = NULL;
    plist_t externalNode = NULL;
    plist_t fullNode = NULL;
    if (idevice_new_with_options(&device, udid.UTF8String, options) != IDEVICE_E_SUCCESS || !device) goto cleanup;
    if (lockdownd_client_new(device, &lockdown, "MacPowerMobileBattery") != LOCKDOWN_E_SUCCESS || !lockdown) goto cleanup;
    if (lockdownd_start_session(lockdown, hostID.UTF8String, &sessionID, NULL) != LOCKDOWN_E_SUCCESS) goto cleanup;

    classNode = LockdownValue(lockdown, NULL, "DeviceClass");
    deviceClass = StringFromPlist(classNode);
    plist_free(classNode);
    classNode = NULL;
    modelNode = LockdownValue(lockdown, NULL, "ProductType");
    productType = StringFromPlist(modelNode);
    plist_free(modelNode);
    modelNode = NULL;
    kind = MobileKind(deviceClass, productType);

    nameNode = LockdownValue(lockdown, NULL, "DeviceName");
    name = StringFromPlist(nameNode);
    plist_free(nameNode);
    nameNode = NULL;
    percentNode = LockdownValue(lockdown, "com.apple.mobile.battery", "BatteryCurrentCapacity");
    percent = PercentFromPlist(percentNode);
    plist_free(percentNode);
    percentNode = NULL;
    chargingNode = LockdownValue(lockdown, "com.apple.mobile.battery", "BatteryIsCharging");
    charging = BoolFromPlist(chargingNode);
    plist_free(chargingNode);
    chargingNode = NULL;
    externalNode = LockdownValue(lockdown, "com.apple.mobile.battery", "ExternalConnected");
    external = BoolFromPlist(externalNode);
    plist_free(externalNode);
    externalNode = NULL;
    if (!charging) {
        chargingNode = LockdownValue(lockdown, "com.apple.mobile.battery", "IsCharging");
        charging = BoolFromPlist(chargingNode);
        plist_free(chargingNode);
        chargingNode = NULL;
    }
    fullNode = LockdownValue(lockdown, "com.apple.mobile.battery", "FullyCharged");
    fullyCharged = BoolFromPlist(fullNode);
    plist_free(fullNode);
    fullNode = NULL;

    if (percent) {
        NSMutableDictionary *phone = [NSMutableDictionary dictionary];
        phone[@"id"] = udid;
        phone[@"kind"] = kind ?: @"device";
        phone[@"percent"] = percent;
        phone[@"charging"] = charging ?: @NO;
        phone[@"external"] = external ?: @NO;
        phone[@"fullyCharged"] = fullyCharged ?: @NO;
        if (name) phone[@"name"] = name;
        [devices addObject:phone];
    }

    // A Watch is paired to an iPhone. The iPad session does not own that registry.
    if ([kind isEqualToString:@"phone"]) {
        for (NSString *watchID in WatchIdentifiers(device, lockdown)) {
            ReadWatch(device, lockdown, udid, watchID, devices);
        }
    }

cleanup:
    if (sessionID) {
        lockdownd_stop_session(lockdown, sessionID);
        free(sessionID);
    }
    if (lockdown) lockdownd_client_free(lockdown);
    if (device) idevice_free(device);
}

int main(void) {
    @autoreleasepool {
        idevice_info_t *listed = NULL;
        int count = 0;
        NSMutableDictionary<NSString *, NSNumber *> *routes = [NSMutableDictionary dictionary];
        if (idevice_get_device_list_extended(&listed, &count) == IDEVICE_E_SUCCESS && listed) {
            for (int index = 0; index < count; index++) {
                idevice_info_t entry = listed[index];
                if (!entry || !entry->udid || entry->udid[0] == '\0') continue;
                NSString *udid = [NSString stringWithUTF8String:entry->udid];
                if (udid.length == 0 || udid.length > 128) continue;
                NSNumber *existing = routes[udid];
                if (existing && existing.intValue != CONNECTION_NETWORK) continue;
                routes[udid] = @(entry->conn_type);
            }
        }
        idevice_device_list_extended_free(listed);

        NSMutableArray *devices = [NSMutableArray array];
        NSMutableArray *unavailable = [NSMutableArray array];
        NSArray<NSString *> *udids = [routes.allKeys sortedArrayUsingSelector:@selector(compare:)];
        NSInteger read = 0;
        for (NSString *udid in udids) {
            if (read >= kMaximumPhones) break;
            read += 1;
            enum idevice_connection_type connection = (enum idevice_connection_type)routes[udid].intValue;
            ReadPhone(udid, connection, devices, unavailable);
        }

        NSDictionary *payload = @{
            @"schemaVersion": @1,
            @"devices": devices,
            @"unavailable": unavailable,
        };
        NSData *json = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
        if (!json) return 1;
        fwrite(json.bytes, 1, json.length, stdout);
        fputc('\n', stdout);
        return 0;
    }
}
