// The DJ's voice list (MixDJVoicePicker.m): a sheet of its own rather than an action sheet, so a voice's whole name
// and what it sounds like are read on two lines, grouped as given. A tap chooses the voice and `chose` plays a
// sample; the row shows the sample playing (a sound wave in place of its check, a spinner while the sample is on its
// way), the sheet stays up for the next one to be tried, and Done closes it. Main thread only.
#import <UIKit/UIKit.h>

// `sections`: [{title (may be empty), items: [{id (absent for Automatic), name, detail}]}]. `current` is the id chosen,
// nil for Automatic.
void SGMixDJShowVoicePicker(NSString *note, NSArray<NSDictionary *> *sections, NSString *current, void (^chose)(NSString *identifier));
// A list that has to be loaded first (ElevenLabs'): the sheet comes up at once with `loading` and a spinner, and is
// filled in by SGMixDJVoicePickerFill, or says what went wrong in its place by SGMixDJVoicePickerFailed. Either does
// nothing once the sheet has been closed.
UIViewController *SGMixDJShowVoicePickerLoading(NSString *loading);
void SGMixDJVoicePickerFill(UIViewController *picker, NSString *note, NSArray<NSDictionary *> *sections, NSString *current,
                            void (^chose)(NSString *identifier));
void SGMixDJVoicePickerFailed(UIViewController *picker, NSString *message);
