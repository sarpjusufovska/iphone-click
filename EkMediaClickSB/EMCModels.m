#import "EMCModels.h"
#import <QuartzCore/QuartzCore.h>

#pragma mark - Yardimcilar

static id EMCNonNull(id v) { return (v == nil || v == (id)[NSNull null]) ? nil : v; }

NSString *EMCJStr(NSDictionary *o, NSString *k) {
    if (![o isKindOfClass:NSDictionary.class]) return nil;
    id v = EMCNonNull(o[k]);
    if (![v isKindOfClass:NSString.class]) return nil;
    NSString *s = v;
    if (s.length == 0 || [s isEqualToString:@"null"]) return nil;
    return s;
}
double EMCJNum(NSDictionary *o, NSString *k, double def) {
    if (![o isKindOfClass:NSDictionary.class]) return def;
    id v = EMCNonNull(o[k]);
    return [v respondsToSelector:@selector(doubleValue)] ? [v doubleValue] : def;
}
long long EMCJLong(NSDictionary *o, NSString *k, long long def) {
    if (![o isKindOfClass:NSDictionary.class]) return def;
    id v = EMCNonNull(o[k]);
    return [v respondsToSelector:@selector(longLongValue)] ? [v longLongValue] : def;
}
BOOL EMCJBool(NSDictionary *o, NSString *k, BOOL def) {
    if (![o isKindOfClass:NSDictionary.class]) return def;
    id v = EMCNonNull(o[k]);
    return [v respondsToSelector:@selector(boolValue)] ? [v boolValue] : def;
}
NSArray *EMCJArr(NSDictionary *o, NSString *k) {
    if (![o isKindOfClass:NSDictionary.class]) return nil;
    id v = EMCNonNull(o[k]);
    return [v isKindOfClass:NSArray.class] ? v : nil;
}
NSDictionary *EMCJDict(NSDictionary *o, NSString *k) {
    if (![o isKindOfClass:NSDictionary.class]) return nil;
    id v = EMCNonNull(o[k]);
    return [v isKindOfClass:NSDictionary.class] ? v : nil;
}

static NSArray<NSString *> *EMCActionNames(void) {
    return @[@"TAP", @"LONG_PRESS", @"SWIPE", @"TYPE", @"ENTER"];
}
NSString *EMCActionName(EMCAction a) {
    NSArray *n = EMCActionNames();
    return (a >= 0 && a < (EMCAction)n.count) ? n[a] : @"TAP";
}
EMCAction EMCActionFromName(id s) {
    if (![s isKindOfClass:NSString.class]) return EMCActionTap;
    NSUInteger i = [EMCActionNames() indexOfObject:s];
    return i == NSNotFound ? EMCActionTap : (EMCAction)i;
}
NSString *EMCRecordModeName(EMCRecordMode m) { return m == EMCRecordModePosition ? @"POSITION" : @"SMART"; }
NSString *EMCRecordModeLabel(EMCRecordMode m) { return m == EMCRecordModePosition ? @"Dokunma kaydı" : @"Akıllı görev"; }

BOOL EMCSameText(NSString *a, NSString *b) {
    if (!a || !b) return NO;
    NSCharacterSet *ws = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    return [[a stringByTrimmingCharactersInSet:ws] isEqualToString:[b stringByTrimmingCharactersInSet:ws]];
}

long long EMCNowMs(void) { return (long long)(CACurrentMediaTime() * 1000.0); }

CGSize EMCScreenSize(void) {
    CGSize s = UIScreen.mainScreen.fixedCoordinateSpace.bounds.size;
    return CGSizeMake(MIN(s.width, s.height), MAX(s.width, s.height));
}

static NSString *EMCTake(NSString *s, NSUInteger n) {
    if (s.length <= n) return s;
    NSRange r = [s rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, n)];
    return [s substringWithRange:r];
}

#pragma mark - Kucuk modeller

