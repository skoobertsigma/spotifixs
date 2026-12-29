#import "PlaybackTools.h"
#import "Core/SGGlass.h"
#import "Core/SGLocalize.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/ListeningTools/ListeningTools.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SGPlayerClock.h"
#import "Shared/Player/DJQueue.h"
#import "Shared/QueuePresets/PresetStore.h"
#import "Shared/QueuePresets/PresetPlayback.h"

@interface SGPlaybackTool : SGModPage
@property (nonatomic, strong) SGAccountScope *account;
@property (nonatomic, strong) SPTPlayerState *snapshot;
@property (nonatomic) uint64_t source;
- (void)refresh;
- (void)render:(SPTPlayerState *)state;
- (BOOL)valid;
- (void)confirm:(NSString *)action message:(NSString *)message perform:(dispatch_block_t)perform;
- (void)failed;
@end

NSString *SGPlaybackDuration(double seconds);
NSString *SGPlaybackTime(NSDate *date);
NSString *SGPlaybackLabel(SPTPlayerTrack *track);
BOOL SGPlaybackReady(SPTPlayerState *state);
NSDictionary *SGPlaybackCapture(void);
void SGRememberQueueReplacement(NSDictionary *original);
