#import "BarSwipe.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Shared/Player/PlayerState.h"

@implementation SGRBarSwipe (NativeArtwork)
- (SGRBarCoverOwnership)ownershipOf:(UIImageView *)host forTrack:(SPTPlayerTrack *)track {
    NSString *digest = SGAlbumCoverDigest(host.image);
    if (digest) {
        // Native artwork can arrive after the track. Recheck the live digest
        // and custom selection each time, but parse each metadata snapshot once.
        NSDictionary *metadata = track.metadata;
        if (metadata != _coverMetadata && ![_coverMetadata isEqual:metadata]) {
            _coverMetadata = [metadata copy];
            _coverKeys = SGAlbumCoverMetadataKeys(_coverMetadata);
        }
        if ([_coverKeys containsObject:digest]) return SGRBarCoverOwned;
    }
    if (SGAlbumCoverShowsSelection(host, [track.URI description], SGTrackAlbumURI(track))) return SGRBarCoverOwned;
    return digest ? SGRBarCoverMismatch : SGRBarCoverUntagged;
}
@end
