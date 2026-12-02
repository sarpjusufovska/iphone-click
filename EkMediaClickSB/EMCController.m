#import "EMCController.h"
#import "EMCCore.h"
#import "EMCSystem.h"
#import "EMCPanel.h"
#import <QuartzCore/QuartzCore.h>

#define EMC_BUBBLE 56.0

#pragma mark - Baloncuk

@interface EMCBubbleView : UIView
@property (nonatomic, strong) UILabel *label;
@end

@implementation EMCBubbleView
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.layer.cornerRadius = f.size.width / 2;
        self.layer.borderWidth = 2;
        self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.85].CGColor;
        self.layer.shadowColor = UIColor.blackColor.CGColor;
        self.layer.shadowOpacity = 0.35;
        self.layer.shadowRadius = 4;
        self.layer.shadowOffset = CGSizeMake(0, 2);
        _label = [[UILabel alloc] initWithFrame:CGRectInset(self.bounds, 4, 4)];
        _label.textAlignment = NSTextAlignmentCenter;
        _label.textColor = UIColor.whiteColor;
        _label.font = [UIFont boldSystemFontOfSize:15];
        _label.adjustsFontSizeToFitWidth = YES;
        _label.minimumScaleFactor = 0.5;
        [self addSubview:_label];
    }
    return self;
}
@end

#pragma mark - Denetleyici

@implementation EMCController {
    EMCOverlayWindow *_bubbleWin, *_toastWin, *_panelWin;
    EMCBubbleView *_bubble;
    UILabel *_toastLabel;
    EMCPanelVC *_panel;
    EMCRecorder *_rec;
    EMCPlayer *_player;
    NSString *_progress;
    BOOL _booted, _bubbleTempHidden;
    NSUInteger _toastGen;
}

+ (instancetype)shared {
    static EMCController *c; static dispatch_once_t once;
    dispatch_once(&once, ^{ c = [self new]; });
    return c;
}

- (BOOL)isRecording { return _rec != nil; }
- (BOOL)isPlaying { return _player != nil; }

- (void)boot {
    if (_booted) return;
    _booted = YES;
    [EMCIPC setup];
    __weak EMCController *ws = self;
    EMCIPC.eventHandler = ^(NSDictionary *evt) { EMCController *s = ws; if (s) [s->_rec onAgentEvent:evt]; };
    [EMCStore shared];

    CGRect scr = UIScreen.mainScreen.bounds;
    CGPoint pos = EMCPrefs.shared.bubblePos;
    if (pos.x < 0 || pos.x > scr.size.width - EMC_BUBBLE) pos.x = scr.size.width - EMC_BUBBLE - 6;
    if (pos.y < 20 || pos.y > scr.size.height - EMC_BUBBLE) pos.y = 300;

    _bubbleWin = [[EMCOverlayWindow alloc] initEMCWithFrame:CGRectMake(pos.x, pos.y, EMC_BUBBLE, EMC_BUBBLE)
                                                      level:UIWindowLevelStatusBar + 1000];
    _bubble = [[EMCBubbleView alloc] initWithFrame:CGRectMake(0, 0, EMC_BUBBLE, EMC_BUBBLE)];
    UIViewController *bvc = [UIViewController new];
    bvc.view = [[UIView alloc] initWithFrame:_bubble.bounds];
    [bvc.view addSubview:_bubble];
    _bubbleWin.rootViewController = bvc;
    [_bubble addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(bubbleTap)]];
    [_bubble addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(bubblePan:)]];
    _bubbleWin.hidden = NO;   // makeKeyAndVisible DEGIL: baloncuk klavye odagini calmasin

    _toastWin = [[EMCOverlayWindow alloc] initEMCWithFrame:CGRectMake(16, 44, scr.size.width - 32, 72)
                                                     level:UIWindowLevelStatusBar + 1001];
    _toastWin.emcIgnoresHitTest = YES;
    _toastWin.userInteractionEnabled = NO;
    _toastLabel = [[UILabel alloc] initWithFrame:_toastWin.bounds];
    _toastLabel.numberOfLines = 3;
    _toastLabel.textAlignment = NSTextAlignmentCenter;
    _toastLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    _toastLabel.textColor = UIColor.whiteColor;
    _toastLabel.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.88];
    _toastLabel.layer.cornerRadius = 14;
    _toastLabel.clipsToBounds = YES;
    UIViewController *tvc = [UIViewController new];
    tvc.view = [[UIView alloc] initWithFrame:_toastWin.bounds];
    [tvc.view addSubview:_toastLabel];
    _toastWin.rootViewController = tvc;
    _toastWin.hidden = YES;

    [self refreshBubble];
    if (![EMCTouch available]) [self toast:@"EkMedia Click: dokunma motoru açılamadı (IOHID). Günlüğe bakın."];
    NSLog(@"[EkMediaClick] hazir, %lu kayit", (unsigned long)EMCStore.shared.macros.count);
}

#pragma mark baloncuk

- (void)refreshBubble {
    UIColor *bg; NSString *txt;
    if (_rec) {
        bg = [UIColor colorWithRed:0.88 green:0.16 blue:0.22 alpha:0.95];
        txt = [NSString stringWithFormat:@"● %lu", (unsigned long)_rec.stepCount];
    } else if (_player) {
        bg = [UIColor colorWithRed:0.10 green:0.62 blue:0.32 alpha:0.95];
        txt = _progress.length ? _progress : @"■";
    } else {
        bg = [UIColor colorWithRed:0.10 green:0.42 blue:0.95 alpha:0.92];
        txt = @"EK";
    }
    _bubble.backgroundColor = bg;
    _bubble.label.text = txt;
}

