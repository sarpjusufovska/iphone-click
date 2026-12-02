#import "EMCEngine.h"
#import "EMCCore.h"
#import "EMCSystem.h"
#import "../Shared/EMCShared.h"
#import <QuartzCore/QuartzCore.h>

#pragma mark - Ust katman penceresi

static UIWindowScene *EMCSBScene(void) {
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
        if ([s isKindOfClass:UIWindowScene.class]) return (UIWindowScene *)s;
    return nil;
}

@implementation EMCOverlayWindow
- (instancetype)initEMCWithFrame:(CGRect)frame level:(CGFloat)level {
    UIWindowScene *sc = EMCSBScene();
    self = sc ? [super initWithWindowScene:sc] : [super initWithFrame:frame];
    if (self) {
        self.frame = frame;
        self.windowLevel = level;
        self.backgroundColor = UIColor.clearColor;
    }
    return self;
}
// SpringBoard: secure context -> kilit ekrani dahil tum uygulamalarin ustunde gorunur
- (BOOL)_shouldCreateContextAsSecure { return YES; }
// YES iken backboardd bu pencereyi dokunma hedefi saymaz, dokunus alttaki uygulamaya gider
- (BOOL)_ignoresHitTest { return self.emcIgnoresHitTest; }
@end

#pragma mark - Kaydedici

@class EMCRecorder;
@interface EMCRecorder ()
- (void)touchBegan:(UITouch *)t inView:(UIView *)v;
- (void)touchMoved:(UITouch *)t inView:(UIView *)v;
- (void)touchEnded:(UITouch *)t inView:(UIView *)v;
- (void)touchCancelled:(UITouch *)t;
@end

@interface EMCCaptureView : UIView
@property (nonatomic, weak) EMCRecorder *rec;
@end

@implementation EMCCaptureView
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self.rec touchBegan:touches.anyObject inView:self]; }
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { for (UITouch *t in touches) [self.rec touchMoved:t inView:self]; }
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { for (UITouch *t in touches) [self.rec touchEnded:t inView:self]; }
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { for (UITouch *t in touches) [self.rec touchCancelled:t]; }
@end

static dispatch_queue_t EMCRecQueue(void) {
    static dispatch_queue_t q; static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("com.ekmedia.click.passthrough", DISPATCH_QUEUE_SERIAL); });
    return q;
}

@implementation EMCRecorder {
    EMCOverlayWindow *_win;
    NSMutableArray<EMCStep *> *_steps;
    NSMutableArray<EMCTouchPoint *> *_pts;
    NSMutableArray<EMCKeyTap *> *_pendingKeys;
    __weak UITouch *_touch;
    long long _down, _lastEnd, _typingStart, _lastKeyUp;
    BOOL _active, _busy, _pwWarned;
}

- (instancetype)initWithMode:(EMCRecordMode)mode {
    if ((self = [super init])) {
        _mode = mode;
        _steps = [NSMutableArray array];
        _pendingKeys = [NSMutableArray array];
    }
    return self;
}
- (NSUInteger)stepCount { return _steps.count; }

- (void)start {
    CGRect b = UIScreen.mainScreen.bounds;
    _win = [[EMCOverlayWindow alloc] initEMCWithFrame:b level:UIWindowLevelStatusBar + 900];
    EMCCaptureView *v = [[EMCCaptureView alloc] initWithFrame:b];
    v.rec = self;
    v.multipleTouchEnabled = NO;
    v.backgroundColor = [UIColor colorWithWhite:0 alpha:0.01];   // tamamen saydam view dokunus almaz
    v.layer.borderColor = [UIColor colorWithRed:0.9 green:0.15 blue:0.2 alpha:0.9].CGColor;
    v.layer.borderWidth = 3;
    UILabel *hint = [[UILabel alloc] initWithFrame:CGRectMake(0, 24, b.size.width, 18)];
    hint.text = [NSString stringWithFormat:@"● %@ kaydı · bitirmek için baloncuğa dokun", EMCRecordModeLabel(_mode)];
    hint.font = [UIFont boldSystemFontOfSize:11];
    hint.textColor = UIColor.whiteColor;
    hint.textAlignment = NSTextAlignmentCenter;
    hint.backgroundColor = [UIColor colorWithRed:0.9 green:0.15 blue:0.2 alpha:0.75];
    hint.userInteractionEnabled = NO;
    [v addSubview:hint];
    UIViewController *vc = [UIViewController new];
    vc.view = v;
    _win.rootViewController = vc;
    _win.hidden = NO;
    _active = YES;
    _lastEnd = EMCNowMs();
    [EMCIPC setRecording:_mode == EMCRecordModeSmart];
    [EMCLog add:[NSString stringWithFormat:@"Kayıt başladı (%@)", EMCRecordModeLabel(_mode)]];
}