@implementation EMCTouchPoint
+ (instancetype)x:(CGFloat)x y:(CGFloat)y t:(long long)t {
    EMCTouchPoint *p = [self new]; p.x = x; p.y = y; p.t = t; return p;
}
@end

@implementation EMCKeyTap
@end

@implementation EMCTextVariant
+ (instancetype)text:(NSString *)t hearts:(BOOL)h {
    EMCTextVariant *v = [self new]; v.text = t ?: @""; v.hearts = h; return v;
}
@end

#pragma mark - Gri goruntu (ImageMatcher.kt GrayImage)

@implementation EMCGrayImage
- (instancetype)initWithW:(int)w h:(int)h data:(NSData *)data {
    if ((self = [super init])) { _w = w; _h = h; _data = data; }
    return self;
}
- (const uint8_t *)px { return (const uint8_t *)_data.bytes; }
- (EMCGrayImage *)downsample:(int)f {
    if (f <= 1) return self;
    int nw = _w / f, nh = _h / f, area = f * f;
    NSMutableData *out = [NSMutableData dataWithLength:(NSUInteger)(nw * nh)];
    uint8_t *o = out.mutableBytes; const uint8_t *p = self.px;
    for (int y = 0; y < nh; y++) for (int x = 0; x < nw; x++) {
        int s = 0;
        for (int dy = 0; dy < f; dy++) {
            const uint8_t *row = p + ((y * f + dy) * _w) + x * f;
            for (int dx = 0; dx < f; dx++) s += row[dx];
        }
        o[y * nw + x] = (uint8_t)(s / area);
    }
    return [[EMCGrayImage alloc] initWithW:nw h:nh data:out];
}
- (EMCGrayImage *)cropLeft:(int)l top:(int)t w:(int)cw h:(int)ch {
    NSMutableData *out = [NSMutableData dataWithLength:(NSUInteger)(cw * ch)];
    uint8_t *o = out.mutableBytes; const uint8_t *p = self.px;
    for (int y = 0; y < ch; y++) memcpy(o + y * cw, p + (t + y) * _w + l, (size_t)cw);
    return [[EMCGrayImage alloc] initWithW:cw h:ch data:out];
}
- (double)stddev {
    double s = 0, s2 = 0; const uint8_t *p = self.px; NSUInteger n = _data.length;
    if (n == 0) return 0;
    for (NSUInteger i = 0; i < n; i++) { double v = p[i]; s += v; s2 += v * v; }
    double mean = s / n;
    return sqrt(MAX(0.0, s2 / n - mean * mean));
}
@end

@implementation EMCImageTemplate
- (NSDictionary *)json {
    return @{ @"w": @(_img.w), @"h": @(_img.h),
              @"d": [_img.data base64EncodedStringWithOptions:0],
              @"ox": @(_offX), @"oy": @(_offY) };
}
+ (instancetype)fromJson:(NSDictionary *)o {
    int w = (int)EMCJLong(o, @"w", 0), h = (int)EMCJLong(o, @"h", 0);
    NSString *d = EMCJStr(o, @"d");
    if (w <= 0 || h <= 0 || !d) return nil;
    NSData *data = [[NSData alloc] initWithBase64EncodedString:d options:NSDataBase64DecodingIgnoreUnknownCharacters];
    if (data.length != (NSUInteger)(w * h)) return nil;
    EMCImageTemplate *t = [self new];
    t.img = [[EMCGrayImage alloc] initWithW:w h:h data:data];
    t.offX = (int)EMCJLong(o, @"ox", 0); t.offY = (int)EMCJLong(o, @"oy", 0);
    return t;
}
+ (instancetype)aroundShot:(EMCGrayImage *)shot x:(CGFloat)x y:(CGFloat)y toShot:(CGFloat)k sizes:(NSArray<NSNumber *> *)sizes {
    if (!shot) return nil;
    int cx = MAX(0, MIN(shot.w - 1, (int)(x * k)));
    int cy = MAX(0, MIN(shot.h - 1, (int)(y * k)));
    for (NSNumber *n in sizes) {
        int s = n.intValue;
        if (s < 8 || s > shot.w || s > shot.h) continue;
        int left = MAX(0, MIN(shot.w - s, cx - s / 2));
        int top  = MAX(0, MIN(shot.h - s, cy - s / 2));
        EMCGrayImage *patch = [shot cropLeft:left top:top w:s h:s];
        if (patch.stddev >= 12.0) {   // duz renk yamalar ayirt edici degil (MIN_STD)
            EMCImageTemplate *t = [self new];
            t.img = patch; t.offX = cx - left; t.offY = cy - top;
            return t;
        }
    }
    return nil;
}
@end

