#import "SGOptionalWork.h"
#import "SGLog.h"
#import "SGPrefs.h"
#import <Network/Network.h>
#import <os/lock.h>
#import <stdatomic.h>

// This Core source owns its framework dependency, including in standalone host checks.
__asm__(".linker_option \"-framework\", \"Network\"");

typedef struct {
    BOOL known;
    nw_path_status_t status;
    BOOL constrained;
    BOOL expensive;
} SGOptionalNetwork;

static os_unfair_lock sg_networkLock = OS_UNFAIR_LOCK_INIT;
static SGOptionalNetwork sg_network;
static nw_path_monitor_t sg_monitor;
// The same path in one word, for SGOptionalWorkPath: read without the lock.
enum { kPathKnown = 1, kPathSatisfied = 2, kPathConstrained = 4, kPathExpensive = 8 };
static _Atomic uint32_t sg_pathBits;
NSNotificationName const SGOptionalWorkPathChanged = @"spotifyglass.optional-work.pathChanged";

static void startMonitor(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sg_monitor = nw_path_monitor_create();
        nw_path_monitor_set_queue(sg_monitor, dispatch_queue_create("spotifyglass.optional-work.network", DISPATCH_QUEUE_SERIAL));
        nw_path_monitor_set_update_handler(sg_monitor, ^(nw_path_t path) {
            SGOptionalNetwork network = {
                YES,
                nw_path_get_status(path),
                nw_path_is_constrained(path),
                nw_path_is_expensive(path),
            };
            atomic_store(&sg_pathBits, kPathKnown | (network.status == nw_path_status_satisfied ? kPathSatisfied : 0)
                                           | (network.constrained ? kPathConstrained : 0) | (network.expensive ? kPathExpensive : 0));
            os_unfair_lock_lock(&sg_networkLock);
            BOOL changed = !sg_network.known || network.status != sg_network.status ||
                network.constrained != sg_network.constrained || network.expensive != sg_network.expensive;
            sg_network = network;
            os_unfair_lock_unlock(&sg_networkLock);
            if (changed) [NSNotificationCenter.defaultCenter postNotificationName:SGOptionalWorkPathChanged object:nil];
        });
        nw_path_monitor_start(sg_monitor);
    });
}

static SGOptionalNetwork networkNow(void) {
    startMonitor();
    os_unfair_lock_lock(&sg_networkLock);
    SGOptionalNetwork network = sg_network;
    os_unfair_lock_unlock(&sg_networkLock);
    return network;
}

SGNetworkPath SGOptionalWorkPath(void) {
    startMonitor();
    uint32_t bits = atomic_load(&sg_pathBits);
    return (SGNetworkPath){(bits & kPathKnown) != 0, (bits & kPathSatisfied) != 0, (bits & kPathConstrained) != 0,
                           (bits & kPathExpensive) != 0};
}

BOOL SGOptionalWorkPathKnownUnsatisfied(void) {
    SGOptionalNetwork network = networkNow();
    return network.known && network.status == nw_path_status_unsatisfied;
}

SGOptionalWorkReason SGOptionalWorkPowerReason(BOOL lowPower, NSProcessInfoThermalState thermal) {
    if (lowPower) return SGOptionalWorkLowPower;
    if (thermal >= NSProcessInfoThermalStateSerious) return SGOptionalWorkHeat;
    return SGOptionalWorkAllowed;
}

SGOptionalWorkReason SGOptionalWorkReasonForInputs(BOOL lowPower, NSProcessInfoThermalState thermal,
                                                  BOOL pathSatisfied, BOOL constrained, BOOL expensive,
                                                  BOOL allowsExpensive) {
    SGOptionalWorkReason power = SGOptionalWorkPowerReason(lowPower, thermal);
    if (power != SGOptionalWorkAllowed) return power;
    // Defer speculative loads before heat reaches the threshold for current lyric retries.
    if (thermal >= NSProcessInfoThermalStateFair) return SGOptionalWorkHeat;
    if (!pathSatisfied) return SGOptionalWorkNoPath;
    if (constrained) return SGOptionalWorkConstrained;
    if (expensive && !allowsExpensive) return SGOptionalWorkExpensive;
    return SGOptionalWorkAllowed;
}

BOOL SGOptionalWorkMayRun(BOOL allowsExpensive) {
    if (!SGEnabled(SGKeyLoadAhead)) return NO;
    SGOptionalNetwork network = networkNow();
    NSProcessInfo *process = NSProcessInfo.processInfo;
    SGOptionalWorkReason reason = SGOptionalWorkReasonForInputs(process.lowPowerModeEnabled, process.thermalState,
                                                               network.status == nw_path_status_satisfied,
                                                               network.constrained, network.expensive,
                                                               allowsExpensive);
    if (reason == SGOptionalWorkAllowed) return YES;
    NSString *message;
    switch (reason) {
        case SGOptionalWorkLowPower: message = @"Low Power Mode"; break;
        case SGOptionalWorkHeat: message = @"device warming up"; break;
        case SGOptionalWorkNoPath: message = @"network path unavailable"; break;
        case SGOptionalWorkConstrained: message = @"Low Data Mode"; break;
        case SGOptionalWorkExpensive: message = @"expensive network"; break;
        case SGOptionalWorkAllowed: return YES;
    }
    // SGLogOnce owns a main-thread-only set. Never make an asking queue wait for main.
    dispatch_async(dispatch_get_main_queue(), ^{
        static NSMutableSet<NSString *> *logged;
        SGLogOnce(&logged, message, @"optional advance work skipped: %@");
    });
    return NO;
}
