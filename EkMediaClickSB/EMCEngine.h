// EkMedia Click iOS - kaydedici ve oynatici (Android Recorder.kt / Player.kt karsiligi)
#import "EMCModels.h"

@interface EMCOverlayWindow : UIWindow
@property (nonatomic) BOOL emcIgnoresHitTest;   // YES: dokunuslar alttaki uygulamaya gecer
- (instancetype)initEMCWithFrame:(CGRect)frame level:(CGFloat)level;
@end

@interface EMCRecorder : NSObject
@property (nonatomic, readonly) EMCRecordMode mode;
@property (nonatomic, readonly) NSUInteger stepCount;
@property (nonatomic, copy) void (^onChange)(void);
- (instancetype)initWithMode:(EMCRecordMode)mode;
- (void)start;
- (NSArray<EMCStep *> *)stop;
- (void)onAgentEvent:(NSDictionary *)evt;
@end

@protocol EMCPlayerDelegate <NSObject>
- (void)playerProgress:(NSString *)text;           // main thread
- (void)playerFinished:(NSString *)error rounds:(int)rounds cancelled:(BOOL)cancelled;   // main thread
- (void)playerNeedsBubbleHidden:(BOOL)hidden forPoint:(CGPoint)p;   // main thread'de senkron cagrilir
@end

@interface EMCPlayer : NSObject
@property (nonatomic, readonly) EMCMacro *macro;
@property (nonatomic, readonly) int completedRounds;
@property (nonatomic, weak) id<EMCPlayerDelegate> delegate;
- (instancetype)initWithMacro:(EMCMacro *)m;
- (void)start;
- (void)cancel;
- (BOOL)isCancelled;
@end