#pragma mark - Hedef (Target)

@implementation EMCTarget
- (instancetype)init {
    if ((self = [super init])) { _fx = 0.5; _fy = 0.5; }
    return self;
}
+ (instancetype)pkgOnly:(NSString *)pkg { EMCTarget *t = [self new]; t.pkg = pkg; return t; }
- (BOOL)hasIdentity { return _ident || _text || _desc || _hint; }
- (BOOL)hasBounds { return _right > _left && _bottom > _top; }
- (NSString *)findability {
    if (_ident) return @"kimliğiyle bulunur";
    if (_text)  return @"yazısıyla bulunur";
    if (_desc)  return @"açıklamasıyla bulunur";
    if (_hint)  return @"ipucu yazısıyla bulunur";
    return @"sadece konumla";
}
- (NSString *)shortName {
    NSString *s = _text ?: (_desc ?: _hint);
    if (s) return [NSString stringWithFormat:@"“%@”", EMCTake(s, 30)];
    if (_ident) {
        NSRange r = [_ident rangeOfString:@"/" options:NSBackwardsSearch];
        return r.location == NSNotFound ? _ident : [_ident substringFromIndex:r.location + 1];
    }
    return nil;
}
static BOOL EMCEq(NSString *a, NSString *b) { return (a == nil && b == nil) || [a isEqualToString:b]; }
- (BOOL)sameField:(EMCTarget *)o {
    if (!o || !EMCEq(_pkg, o.pkg)) return NO;
    if (_ident == nil && o.ident == nil) return EMCEq(_hint, o.hint) && EMCEq(_cls, o.cls);
    return EMCEq(_ident, o.ident);
}
- (NSDictionary *)json {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    if (_pkg) d[@"pkg"] = _pkg;
    if (_ident) d[@"id"] = _ident;
    if (_text) d[@"text"] = _text;
    if (_desc) d[@"desc"] = _desc;
    if (_hint) d[@"hint"] = _hint;
    if (_cls) d[@"cls"] = _cls;
    d[@"l"] = @(_left); d[@"t"] = @(_top); d[@"r"] = @(_right); d[@"b"] = @(_bottom);
    d[@"fx"] = @(_fx); d[@"fy"] = @(_fy); d[@"ed"] = @(_editable);
    return d;
}
+ (instancetype)fromJson:(NSDictionary *)o {
    if (![o isKindOfClass:NSDictionary.class]) return nil;
    EMCTarget *t = [self new];
    t.pkg = EMCJStr(o, @"pkg"); t.ident = EMCJStr(o, @"id"); t.text = EMCJStr(o, @"text");
    t.desc = EMCJStr(o, @"desc"); t.hint = EMCJStr(o, @"hint"); t.cls = EMCJStr(o, @"cls");
    t.left = (int)EMCJLong(o, @"l", 0); t.top = (int)EMCJLong(o, @"t", 0);
    t.right = (int)EMCJLong(o, @"r", 0); t.bottom = (int)EMCJLong(o, @"b", 0);
    t.fx = EMCJNum(o, @"fx", 0.5); t.fy = EMCJNum(o, @"fy", 0.5);
    t.editable = EMCJBool(o, @"ed", NO);
    return t;
}
@end