- (NSArray<EMCStep *> *)stop {
    _active = NO;
    [EMCIPC setRecording:NO];
    _win.hidden = YES;
    _win = nil;
    [EMCLog add:[NSString stringWithFormat:@"Kayıt bitti: %lu adım", (unsigned long)_steps.count]];
    return [_steps copy];
}

- (CGPoint)fixedPoint:(UITouch *)t inView:(UIView *)v {
    CGPoint p = [t locationInView:v];
    return [v convertPoint:p toCoordinateSpace:UIScreen.mainScreen.fixedCoordinateSpace];
}

- (void)touchBegan:(UITouch *)t inView:(UIView *)v {
    if (!_active || _busy || _touch) return;
    _touch = t;
    _down = EMCNowMs();
    CGPoint p = [self fixedPoint:t inView:v];
    _pts = [NSMutableArray arrayWithObject:[EMCTouchPoint x:p.x y:p.y t:0]];
}
- (void)touchMoved:(UITouch *)t inView:(UIView *)v {
    if (t != _touch) return;
    CGPoint p = [self fixedPoint:t inView:v];
    [_pts addObject:[EMCTouchPoint x:p.x y:p.y t:EMCNowMs() - _down]];
}
- (void)touchEnded:(UITouch *)t inView:(UIView *)v {
    if (t != _touch) return;
    CGPoint p = [self fixedPoint:t inView:v];
    long long up = EMCNowMs();
    [_pts addObject:[EMCTouchPoint x:p.x y:p.y t:up - _down]];
    _touch = nil;
    [self finishAt:up];
}
- (void)touchCancelled:(UITouch *)t {
    if (t == _touch) { _touch = nil; _pts = nil; }
}

- (void)finishAt:(long long)up {
    NSArray<EMCTouchPoint *> *pts = [_pts copy];
    _pts = nil;
    if (!pts.count) return;
    long long dur = up - _down;
    long long downAt = _down;
    EMCAction a = [EMCStep classify:pts duration:dur];
    long long delay = MAX(0, _down - _lastEnd);
    if (_steps.count == 0) delay = MIN(delay, 1000);
    CGPoint p0 = CGPointMake(pts[0].x, pts[0].y);
    _busy = YES;

    if (_mode == EMCRecordModeSmart && a != EMCActionSwipe) {
        // Dokunus uygulamaya ulasmadan ONCE: ekran sablonu + dokunulan oge
        EMCImageTemplate *tpl = [EMCImageTemplate aroundShot:[EMCScreen captureGray] x:p0.x y:p0.y toShot:1
                                                       sizes:@[@40, @56, @80, @112]];
        __weak EMCRecorder *ws = self;
        [EMCIPC requestAsync:@"hit" args:@{ @"x": @(p0.x), @"y": @(p0.y) } timeout:0.6 completion:^(NSDictionary *res) {
            EMCRecorder *s = ws;
            if (!s || !s->_active) return;
            if (EMCJBool(res, @"kb", NO)) {
                [s addKeyTapAt:p0 down:downAt up:up];      // klavye tusu: yazi olayi olarak ayrica gelecek
            } else {
                EMCTarget *t = [EMCTarget fromJson:EMCJDict(res, @"target")] ?: [EMCTarget pkgOnly:[EMCIPC frontBundleIDOrSB]];
                if (!t.pkg) t.pkg = [EMCIPC frontBundleIDOrSB];
                [s addStep:a points:pts duration:dur delay:delay target:t image:tpl];
            }
            [s passThrough:pts];
        }];
    } else {
        [self addStep:a points:pts duration:dur delay:delay target:[EMCTarget pkgOnly:[EMCIPC frontBundleIDOrSB]] image:nil];
        [self passThrough:pts];
    }
}

