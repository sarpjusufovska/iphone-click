#import "EMCSystem.h"
#import "../Shared/EMCShared.h"
#import <dlfcn.h>
#import <float.h>
#import <notify.h>
#import <mach/mach_time.h>
#import <QuartzCore/QuartzCore.h>

#pragma mark - Ozel API bildirimleri

@interface NSObject (EMCPrivateSB)
+ (id)applicationProxyForIdentifier:(NSString *)bid;     // LSApplicationProxy
- (NSURL *)dataContainerURL;                              // LSApplicationProxy
- (id)_accessibilityFrontMostApplication;                 // SpringBoard
@end

#pragma mark - EMCTouch (IOHIDEvent)

typedef struct __IOHIDEvent *IOHIDEventRef;
typedef struct __IOHIDEventSystemClient *IOHIDEventSystemClientRef;
typedef double IOHIDFloat;   // arm64

static IOHIDEventSystemClientRef (*pClientCreate)(CFAllocatorRef);
static IOHIDEventRef (*pCreateDigitizer)(CFAllocatorRef, uint64_t, uint32_t type, uint32_t index, uint32_t identity,
                                         uint32_t eventMask, uint32_t buttonMask, IOHIDFloat x, IOHIDFloat y, IOHIDFloat z,
                                         IOHIDFloat tip, IOHIDFloat barrel, Boolean range, Boolean touch, uint32_t options);
static IOHIDEventRef (*pCreateFinger)(CFAllocatorRef, uint64_t, uint32_t index, uint32_t identity, uint32_t eventMask,
                                      IOHIDFloat x, IOHIDFloat y, IOHIDFloat z, IOHIDFloat tip, IOHIDFloat twist,
                                      Boolean range, Boolean touch, uint32_t options);
static void (*pAppend)(IOHIDEventRef, IOHIDEventRef, uint32_t);
static void (*pSetInt)(IOHIDEventRef, uint32_t, CFIndex);
static void (*pSetSender)(IOHIDEventRef, uint64_t);
static void (*pDispatch)(IOHIDEventSystemClientRef, IOHIDEventRef);
static IOHIDEventSystemClientRef gHIDClient;

enum { kEMCTransducerHand = 3 };
enum { kEMCMaskRange = 1, kEMCMaskTouch = 2, kEMCMaskPosition = 4 };
#define EMC_FIELD_DIGITIZER(f) ((11u << 16) | (f))       // kIOHIDEventTypeDigitizer = 11
#define EMC_FIELD_DISPLAY_INTEGRATED EMC_FIELD_DIGITIZER(25)
#define EMC_FIELD_BUILTIN 4u
#define EMC_SENDER_ID 0x000000010000027FULL              // dahili dokunmatik ekran

static void EMCTouchInit(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *h = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW);
        if (!h) h = RTLD_DEFAULT;
        pClientCreate    = dlsym(h, "IOHIDEventSystemClientCreate");
        pCreateDigitizer = dlsym(h, "IOHIDEventCreateDigitizerEvent");
        pCreateFinger    = dlsym(h, "IOHIDEventCreateDigitizerFingerEvent");
        pAppend          = dlsym(h, "IOHIDEventAppendEvent");
        pSetInt          = dlsym(h, "IOHIDEventSetIntegerValue");
        pSetSender       = dlsym(h, "IOHIDEventSetSenderID");
        pDispatch        = dlsym(h, "IOHIDEventSystemClientDispatchEvent");
        if (pClientCreate) gHIDClient = pClientCreate(kCFAllocatorDefault);
        if (!gHIDClient) NSLog(@"[EkMediaClick] IOHID istemcisi olusturulamadi - dokunma gonderilemez");
    });
}

typedef NS_ENUM(int, EMCPhase) { EMCPhaseDown, EMCPhaseMove, EMCPhaseUp };