#pragma mark - Adim (Step)

@implementation EMCStep
- (instancetype)init {
    if ((self = [super init])) {
        _points = [NSMutableArray array]; _keys = [NSMutableArray array]; _variants = [NSMutableArray array];
    }
    return self;
}
- (NSArray<EMCTextVariant *> *)textVariants {
    if (_variants.count) return _variants;
    return @[[EMCTextVariant text:_text ?: @"" hearts:NO]];
}
- (NSArray<EMCTextVariant *> *)activeVariants {
    NSArray *v = [self textVariants];
    return _multi ? v : [v subarrayWithRange:NSMakeRange(0, 1)];
}
- (NSString *)describe {
    NSString *name = _target.shortName;
    switch (_action) {
        case EMCActionTap:       return name ? [@"Dokun: " stringByAppendingString:name] : @"Dokun";
        case EMCActionLongPress: return name ? [@"Uzun bas: " stringByAppendingString:name] : @"Uzun bas";
        case EMCActionSwipe:     return @"Kaydır";
        case EMCActionEnter:     return @"Klavyede Gönder tuşu";
        case EMCActionType: {
            NSArray<EMCTextVariant *> *vs = [self activeVariants];
            if (vs.count <= 1) {
                EMCTextVariant *v = vs.firstObject;
                return [NSString stringWithFormat:@"Yaz: “%@”%@", EMCTake(v.text ?: @"", 40), v.hearts ? @" + ❤️" : @""];
            }
            BOOL anyHeart = NO; for (EMCTextVariant *v in vs) anyHeart |= v.hearts;
            return [NSString stringWithFormat:@"Yaz: %lu yazıdan biri (%@)%@", (unsigned long)vs.count,
                    _shuffle ? @"rastgele" : @"sıralı", anyHeart ? @" ❤️" : @""];
        }
    }
    return @"?";
}
- (NSDictionary *)json {
    NSMutableArray *pts = [NSMutableArray array];
    for (EMCTouchPoint *p in _points) [pts addObject:@[@(p.x), @(p.y), @(p.t)]];
    NSMutableDictionary *o = [@{ @"action": EMCActionName(_action), @"points": pts,
                                 @"duration": @(_duration), @"delay": @(_delay) } mutableCopy];
    if (_target) o[@"target"] = _target.json;
    if (_text) o[@"text"] = _text;
    if (_keys.count) {
        NSMutableArray *k = [NSMutableArray array];
        for (EMCKeyTap *t in _keys) [k addObject:@[@(t.x), @(t.y), @(t.delay), @(t.duration)]];
        o[@"keys"] = k;
    }
    if (_image) o[@"img"] = _image.json;
    if (_variants.count) {
        NSMutableArray *v = [NSMutableArray array];
        for (EMCTextVariant *t in _variants) [v addObject:@{ @"t": t.text ?: @"", @"h": @(t.hearts) }];
        o[@"vars"] = v;
    }
    if (_multi) o[@"multi"] = @YES;
    if (_shuffle) o[@"shuffle"] = @YES;
    if (_keysText) o[@"kt"] = _keysText;
    return o;
}
// Android 2.3 oncesi kayitlar: "pkg" + "anchor" ("id:..", "t:..", "d:..")
static NSString *EMCLegacyPart(NSString *anchor, NSString *prefix) {
    return [anchor hasPrefix:prefix] ? [anchor substringFromIndex:prefix.length] : nil;
}
+ (instancetype)fromJson:(NSDictionary *)o {
    if (![o isKindOfClass:NSDictionary.class]) return nil;
    EMCStep *s = [self new];
    s.action = EMCActionFromName(o[@"action"]);
    for (NSArray *p in EMCJArr(o, @"points") ?: @[]) {
        if ([p isKindOfClass:NSArray.class] && p.count >= 2)
            [s.points addObject:[EMCTouchPoint x:[p[0] doubleValue] y:[p[1] doubleValue] t:p.count > 2 ? [p[2] longLongValue] : 0]];
    }
    s.duration = EMCJLong(o, @"duration", 0);
    s.delay = EMCJLong(o, @"delay", 0);
    NSDictionary *t = EMCJDict(o, @"target");
    if (t) s.target = [EMCTarget fromJson:t];
    else {
        NSString *pkg = EMCJStr(o, @"pkg"), *anchor = EMCJStr(o, @"anchor");
        if (pkg || anchor) {
            EMCTarget *lt = [EMCTarget new];
            lt.pkg = pkg; lt.ident = EMCLegacyPart(anchor, @"id:");
            lt.text = EMCLegacyPart(anchor, @"t:"); lt.desc = EMCLegacyPart(anchor, @"d:");
            s.target = lt;
        }
    }
    s.text = EMCJStr(o, @"text");
    for (NSArray *k in EMCJArr(o, @"keys") ?: @[]) {
        if (![k isKindOfClass:NSArray.class] || k.count < 4) continue;
        EMCKeyTap *kt = [EMCKeyTap new];
        kt.x = [k[0] doubleValue]; kt.y = [k[1] doubleValue]; kt.delay = [k[2] longLongValue]; kt.duration = [k[3] longLongValue];
        [s.keys addObject:kt];
    }
    NSDictionary *img = EMCJDict(o, @"img");
    if (img) s.image = [EMCImageTemplate fromJson:img];
    for (NSDictionary *v in EMCJArr(o, @"vars") ?: @[]) {
        if (![v isKindOfClass:NSDictionary.class]) continue;
        [s.variants addObject:[EMCTextVariant text:EMCJStr(v, @"t") ?: @"" hearts:EMCJBool(v, @"h", NO)]];
    }
    s.multi = EMCJBool(o, @"multi", NO);
    s.shuffle = EMCJBool(o, @"shuffle", NO);
    s.keysText = EMCJStr(o, @"kt");
    return s;
}
+ (EMCAction)classify:(NSArray<EMCTouchPoint *> *)points duration:(long long)duration {
    EMCTouchPoint *first = points.firstObject;
    CGFloat moved = 0;
    for (EMCTouchPoint *p in points) moved = MAX(moved, hypot(p.x - first.x, p.y - first.y));
    if (moved > EMC_SWIPE_THRESHOLD) return EMCActionSwipe;
    return duration >= EMC_LONG_PRESS_MS ? EMCActionLongPress : EMCActionTap;
}
@end