- (void)addStep:(EMCAction)a points:(NSArray *)pts duration:(long long)dur delay:(long long)delay
         target:(EMCTarget *)t image:(EMCImageTemplate *)img {
    EMCStep *s = [EMCStep new];
    s.action = a; [s.points addObjectsFromArray:pts];
    s.duration = dur; s.delay = delay; s.target = t; s.image = img;
    [_steps addObject:s];
    [EMCLog add:[NSString stringWithFormat:@"+ %@ (%@)", s.describe, t.findability]];
    if (self.onChange) self.onChange();
}

- (void)addKeyTapAt:(CGPoint)p down:(long long)down up:(long long)up {
    if (!_typingStart) _typingStart = down;
    EMCKeyTap *k = [EMCKeyTap new];
    k.x = p.x; k.y = p.y; k.duration = up - down;
    k.delay = _lastKeyUp ? MAX(0, down - _lastKeyUp) : 0;
    _lastKeyUp = up;
    [_pendingKeys addObject:k];
}

// Android passThrough: yakalanan dokunusu katmani gizleyip aynen uygulamaya gonder
- (void)passThrough:(NSArray<EMCTouchPoint *> *)pts {
    _win.hidden = YES;
    [CATransaction flush];
    dispatch_async(EMCRecQueue(), ^{
        usleep(30000);   // render sunucusunun pencereyi kaldirmasini bekle
        [EMCTouch performPath:pts sx:1 sy:1 offset:CGPointZero timeScale:1];
        usleep(80000);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_active) self->_win.hidden = NO;
            self->_lastEnd = EMCNowMs();
            self->_busy = NO;
        });
    });
}

- (void)onAgentEvent:(NSDictionary *)evt {
    if (!_active || _mode != EMCRecordModeSmart) return;
    NSString *type = EMCJStr(evt, @"type");
    EMCTarget *field = [EMCTarget fromJson:EMCJDict(evt, @"field")];
    long long now = EMCNowMs();
    if ([type isEqualToString:@"text"]) {
        if (EMCJBool(evt, @"secure", NO)) {
            if (!_pwWarned) { [EMCLog add:@"Şifre alanına yazılanlar kaydedilmez"]; _pwWarned = YES; }
            return;
        }
        NSString *text = EMCJStr(evt, @"text") ?: @"";
        EMCStep *last = _steps.lastObject;
        if (last.action == EMCActionType && [last.target sameField:field]) {
            last.text = text;
            [last.variants removeAllObjects];
            [last.keys addObjectsFromArray:_pendingKeys];
        } else {
            EMCStep *s = [EMCStep new];
            s.action = EMCActionType; s.target = field; s.text = text;
            s.delay = MAX(0, (_typingStart ?: now) - _lastEnd);
            [s.keys addObjectsFromArray:_pendingKeys];
            [_steps addObject:s];
        }
        [EMCLog add:[NSString stringWithFormat:@"✎ yazı: “%@”", text]];
    } else if ([type isEqualToString:@"enter"]) {
        EMCStep *s = [EMCStep new];
        s.action = EMCActionEnter; s.target = field;
        s.delay = MIN(3000, MAX(0, now - _lastEnd));
        [_steps addObject:s];
        [EMCLog add:@"+ Klavyede Gönder tuşu"];
    } else {
        return;
    }
    [_pendingKeys removeAllObjects];
    _typingStart = 0; _lastKeyUp = 0;
    _lastEnd = now;
    if (self.onChange) self.onChange();
}
@end

