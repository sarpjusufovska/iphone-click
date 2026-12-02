// EkMedia Click iOS - ana denetleyici: yuzen baloncuk, panel, kayit/oynatma yasam dongusu
#import "EMCModels.h"
#import "EMCEngine.h"

@interface EMCController : NSObject <EMCPlayerDelegate>
+ (instancetype)shared;
- (void)boot;
- (BOOL)isRecording;
- (BOOL)isPlaying;
- (void)startRecording:(EMCRecordMode)mode;
- (void)stopRecording;
- (void)playMacro:(EMCMacro *)m;
- (void)stopPlaying;
- (void)openPanel;
- (void)closePanel;
- (void)toast:(NSString *)msg;
- (BOOL)handleVolumeDown;   // YES: tus olayi tuketildi (oynatma durduruldu)
@end