- (void)bubbleTap {
    if (_rec) [self stopRecording];
    else if (_player) [self stopPlaying];
    else [self openPanel];
}

- (void)bubblePan:(UIPanGestureRecognizer *)g {
    CGRect scr = UIScreen.mainScreen.bounds;
    CGPoint t = [g translationInView:nil];
    [g setTranslation:CGPointZero inView:nil];
    CGRect f = _bubbleWin.frame;
    f.origin.x = MIN(MAX(0, f.origin.x + t.x), scr.size.width - EMC_BUBBLE);
    f.origin.y = MIN(MAX(20, f.origin.y + t.y), scr.size.height - EMC_BUBBLE);
    if (g.state == UIGestureRecognizerStateEnded || g.state == UIGestureRecognizerStateCancelled) {
        f.origin.x = (f.origin.x + EMC_BUBBLE / 2 < scr.size.width / 2) ? 6 : scr.size.width - EMC_BUBBLE - 6;   // kenara yapis
        [UIView animateWithDuration:0.2 animations:^{ self->_bubbleWin.frame = f; }];
        EMCPrefs.shared.bubblePos = f.origin;
    } else {
        _bubbleWin.frame = f;
    }
}

#pragma mark kayit

- (void)startRecording:(EMCRecordMode)mode {
    if (_rec || _player) return;
    [self closePanel];
    _rec = [[EMCRecorder alloc] initWithMode:mode];
    __weak EMCController *ws = self;
    _rec.onChange = ^{ [ws refreshBubble]; };
    [_rec start];
    [self refreshBubble];
    [self toast:mode == EMCRecordModeSmart
        ? @"Akıllı kayıt başladı. Normal kullan; yazdıkların da kaydedilir. Bitirmek için baloncuğa dokun."
        : @"Dokunma kaydı başladı. Bitirmek için baloncuğa dokun."];
}

- (void)stopRecording {
    if (!_rec) return;
    EMCRecordMode mode = _rec.mode;
    NSArray<EMCStep *> *steps = [_rec stop];
    _rec = nil;
    [self refreshBubble];
    if (!steps.count) { [self toast:@"Kayıt boş, kaydedilmedi."]; return; }
    [self openPanel];
    [_panel askSaveSteps:steps mode:mode];
}

#pragma mark oynatma

- (void)playMacro:(EMCMacro *)m {
    if (_player || _rec || !m) return;
    [self closePanel];
    _progress = nil;
    _player = [[EMCPlayer alloc] initWithMacro:m];
    _player.delegate = self;
    [_player start];
    [self refreshBubble];
}

- (void)stopPlaying {
    [_player cancel];
}

- (BOOL)handleVolumeDown {
    if (_player && EMCPrefs.shared.volumeStop) { [self stopPlaying]; return YES; }
    return NO;
}

- (void)playerProgress:(NSString *)text {
    _progress = text;
    [self refreshBubble];
}

- (void)playerFinished:(NSString *)error rounds:(int)rounds cancelled:(BOOL)cancelled {
    _player = nil;
    _progress = nil;
    if (_bubbleTempHidden) { _bubbleWin.hidden = NO; _bubbleTempHidden = NO; }
    [self refreshBubble];
    if (cancelled) [self toast:[NSString stringWithFormat:@"Durduruldu (%d tur tamamlandı)", rounds]];
    else if (error) [self toast:[@"Durdu: " stringByAppendingString:error]];
    else [self toast:[NSString stringWithFormat:@"Bitti: %d tur başarılı ✓", rounds]];
}

- (void)playerNeedsBubbleHidden:(BOOL)hidden forPoint:(CGPoint)p {
    if (hidden) {
        CGRect hit = CGRectInset(_bubbleWin.frame, -10, -10);
        if (!_bubbleWin.hidden && CGRectContainsPoint(hit, p)) {
            _bubbleWin.hidden = YES;
            _bubbleTempHidden = YES;
            [CATransaction flush];
            usleep(30000);   // dokunus baloncuga degil uygulamaya gitsin
        }
    } else if (_bubbleTempHidden) {
        _bubbleWin.hidden = NO;
        _bubbleTempHidden = NO;
    }
}

#pragma mark panel

- (void)openPanel {
    if (_rec) return;
    if (!_panelWin) {
        _panelWin = [[EMCOverlayWindow alloc] initEMCWithFrame:UIScreen.mainScreen.bounds level:UIWindowLevelStatusBar + 1100];
        _panel = [EMCPanelVC new];
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:_panel];
        _panelWin.rootViewController = nav;
    }
    [_panel reload];
    _bubbleWin.hidden = YES;
    [_panelWin makeKeyAndVisible];   // uyarilardaki yazi kutulari icin anahtar pencere olmali
}

- (void)closePanel {
    if (!_panelWin || _panelWin.hidden) return;
    [_panelWin.rootViewController dismissViewControllerAnimated:NO completion:nil];
    _panelWin.hidden = YES;
    [_panelWin resignKeyWindow];
    _bubbleWin.hidden = NO;
}

#pragma mark bildirim

- (void)toast:(NSString *)msg {
    if (!_toastWin) { NSLog(@"[EkMediaClick] %@", msg); return; }
    NSUInteger gen = ++_toastGen;
    _toastLabel.text = msg;
    _toastWin.hidden = NO;
    _toastLabel.alpha = 1;
    double secs = MIN(6.0, 2.0 + msg.length / 25.0);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(secs * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (gen != self->_toastGen) return;
        [UIView animateWithDuration:0.25 animations:^{ self->_toastLabel.alpha = 0; } completion:^(BOOL f) {
            if (gen == self->_toastGen) self->_toastWin.hidden = YES;
        }];
    });
}
@end