static void EMCSendTouch(EMCPhase phase, CGPoint p) {
    if (!gHIDClient || !pCreateDigitizer || !pCreateFinger || !pDispatch) return;
    CGSize s = EMCScreenSize();
    IOHIDFloat nx = MAX(0.0, MIN(1.0, p.x / s.width));    // parmak olayi 0..1 normalize koordinat ister
    IOHIDFloat ny = MAX(0.0, MIN(1.0, p.y / s.height));
    uint64_t ts = mach_absolute_time();
    Boolean touching = phase != EMCPhaseUp;
    uint32_t mask = phase == EMCPhaseMove ? kEMCMaskPosition : (kEMCMaskRange | kEMCMaskTouch);

    IOHIDEventRef hand = pCreateDigitizer(kCFAllocatorDefault, ts, kEMCTransducerHand, 0, 0, mask, 0,
                                          0, 0, 0, 0, 0, touching, touching, 0);
    if (!hand) return;
    pSetInt(hand, EMC_FIELD_DISPLAY_INTEGRATED, 1);
    pSetInt(hand, EMC_FIELD_BUILTIN, 1);
    IOHIDEventRef finger = pCreateFinger(kCFAllocatorDefault, ts, 1, 2, mask, nx, ny, 0,
                                         touching ? 1.0 : 0.0, 0, touching, touching, 0);
    if (finger) { pAppend(hand, finger, 0); CFRelease(finger); }
    pSetSender(hand, EMC_SENDER_ID);
    pDispatch(gHIDClient, hand);
    CFRelease(hand);
}

static void EMCSleepMs(double ms) { if (ms > 0) usleep((useconds_t)(ms * 1000.0)); }

@implementation EMCTouch
+ (BOOL)available { EMCTouchInit(); return gHIDClient != NULL && pDispatch != NULL; }
+ (void)tapAt:(CGPoint)p durationMs:(long long)ms {
    EMCTouchInit();
    EMCSendTouch(EMCPhaseDown, p);
    EMCSleepMs(MAX(ms, 35));
    EMCSendTouch(EMCPhaseUp, p);
}
+ (void)performPath:(NSArray<EMCTouchPoint *> *)points sx:(CGFloat)sx sy:(CGFloat)sy offset:(CGPoint)off timeScale:(double)k {
    EMCTouchInit();
    if (points.count == 0) return;
    CGPoint (^map)(EMCTouchPoint *) = ^CGPoint(EMCTouchPoint *tp) { return CGPointMake(tp.x * sx + off.x, tp.y * sy + off.y); };
    EMCSendTouch(EMCPhaseDown, map(points[0]));
    if (points.count == 1) { EMCSleepMs(50); EMCSendTouch(EMCPhaseUp, map(points[0])); return; }
    long long prev = points[0].t;
    for (NSUInteger i = 1; i < points.count; i++) {
        EMCTouchPoint *tp = points[i];
        EMCSleepMs((tp.t - prev) * k);
        prev = tp.t;
        EMCSendTouch(i == points.count - 1 ? EMCPhaseUp : EMCPhaseMove, map(tp));
    }
}
@end

#pragma mark - EMCScreen (ekran goruntusu + eslestirme)

typedef void *(*EMCScreenFn)(void);   // UIImage * _UICreateScreenUIImage(void)  (+1 doner)

@implementation EMCScreen
+ (EMCGrayImage *)captureGray {
    static EMCScreenFn fn; static dispatch_once_t once;
    dispatch_once(&once, ^{ fn = (EMCScreenFn)dlsym(RTLD_DEFAULT, "_UICreateScreenUIImage"); });
    if (!fn) return nil;
    __block EMCGrayImage *out = nil;
    void (^work)(void) = ^{
        @autoreleasepool {
            UIImage *img = (__bridge_transfer UIImage *)fn();
            CGImageRef cg = img.CGImage;
            if (!cg) return;
            CGSize pt = EMCScreenSize();
            int W = (int)lround(pt.width), H = (int)lround(pt.height);
            NSMutableData *d = [NSMutableData dataWithLength:(NSUInteger)(W * H)];
            CGColorSpaceRef cs = CGColorSpaceCreateDeviceGray();
            CGContextRef ctx = CGBitmapContextCreate(d.mutableBytes, W, H, 8, W, cs, (CGBitmapInfo)kCGImageAlphaNone);
            CGColorSpaceRelease(cs);
            if (!ctx) return;
            CGContextSetInterpolationQuality(ctx, kCGInterpolationMedium);
            CGContextDrawImage(ctx, CGRectMake(0, 0, W, H), cg);   // bellekte satir 0 = ekranin ustu
            CGContextRelease(ctx);
            out = [[EMCGrayImage alloc] initWithW:W h:H data:d];
        }
    };
    if (NSThread.isMainThread) work(); else dispatch_sync(dispatch_get_main_queue(), work);
    return out;
}