#pragma mark - Oynatici

@implementation EMCPlayer {
    volatile BOOL _cancelled;
    EMCTextPicker *_picker;
    CGFloat _sx, _sy;
    float _speed;
    int _repeat, _gapSec, _verify, _countdown;
    long long _timeoutMs;
    BOOL _humanize;
}

- (instancetype)initWithMacro:(EMCMacro *)m {
    if ((self = [super init])) { _macro = m; _picker = [EMCTextPicker new]; _sx = _sy = 1; }
    return self;
}
- (BOOL)isCancelled { return _cancelled; }
- (void)cancel { _cancelled = YES; }

- (void)start {
    EMCPrefs *p = EMCPrefs.shared;   // ayarlar oynatma basinda sabitlenir
    _speed = p.speed; _repeat = p.repeat; _gapSec = p.repeatGapSec; _verify = p.verifyMode;
    _timeoutMs = p.waitTimeoutSec * 1000LL; _humanize = p.humanize; _countdown = p.countdownSec;
    NSThread *th = [[NSThread alloc] initWithTarget:self selector:@selector(run) object:nil];
    th.name = @"EkMediaPlayer";
    th.qualityOfService = NSQualityOfServiceUserInitiated;
    [th start];
}

#pragma mark zamanlama

- (void)sleepRaw:(double)ms {
    double end = CACurrentMediaTime() + ms / 1000.0;
    while (!_cancelled) {
        double left = end - CACurrentMediaTime();
        if (left <= 0) return;
        usleep((useconds_t)(MIN(left, 0.02) * 1e6));
    }
}
- (double)scaled:(double)ms min:(double)min { return MAX(min, ms / _speed); }
- (BOOL)waitFor:(BOOL (^)(void))cond {
    double end = CACurrentMediaTime() + _timeoutMs / 1000.0;
    while (!_cancelled) {
        if (cond()) return YES;
        if (CACurrentMediaTime() >= end) return NO;
        usleep(15000);
    }
    return NO;
}
- (CGPoint)jitter {
    if (!_humanize) return CGPointZero;
    return CGPointMake((arc4random_uniform(1000) / 1000.0 - 0.5) * 5.0, (arc4random_uniform(1000) / 1000.0 - 0.5) * 5.0);
}

#pragma mark arayuz geri bildirimi

- (void)progress:(NSString *)s {
    dispatch_async(dispatch_get_main_queue(), ^{ [self.delegate playerProgress:s]; });
}
- (void)bubble:(BOOL)hide at:(CGPoint)p {
    dispatch_sync(dispatch_get_main_queue(), ^{ [self.delegate playerNeedsBubbleHidden:hide forPoint:p]; });
}
- (void)tapAt:(CGPoint)p duration:(long long)d {
    [self bubble:YES at:p];
    [EMCTouch tapAt:p durationMs:d];
    [self bubble:NO at:p];
    [self sleepRaw:[self scaled:80 min:30]];
}

#pragma mark akis

- (void)run {
    @autoreleasepool {
        NSString *find = _macro.mode == EMCRecordModeSmart ? @"öğe/görüntü arama"
                        : (_verify ? @"konum + uygulama kontrolü" : @"konum, kontrolsüz");
        [EMCLog start:[NSString stringWithFormat:@"%@ (%@) · hız %@ · tekrar %@ · %@", _macro.name,
                       EMCRecordModeLabel(_macro.mode), [EMCPrefs speedLabel:_speed], [EMCPrefs repeatLabel:_repeat], find]];
        NSString *err = nil;
        if (![EMCTouch available]) {
            err = @"dokunma motoru (IOHID) başlatılamadı";
        } else {
            for (int i = _countdown; i > 0 && !_cancelled; i--) {
                [self progress:[NSString stringWithFormat:@"%d", i]];
                [self sleepRaw:1000];
            }
            @try { err = [self play]; }
            @catch (NSException *e) { err = [@"beklenmeyen hata: " stringByAppendingString:e.reason ?: e.name]; }
        }
        BOOL cancelled = _cancelled;
        if (cancelled) [EMCLog add:@"■ Kullanıcı durdurdu"];
        else if (err) [EMCLog add:[@"■ Durdu: " stringByAppendingString:err]];
        else [EMCLog add:[NSString stringWithFormat:@"■ Bitti: %d tur başarılı", _completedRounds]];
        int rounds = _completedRounds;
        dispatch_async(dispatch_get_main_queue(), ^{ [self.delegate playerFinished:err rounds:rounds cancelled:cancelled]; });
    }
}

