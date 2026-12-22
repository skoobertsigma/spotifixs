#import "EchoStageVoice.h"
#import "EchoStage.h"
#import "MixDJVoice.h"
#import "EchoStageDSP.h"

// AVSpeechSynthesizer can deliver integer or float PCM. Keep a single, bounded
// mono source so both the recorded and device voices use the same point renderer.
static NSData *monoSamples(AVAudioPCMBuffer *buffer) {
    AVAudioFormat *format = buffer.format;
    unsigned count = buffer.frameLength, channels = format.channelCount;
    if (!count || channels < 1 || channels > 2 || !(format.sampleRate >= 8000 && format.sampleRate <= 96000)
        || count > format.sampleRate * 45) return nil;
    NSMutableData *out = [NSMutableData dataWithLength:count * sizeof(float)];
    float *mono = out.mutableBytes;
    float *const *f = buffer.floatChannelData;
    int16_t *const *s = buffer.int16ChannelData;
    int32_t *const *i = buffer.int32ChannelData;
    if (!mono || (!f && !s && !i)) return nil;
    for (unsigned channel = 0; channel < channels; channel++) {
        for (unsigned frame = 0; frame < count; frame++) {
            unsigned j = frame * buffer.stride;
            float value = f ? f[channel][j] : s ? s[channel][j] / 32768.f : i[channel][j] / 2147483648.f;
            mono[frame] += value / channels;
        }
    }
    return out;
}

// Decode a cached ElevenLabs clip away from the main and music threads.
// AVAudioFile needs a URL. Remove the temporary copy on every exit.
static AVAudioPCMBuffer *decode(NSData *recording) {
    NSURL *url = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:
                  [NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"mp3"]];
    @try {
        if (![recording writeToURL:url options:NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil]) return nil;
        AVAudioFile *file = [[AVAudioFile alloc] initForReading:url error:nil];
        AVAudioFramePosition frames = file.length;
        if (!file || frames <= 0 || frames > 45 * file.processingFormat.sampleRate ||
            file.processingFormat.sampleRate > 96000 || file.processingFormat.channelCount > 2) return nil;
        AVAudioPCMBuffer *pcm = [[AVAudioPCMBuffer alloc] initWithPCMFormat:file.processingFormat frameCapacity:(AVAudioFrameCount)frames];
        return pcm && [file readIntoBuffer:pcm error:nil] ? pcm : nil;
    } @catch (NSException *exception) {
        return nil;
    } @finally {
        [NSFileManager.defaultManager removeItemAtURL:url error:nil];
    }
}

@implementation SGEchoStageVoice {
    AVSpeechSynthesizer *_writer;
    AVAudioEngine *_engine;
    AVAudioEnvironmentNode *_space;
    AVAudioPlayerNode *_source;
    NSTimeInterval (^_ready)(void);
    void (^_done)(BOOL);
    NSTimer *_motion;
    BOOL _stageActive;
    float _fadeVolume;
    NSTimeInterval _end, _fadeStart, _fadeTime;
}

