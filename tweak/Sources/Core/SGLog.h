#import <Foundation/Foundation.h>
#import <os/log.h>

// %{public}s so idevicesyslog on the Mac sees the text instead of <private>.
#if SG_DRIVER
// A build with the phone driver (FLEX builds, SG_DRIVER in tweak/Makefile) also keeps the last lines in
// memory, for the driver's log and wait commands (Diagnostics/Driver.m).
void SGLogRemember(NSString *line);
// The remembered lines numbered after `after`, oldest first, each {seq, t (seconds since 1970), text}.
NSArray<NSDictionary *> *SGLogRecent(uint64_t after);
uint64_t SGLogLastSeq(void);
#else
static inline void SGLogRemember(NSString *line) { (void)line; }
#endif

// Format once, outside the two expansions of the unified logging macro.
#define SGLog(fmt, ...) do { \
    NSString *sg_log_line_ = [NSString stringWithFormat:(fmt), ##__VA_ARGS__]; \
    os_log_with_type(OS_LOG_DEFAULT, OS_LOG_TYPE_DEFAULT, "[spotifyglass] %{public}s", sg_log_line_.UTF8String); \
    SGLogRemember(sg_log_line_); \
} while (0)

// Long dumps, split into numbered parts under the unified log's size cap.
void SGLogLong(NSString *tag, NSString *text);
// Main-thread only. Lazily creates the caller-owned set; inserts key and returns YES only the first time.
// Keep a separate set for each independent once-per-message domain.
BOOL SGLogFirst(NSMutableSet<NSString *> *__strong *logged, NSString *key);
// Keep fmt literal at the call site for compiler format checking; evaluate key exactly once.
#define SGLogOnce(logged, key, fmt) do { \
    NSString *sg_once_key_ = (key); \
    if (SGLogFirst((logged), sg_once_key_)) SGLog(fmt, sg_once_key_); \
} while (0)
// Logs every class of the list that this Spotify does not have; a feature calls it from its %ctor.
void SGRequireClasses(NSArray<NSString *> *names);