#pragma mark - Makro

@implementation EMCMacro
- (instancetype)init {
    if ((self = [super init])) { _steps = [NSMutableArray array]; _name = @"Kayıt"; _createdAt = (long long)(NSDate.date.timeIntervalSince1970 * 1000); }
    return self;
}
- (long long)totalMs {
    long long t = 0;
    for (EMCStep *s in _steps) t += s.delay + s.duration;
    return t;
}
- (BOOL)hasTypingSteps {
    for (EMCStep *s in _steps) if (s.action == EMCActionType || s.action == EMCActionEnter) return YES;
    return NO;
}
+ (NSString *)formatDuration:(long long)ms {
    long long sec = ms / 1000;
    if (sec < 60) return [NSString stringWithFormat:@"%.1f sn", ms / 1000.0];
    return [NSString stringWithFormat:@"%lld dk %lld sn", sec / 60, sec % 60];
}
- (NSString *)summary {
    NSMutableArray *parts = [NSMutableArray array];
    [parts addObject:[NSString stringWithFormat:@"%lu adım", (unsigned long)_steps.count]];
    [parts addObject:[EMCMacro formatDuration:self.totalMs]];
    [parts addObject:EMCRecordModeLabel(_mode)];
    int typing = 0; for (EMCStep *s in _steps) if (s.action == EMCActionType) typing++;
    if (typing) [parts addObject:[NSString stringWithFormat:@"%d yazı", typing]];
    return [parts componentsJoinedByString:@" · "];
}
- (NSDictionary *)json {
    NSMutableArray *arr = [NSMutableArray array];
    for (EMCStep *s in _steps) [arr addObject:s.json];
    return @{ @"id": @(_mid), @"name": _name ?: @"Kayıt", @"createdAt": @(_createdAt),
              @"screenW": @(_screenW), @"screenH": @(_screenH),
              @"mode": EMCRecordModeName(_mode), @"kb": @(_keyboard), @"steps": arr,
              @"platform": _fromAndroid ? @"android" : @"ios" };
}
+ (instancetype)fromJson:(NSDictionary *)o {
    if (![o isKindOfClass:NSDictionary.class]) return nil;
    EMCMacro *m = [self new];
    m.mid = EMCJLong(o, @"id", 0);
    m.name = EMCJStr(o, @"name") ?: @"Kayıt";
    m.createdAt = EMCJLong(o, @"createdAt", m.createdAt);
    m.screenW = (int)EMCJLong(o, @"screenW", 0);
    m.screenH = (int)EMCJLong(o, @"screenH", 0);
    m.mode = [EMCJStr(o, @"mode") isEqualToString:@"POSITION"] ? EMCRecordModePosition : EMCRecordModeSmart;
    m.keyboard = EMCJBool(o, @"kb", NO);
    m.fromAndroid = ![EMCJStr(o, @"platform") isEqualToString:@"ios"];
    for (NSDictionary *s in EMCJArr(o, @"steps") ?: @[]) {
        EMCStep *st = [EMCStep fromJson:s];
        if (st) [m.steps addObject:st];
    }
    return m;
}
@end