- (NSString *)play {
    NSArray<EMCStep *> *steps = [_macro.steps copy];
    if (!steps.count) return @"kayıtta adım yok";
    CGSize scr = EMCScreenSize();
    _sx = _macro.screenW > 0 ? scr.width / _macro.screenW : 1;
    _sy = _macro.screenH > 0 ? scr.height / _macro.screenH : 1;
    if (fabs(_sx - 1) > 0.01 || fabs(_sy - 1) > 0.01)
        [EMCLog add:[NSString stringWithFormat:@"Ekran boyutu farklı: koordinatlar %.3f × %.3f ölçekleniyor", _sx, _sy]];

    for (int round = 0; _repeat == 0 || round < _repeat; round++) {
        NSString *prefix = (_repeat == 1) ? @"" : [NSString stringWithFormat:@"T%d · ", round + 1];
        for (NSUInteger i = 0; i < steps.count; i++) {
            if (_cancelled) return nil;
            EMCStep *st = steps[i];
            [self progress:[NSString stringWithFormat:@"%@%lu/%lu", prefix, (unsigned long)i + 1, (unsigned long)steps.count]];
            [self sleepRaw:MAX(0, st.delay / _speed)];
            if (_cancelled) return nil;
            NSString *e = [self doStep:st index:i];
            if (_cancelled) return nil;
            if (e) return [NSString stringWithFormat:@"%lu. adım (%@): %@", (unsigned long)i + 1, st.describe, e];
        }
        _completedRounds++;
        [EMCLog add:[NSString stringWithFormat:@"✓ %d. tur tamam", _completedRounds]];
        if ((_repeat == 0 || round + 1 < _repeat) && _gapSec > 0) {
            [self progress:@"ara"];
            [self sleepRaw:_gapSec * 1000.0];
        }
    }
    return nil;
}

- (NSString *)doStep:(EMCStep *)st index:(NSUInteger)i {
    switch (st.action) {
        case EMCActionType:  return [self doType:st index:i];
        case EMCActionEnter: return [self doEnter:st];
        case EMCActionSwipe: return [self doByPosition:st];
        default:
            if (_macro.mode == EMCRecordModeSmart && !_macro.fromAndroid) {
                if (st.target.hasIdentity) return [self doByElement:st];
                if (st.image) return [self doByImage:st];
            }
            return [self doByPosition:st];
    }
}

- (BOOL)isForeignPkg:(NSString *)pkg {
    return !pkg || _macro.fromAndroid || [pkg isEqualToString:EMC_SB_BUNDLE];
}