typedef struct { double mean, norm; BOOL ok; } EMCStats;

static EMCStats EMCStatsOf(EMCGrayImage *t) {
    EMCStats st = {0, 0, NO};
    const uint8_t *p = t.px; NSUInteger n = t.data.length;
    if (!n) return st;
    double s = 0; for (NSUInteger i = 0; i < n; i++) s += p[i];
    double mean = s / n, ss = 0;
    for (NSUInteger i = 0; i < n; i++) { double d = p[i] - mean; ss += d * d; }
    if (ss < 1e-6) return st;
    st.mean = mean; st.norm = sqrt(ss); st.ok = YES;
    return st;
}

static float EMCNcc(EMCGrayImage *s, EMCGrayImage *t, int left, int top, EMCStats ts) {
    double sum = 0, sum2 = 0, cross = 0;
    int n = t.w * t.h;
    const uint8_t *sp = s.px, *tp = t.px;
    for (int y = 0; y < t.h; y++) {
        const uint8_t *srow = sp + (top + y) * s.w + left;
        const uint8_t *trow = tp + y * t.w;
        for (int x = 0; x < t.w; x++) {
            double sv = srow[x], tv = trow[x] - ts.mean;
            sum += sv; sum2 += sv * sv; cross += sv * tv;
        }
    }
    double varS = sum2 - (sum * sum) / n;
    if (varS < 1e-6) return 0;
    return (float)(cross / (sqrt(varS) * ts.norm));
}

+ (BOOL)match:(EMCGrayImage *)screen template:(EMCGrayImage *)tpl priorLeft:(float)pl priorTop:(float)pt
      outLeft:(int *)ol outTop:(int *)ot score:(float *)score {
    if (!screen || !tpl || tpl.w > screen.w || tpl.h > screen.h) return NO;
    // 1) kaba arama (4x / 2x kucultulmus)
    int c = (tpl.w / 4 >= 6 && tpl.h / 4 >= 6) ? 4 : ((tpl.w / 2 >= 6 && tpl.h / 2 >= 6) ? 2 : 1);
    EMCGrayImage *s = [screen downsample:c], *t = [tpl downsample:c];
    EMCStats tStats = EMCStatsOf(t);
    if (!tStats.ok) return NO;
    int mw = s.w - t.w + 1, mh = s.h - t.h + 1;
    if (mw <= 0 || mh <= 0) return NO;
    float *map = malloc(sizeof(float) * (size_t)(mw * mh));
    for (int y = 0; y < mh; y++) for (int x = 0; x < mw; x++) map[y * mw + x] = EMCNcc(s, t, x, y, tStats);

    // 2) en iyi 8 tepe (cevresi bastirilarak)
    int radius = MAX(1, MIN(t.w, t.h) / 2);
    int peaks[8][2]; int np = 0;
    for (int it = 0; it < 8; it++) {
        int bi = -1; float bv = -2.f;
        for (int i = 0; i < mw * mh; i++) if (map[i] > bv) { bv = map[i]; bi = i; }
        if (bi < 0 || bv <= -1.5f) break;
        int px = bi % mw, py = bi / mw;
        peaks[np][0] = px; peaks[np][1] = py; np++;
        for (int yy = MAX(0, py - radius); yy <= MIN(mh - 1, py + radius); yy++)
            for (int xx = MAX(0, px - radius); xx <= MIN(mw - 1, px + radius); xx++) map[yy * mw + xx] = -2.f;
    }
    free(map);

    // 3) tam cozunurlukte inceltme
    EMCStats full = EMCStatsOf(tpl);
    if (!full.ok) return NO;
    int rx[8], ry[8]; float rs[8]; int nr = 0;
    for (int i = 0; i < np; i++) {
        int bx = 0, by = 0; float bs = -2.f; int r = c + 1;
        for (int yy = peaks[i][1] * c - r; yy <= peaks[i][1] * c + r; yy++) {
            if (yy < 0 || yy > screen.h - tpl.h) continue;
            for (int xx = peaks[i][0] * c - r; xx <= peaks[i][0] * c + r; xx++) {
                if (xx < 0 || xx > screen.w - tpl.w) continue;
                float v = EMCNcc(screen, tpl, xx, yy, full);
                if (v > bs) { bs = v; bx = xx; by = yy; }
            }
        }
        if (bs > -2.f) { rx[nr] = bx; ry[nr] = by; rs[nr] = bs; nr++; }
    }
    if (nr == 0) return NO;

    // 4) en iyiye yakin (-0.04) adaylardan kayittaki yere en yakini
    float top = rs[0]; for (int i = 1; i < nr; i++) top = MAX(top, rs[i]);
    int pick = -1; double best = DBL_MAX;
    for (int i = 0; i < nr; i++) {
        if (rs[i] < top - 0.04f) continue;
        double d = hypot(rx[i] - pl, ry[i] - pt);
        if (d < best) { best = d; pick = i; }
    }
    if (pick < 0) return NO;
    if (ol) *ol = rx[pick];
    if (ot) *ot = ry[pick];
    if (score) *score = rs[pick];
    return YES;
}
@end