#pragma mark - Yazi secici (TextPicker + Hearts)

@implementation EMCTextPicker {
    NSMutableDictionary<NSNumber *, NSNumber *> *_sent, *_last;
}
- (instancetype)init {
    if ((self = [super init])) { _sent = [NSMutableDictionary dictionary]; _last = [NSMutableDictionary dictionary]; }
    return self;
}
static NSString *EMCHearts(void) {
    static NSArray *all;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ all = @[@"❤️", @"🧡", @"💛", @"💚", @"💙", @"💜", @"🤎", @"🖤", @"🤍", @"💖", @"💗", @"💕", @"💞", @"💓"]; });
    NSMutableString *s = [NSMutableString string];
    uint32_t n = arc4random_uniform(3) + 1;
    for (uint32_t i = 0; i < n; i++) [s appendString:all[arc4random_uniform((uint32_t)all.count)]];
    return s;
}
- (NSString *)pickForStep:(EMCStep *)step index:(NSInteger)idx number:(NSInteger *)number of:(NSInteger *)of {
    NSArray<EMCTextVariant *> *vs = [step activeVariants];
    NSInteger n = vs.count, i;
    NSNumber *key = @(idx);
    if (n == 1) i = 0;
    else if (step.shuffle) {
        i = arc4random_uniform((uint32_t)n);
        NSNumber *prev = _last[key];
        if (prev && i == prev.integerValue) i = (i + 1 + arc4random_uniform((uint32_t)(n - 1))) % n;
    } else {
        i = _sent[key].integerValue % n;
    }
    _sent[key] = @(_sent[key].integerValue + 1);
    _last[key] = @(i);
    if (number) *number = i + 1;
    if (of) *of = n;
    EMCTextVariant *v = vs[i];
    NSString *t = v.text ?: @"";
    if (v.hearts) {
        NSString *h = EMCHearts();
        t = [t stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length ? [NSString stringWithFormat:@"%@ %@", t, h] : h;
    }
    return t;
}
@end