- (NSString *)doByElement:(EMCStep *)st {
    EMCTarget *t = st.target;
    NSDictionary *args = @{ @"target": t.json, @"sx": @(_sx), @"sy": @(_sy) };
    __block NSDictionary *last = nil;
    BOOL found = [self waitFor:^BOOL {
        if (![self isForeignPkg:t.pkg] && ![[EMCIPC frontBundleID] isEqualToString:t.pkg]) {
            last = @{ @"problem": [NSString stringWithFormat:@"beklenen uygulama (%@) önde değil", t.pkg] };
            return NO;
        }
        NSDictionary *a = [EMCIPC request:@"find" args:args timeout:1.5];
        last = a;
        if (!EMCJBool(a, @"found", NO) || !EMCJBool(a, @"enabled", NO)) return NO;
        [self sleepRaw:[self scaled:150 min:40]];   // oge yerinde duruyor mu (animasyon bitti mi)
        NSDictionary *b = [EMCIPC request:@"find" args:args timeout:1.5];
        last = b;
        return EMCJBool(b, @"found", NO) && EMCJBool(b, @"enabled", NO) && [EMCJArr(b, @"rect") isEqual:EMCJArr(a, @"rect")];
    }];
    if (_cancelled) return nil;
    NSArray *r = EMCJArr(last, @"rect");
    if (!found || r.count < 4) {
        NSString *why = !last ? @"ekran okunamadı"
                      : (EMCJStr(last, @"problem") ?: (!EMCJBool(last, @"enabled", YES) ? @"öğe pasif (gri) kaldı" : @"öğe sürekli yer değiştirdi"));
        if (st.image) {
            [EMCLog add:[NSString stringWithFormat:@"%@ adıyla bulunamadı (%@), görüntüyle aranıyor", t.shortName ?: @"Öğe", why]];
            return [self doByImage:st];
        }
        return [NSString stringWithFormat:@"%@ → %@ (%lld sn beklendi)", t.shortName ?: @"öğe", why, _timeoutMs / 1000];
    }
    CGFloat l = [r[0] doubleValue], tp = [r[1] doubleValue], w = [r[2] doubleValue], h = [r[3] doubleValue];
    CGPoint j = [self jitter];
    CGFloat x = MIN(MAX(l + t.fx * w + j.x, l), l + w - 1);
    CGFloat y = MIN(MAX(tp + t.fy * h + j.y, tp), tp + h - 1);
    long long matches = EMCJLong(last, @"matches", 1);
    NSString *note = matches > 1 ? [NSString stringWithFormat:@" (%lld benzer öğeden kayıttaki yere en yakını)", matches] : @"";
    [EMCLog add:[NSString stringWithFormat:@"%@: bulundu%@, dokunuluyor", st.describe, note]];
    [self tapAt:CGPointMake(x, y) duration:st.duration];
    return nil;
}

- (NSString *)doByImage:(EMCStep *)st {
    EMCImageTemplate *tpl = st.image;
    if (!tpl) return [self doByPosition:st];
    EMCTouchPoint *prior = st.points.firstObject;
    float pl = (prior ? prior.x * _sx : 0) - tpl.offX;
    float pt = (prior ? prior.y * _sy : 0) - tpl.offY;
    __block float best = 0, tx = 0, ty = 0;
    __block int fails = 0;
    BOOL ok = [self waitFor:^BOOL {
        EMCGrayImage *g = [EMCScreen captureGray];
        if (!g) { fails++; return NO; }
        int l = 0, t = 0; float sc = 0;
        if (![EMCScreen match:g template:tpl.img priorLeft:pl priorTop:pt outLeft:&l outTop:&t score:&sc]) return NO;
        best = MAX(best, sc);
        if (sc < 0.8f) return NO;
        tx = l + tpl.offX; ty = t + tpl.offY;
        return YES;
    }];
    if (_cancelled) return nil;
    if (!ok) {
        if (best == 0 && fails > 0) return @"ekran görüntüsü alınamadı";
        return [NSString stringWithFormat:@"görüntü ekranda bulunamadı (en yüksek benzerlik %%%d, gereken %%80; %lld sn beklendi)",
                (int)(best * 100), _timeoutMs / 1000];
    }
    CGPoint j = [self jitter];
    [EMCLog add:[NSString stringWithFormat:@"%@: görüntüyle bulundu (benzerlik %%%d), dokunuluyor", st.describe, (int)(best * 100)]];
    [self tapAt:CGPointMake(tx + j.x, ty + j.y) duration:st.duration];
    return nil;
}