#pragma mark - EMCIPC

static NSLock *gReqLock;
static dispatch_semaphore_t gResSem;
static uint64_t gSeq;
static int gRecTok = -1;
static void (^gEventHandler)(NSDictionary *);
static NSMutableDictionary<NSString *, NSString *> *gDirCache;

@implementation EMCIPC

+ (void)setup {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gReqLock = [NSLock new];
        gResSem = dispatch_semaphore_create(0);
        gDirCache = [NSMutableDictionary dictionary];
        gSeq = (uint64_t)EMCNowMs();
        dispatch_queue_t q = dispatch_queue_create("com.ekmedia.click.ipc", DISPATCH_QUEUE_SERIAL);
        int t1, t2;
        notify_register_dispatch(EMC_N_RES, &t1, q, ^(int tok) { dispatch_semaphore_signal(gResSem); });
        notify_register_dispatch(EMC_N_EVT, &t2, dispatch_get_main_queue(), ^(int tok) { [EMCIPC drainEvents]; });
        notify_register_check(EMC_N_REC, &gRecTok);
        [self setRecording:NO];
    });
}

+ (void (^)(NSDictionary *))eventHandler { return gEventHandler; }
+ (void)setEventHandler:(void (^)(NSDictionary *))h { gEventHandler = [h copy]; }

+ (NSString *)frontBundleID {
    __block NSString *bid = nil;
    void (^b)(void) = ^{
        id app = [(id)UIApplication.sharedApplication _accessibilityFrontMostApplication];
        if ([app respondsToSelector:@selector(bundleIdentifier)]) bid = [app bundleIdentifier];
    };
    if (NSThread.isMainThread) b(); else dispatch_sync(dispatch_get_main_queue(), b);
    return bid;
}
+ (NSString *)frontBundleIDOrSB { return [self frontBundleID] ?: EMC_SB_BUNDLE; }

// Uygulamanin kendi veri kabi icindeki tmp/ekmc klasoru: uygulama sandbox'i buraya zaten erisebilir
+ (NSString *)ipcDirFor:(NSString *)bid {
    @synchronized (gDirCache) {
        NSString *dir = gDirCache[bid];
        if (dir && [NSFileManager.defaultManager fileExistsAtPath:dir.stringByDeletingLastPathComponent]) return dir;
        Class lsap = NSClassFromString(@"LSApplicationProxy");
        id proxy = [lsap applicationProxyForIdentifier:bid];
        NSURL *u = [proxy respondsToSelector:@selector(dataContainerURL)] ? [proxy dataContainerURL] : nil;
        if (!u.path) return nil;
        dir = [[u.path stringByAppendingPathComponent:@"tmp"] stringByAppendingPathComponent:EMC_IPC_SUBDIR];
        gDirCache[bid] = dir;
        return dir;
    }
}