- (void)stop {
    _done = nil;
    if (_stageActive) {
        _stageActive = NO;
        [NSNotificationCenter.defaultCenter removeObserver:self name:SGEchoStageActivityChanged object:nil];
        SGEchoStageVoiceActive(NO);
    }
    _ready = nil;
    [_motion invalidate];
    _motion = nil;
    [_writer stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
    _writer = nil;
    [_source stop];
    [_engine stop];
    _source = nil;
    _space = nil;
    _engine = nil;
}

- (void)finish:(BOOL)played {
    void (^done)(BOOL) = _done;
    [self stop];
    if (done) done(played);
}

- (NSTimeInterval)remaining {
    return _end ? MAX(.01, _end - CACurrentMediaTime()) : 2;
}

- (void)fade:(NSTimeInterval)seconds {
    _fadeVolume = _source.volume;
    _fadeStart = CACurrentMediaTime();
    _fadeTime = seconds;
    if (_stageActive) [self syncMotion];
}

- (void)syncMotion {
    [self update];
    if (_source.volume == 0 || (!SGEchoVoiceTracking() && !_fadeTime)) {
        [_motion invalidate];
        _motion = nil;
    } else if (!_motion) {
        __weak typeof(self) weak = self;
        _motion = [NSTimer scheduledTimerWithTimeInterval:1.0 / 40 repeats:YES block:^(NSTimer *tick) {
            [weak update];
        }];
    }
}

- (void)activityChanged:(NSNotification *)note {
    if (_stageActive) [self syncMotion];
}

- (void)update {
    float angle = SGEchoVoiceAngle();
    _source.position = AVAudioMake3DPoint(sinf(angle), 0, -cosf(angle));
    if (_fadeTime > 0) {
        _source.volume = _fadeVolume * MAX(0, 1 - (CACurrentMediaTime() - _fadeStart) / _fadeTime);
        if (_source.volume == 0) {
            [_motion invalidate];
            _motion = nil;
        }
    }
}

- (void)begin:(NSData *)pcm rate:(double)rate {
    if (!_done || _engine) return;
    int venue = SGEchoVoiceVenue();
    if (!venue || !pcm.length || pcm.length % sizeof(float) || _fadeTime || !(rate >= 8000 && rate <= 96000)) {
        [self finish:_fadeTime > 0];
        return;
    }
    @try {
        AVAudioFormat *mono = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:rate channels:1];
        AVAudioFrameCount frames = (AVAudioFrameCount)(pcm.length / sizeof(float));
        AVAudioPCMBuffer *buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:mono frameCapacity:frames];
        if (!buffer.floatChannelData || !buffer.floatChannelData[0]) { [self finish:NO]; return; }
        buffer.frameLength = frames;
        memcpy(buffer.floatChannelData[0], pcm.bytes, pcm.length);
        _engine = [AVAudioEngine new];
        _source = [AVAudioPlayerNode new];
        _space = [AVAudioEnvironmentNode new];
        [_engine attachNode:_source];
        [_engine attachNode:_space];
        [_engine connect:_source to:_space format:mono];
        [_engine connect:_space to:_engine.mainMixerNode format:nil];
        _source.volume = SGMixDJVoiceGain();
        _source.sourceMode = AVAudio3DMixingSourceModePointSource;
        _source.renderingAlgorithm = AVAudio3DMixingRenderingAlgorithmHRTF;
        _space.reverbParameters.enable = YES;
        [_space.reverbParameters loadFactoryReverbPreset:venue == SGEchoFestival ? AVAudioUnitReverbPresetLargeHall :
            venue == SGEchoClub ? AVAudioUnitReverbPresetMediumRoom : AVAudioUnitReverbPresetSmallRoom];
        _source.reverbBlend = SGEchoSpace(venue).room;
        [self update];
        if (![_engine startAndReturnError:nil]) { [self finish:NO]; return; }
        __weak typeof(self) weak = self;
        [_source scheduleBuffer:buffer completionCallbackType:AVAudioPlayerNodeCompletionDataPlayedBack
              completionHandler:^(AVAudioPlayerNodeCompletionCallbackType type) {
            dispatch_async(dispatch_get_main_queue(), ^{ [weak finish:YES]; });
        }];
        // Starting the audio session can synchronously stop this announcement.
        NSTimeInterval (^ready)(void) = _ready;
        if (!_done || !ready) return;
        _ready = nil;
        NSTimeInterval wait = ready();
        if (!_done) return;
        _end = CACurrentMediaTime() + wait + frames / rate;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weak play];
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((wait + frames / rate + 2) * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ [weak finish:YES]; });
    } @catch (NSException *exception) {
        [self finish:NO];
    }
}

- (void)play {
    if (!_done) return;
    @try {
        if (!_engine.running) { [self finish:NO]; return; }
        _stageActive = YES;
        SGEchoStageVoiceActive(YES);
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(activityChanged:) name:SGEchoStageActivityChanged object:nil];
        [self syncMotion];
        [_source play];
    } @catch (NSException *exception) {
        [self finish:NO];
    }
}

- (void)prepare:(AVSpeechUtterance *)speech recording:(NSData *)recording
          ready:(NSTimeInterval (^)(void))ready done:(void (^)(BOOL))done {
    _ready = [ready copy];
    _done = [done copy];
    __weak typeof(self) weak = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        typeof(self) current = weak;
        if (current && current->_ready) [current finish:NO];
    });
    if (recording) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            AVAudioPCMBuffer *buffer = decode(recording);
            NSData *samples = monoSamples(buffer);
            double rate = buffer.format.sampleRate;
            dispatch_async(dispatch_get_main_queue(), ^{ [weak begin:samples rate:rate]; });
        });
        return;
    }
    NSMutableData *samples = [NSMutableData data];
    __block double rate = 0;
    _writer = [AVSpeechSynthesizer new];
    _writer.usesApplicationAudioSession = YES;
    @try {
        [_writer writeUtterance:[speech copy] toBufferCallback:^(AVAudioBuffer *audio) {
            AVAudioPCMBuffer *buffer = [audio isKindOfClass:AVAudioPCMBuffer.class] ? (AVAudioPCMBuffer *)audio : nil;
            NSData *chunk = monoSamples(buffer);
            double hz = buffer.format.sampleRate;
            BOOL end = buffer && !buffer.frameLength;
            dispatch_async(dispatch_get_main_queue(), ^{
                typeof(self) current = weak;
                if (!current || !current->_ready) return;
                if (end) { [current begin:samples rate:rate]; return; }
                if (!chunk || (rate && rate != hz) || samples.length + chunk.length > 45 * hz * sizeof(float)) {
                    [current finish:NO];
                    return;
                }
                rate = hz;
                [samples appendData:chunk];
            });
        }];
    } @catch (NSException *exception) {
        [self finish:NO];
    }
}
@end