- (NSString *)doByPosition:(EMCStep *)st {
    if (!st.points.count) return @"bu adım konumla oynatılamaz";
    CGPoint j = [self jitter];
    EMCTouchPoint *p0 = st.points[0];
    CGPoint first = CGPointMake(p0.x * _sx + j.x, p0.y * _sy + j.y);
    NSString *pkg = st.target.pkg;
    BOOL check = (_macro.mode == EMCRecordModeSmart || _verify != 0) && pkg && !_macro.fromAndroid;
    if (check && ![self waitFor:^BOOL { return [[EMCIPC frontBundleIDOrSB] isEqualToString:pkg]; }]) {
        if (_cancelled) return nil;
        return [NSString stringWithFormat:@"beklenen uygulama (%@) o noktada görünmedi (%lld sn beklendi)", pkg, _timeoutMs / 1000];
    }
    [EMCLog add:[NSString stringWithFormat:@"%@: konuma göre yapılıyor", st.describe]];
    double k = 1.0;
    if (st.action == EMCActionSwipe) {               // kaydirmalar hizla olceklenir ama 80 ms'den kisa olmaz
        k = 1.0 / _speed;
        long long total = st.points.lastObject.t;
        if (total > 0 && total * k < 80) k = 80.0 / total;
    }
    [self bubble:YES at:first];
    [EMCTouch performPath:st.points sx:_sx sy:_sy offset:j timeScale:k];
    [self bubble:NO at:first];
    [self sleepRaw:[self scaled:80 min:30]];
    return nil;
}

static BOOL EMCRetryable(NSDictionary *res) {
    NSString *code = EMCJStr(res, @"code");
    return [code isEqualToString:@"nofield"] || [code isEqualToString:@"timeout"] || [code isEqualToString:@"noapp"];
}

- (NSString *)doType:(EMCStep *)st index:(NSUInteger)idx {
    NSInteger num = 1, of = 1;
    NSString *text = [_picker pickForStep:st index:(NSInteger)idx number:&num of:&of];
    NSString *note = of > 1 ? [NSString stringWithFormat:@" (%ld/%ld, %@)", (long)num, (long)of, st.shuffle ? @"rastgele" : @"sıralı"] : @"";
    [EMCLog add:[NSString stringWithFormat:@"Yazılacak%@: “%@”", note, text]];
    NSDictionary *args = @{ @"target": st.target.json ?: @{}, @"text": text };
    __block NSDictionary *res = nil;
    [self waitFor:^BOOL {
        res = [EMCIPC request:@"type" args:args timeout:2.5];
        return EMCJBool(res, @"ok", NO) || !EMCRetryable(res);
    }];
    if (_cancelled) return nil;
    if (EMCJBool(res, @"ok", NO)) {
        [EMCLog add:[NSString stringWithFormat:@"Yazıldı ve kontrol edildi ✓ (%@)", EMCJStr(res, @"how") ?: @"insertText"]];
        [self sleepRaw:[self scaled:120 min:40]];
        return nil;
    }
    NSString *p = EMCJStr(res, @"problem") ?: @"yazı alana yazılamadı";
    return EMCRetryable(res) ? [NSString stringWithFormat:@"%@ (%lld sn beklendi)", p, _timeoutMs / 1000] : p;
}

- (NSString *)doEnter:(EMCStep *)st {
    NSDictionary *args = @{ @"target": st.target.json ?: @{} };
    __block NSDictionary *res = nil;
    [self waitFor:^BOOL {
        res = [EMCIPC request:@"enter" args:args timeout:2.5];
        return EMCJBool(res, @"ok", NO) || !EMCRetryable(res);
    }];
    if (_cancelled) return nil;
    if (!EMCJBool(res, @"ok", NO)) return EMCJStr(res, @"problem") ?: @"Gönder komutu verilemedi";
    NSString *effect = EMCJStr(res, @"effect");
    NSDictionary *names = @{ @"cleared": @"yazı alanı temizlendi (gönderildi) ✓", @"closed": @"klavye/alan kapandı ✓",
                             @"changed": @"alan değişti ✓", @"none": @"görünür bir etki olmadı (uyarı)" };
    [EMCLog add:[NSString stringWithFormat:@"Gönder komutu verildi: %@", names[effect] ?: effect ?: @"?"]];
    [self sleepRaw:[self scaled:150 min:50]];
    return nil;
}
@end