static NSDictionary *EMCReadJSON(NSString *path) {
    NSData *d = [NSData dataWithContentsOfFile:path];
    if (!d) return nil;
    id o = [NSJSONSerialization JSONObjectWithData:d options:0 error:nil];
    return [o isKindOfClass:NSDictionary.class] ? o : nil;
}

+ (NSDictionary *)request:(NSString *)op args:(NSDictionary *)args timeout:(double)sec {
    NSString *bid = [self frontBundleID];
    if (!bid) return @{ @"ok": @NO, @"code": @"noapp", @"problem": @"önde bir uygulama yok (ana ekran)" };
    NSString *dir = [self ipcDirFor:bid];
    if (!dir) return @{ @"ok": @NO, @"code": @"noapp", @"problem": @"uygulamanın veri klasörü bulunamadı" };

    NSFileManager *fm = NSFileManager.defaultManager;
    [gReqLock lock];
    @try {
        uint64_t seq = ++gSeq;
        [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *reqPath = [dir stringByAppendingPathComponent:EMC_REQ_FILE];
        NSString *resPath = [dir stringByAppendingPathComponent:EMC_RES_FILE];
        [fm removeItemAtPath:resPath error:nil];
        NSDictionary *req = @{ @"seq": @(seq), @"bid": bid, @"op": op, @"args": args ?: @{} };
        NSData *data = [NSJSONSerialization dataWithJSONObject:req options:0 error:nil];
        if (![data writeToFile:reqPath atomically:YES])
            return @{ @"ok": @NO, @"code": @"noipc", @"problem": @"istek dosyası yazılamadı" };
        while (dispatch_semaphore_wait(gResSem, DISPATCH_TIME_NOW) == 0) {}   // eski sinyalleri temizle
        notify_post(EMC_N_REQ);

        double deadline = CACurrentMediaTime() + sec;
        for (;;) {
            double left = deadline - CACurrentMediaTime();
            if (left <= 0) break;
            dispatch_semaphore_wait(gResSem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(left * NSEC_PER_SEC)));
            NSDictionary *res = EMCReadJSON(resPath);
            if (res && EMCJLong(res, @"seq", -1) == (long long)seq) {
                [fm removeItemAtPath:resPath error:nil];
                return res;
            }
        }
        [fm removeItemAtPath:reqPath error:nil];
        return @{ @"ok": @NO, @"code": @"timeout",
                  @"problem": @"uygulama yanıt vermedi (EkMediaClick ajanı bu uygulamaya yüklenmemiş olabilir)" };
    } @finally {
        [gReqLock unlock];
    }
}

+ (void)requestAsync:(NSString *)op args:(NSDictionary *)args timeout:(double)sec completion:(void (^)(NSDictionary *))cb {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSDictionary *res = [self request:op args:args timeout:sec];
        dispatch_async(dispatch_get_main_queue(), ^{ if (cb) cb(res); });
    });
}

+ (void)drainEvents {
    NSString *bid = [self frontBundleID];
    if (!bid) return;
    NSString *dir = [self ipcDirFor:bid];
    if (!dir) return;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSArray *names = [[fm contentsOfDirectoryAtPath:dir error:nil]
                      filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF BEGINSWITH %@", EMC_EVT_PREFIX]];
    for (NSString *n in [names sortedArrayUsingSelector:@selector(compare:)]) {
        NSString *p = [dir stringByAppendingPathComponent:n];
        NSDictionary *evt = EMCReadJSON(p);
        [fm removeItemAtPath:p error:nil];
        if (evt && gEventHandler) gEventHandler(evt);
    }
}

+ (void)setRecording:(BOOL)on {
    if (gRecTok >= 0) notify_set_state(gRecTok, on ? 1 : 0);
    notify_post(EMC_N_REC);
}
@end
