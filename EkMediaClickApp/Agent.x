// EkMedia Click iOS - uygulama ici ajan
// Her UIKit uygulamasina yuklenir; Android AccessibilityService'in "ekran icerigini okuma",
// "alana yazi yazma" ve "IME Gonder" islerini UIView agaci uzerinden yapar.
// SpringBoard ile tmp/ekmc/*.json + Darwin bildirimleri uzerinden konusur (bkz. Shared/EMCShared.h).
#import <UIKit/UIKit.h>
#import <float.h>
#import <notify.h>
#import <objc/runtime.h>
#import "../Shared/EMCShared.h"

@interface UIKeyboardImpl : UIView
+ (instancetype)activeInstance;
@end

static NSString *gBid, *gDir;
static int gRecTok = -1;
static CGRect gKbFrame;
static BOOL gKbVisible;
static long long gLastSeq;
static unsigned long gEvtCounter;

#pragma mark - Yardimcilar

static BOOL EMCRecording(void) {
    uint64_t s = 0;
    if (gRecTok >= 0) notify_get_state(gRecTok, &s);
    return s == 1;
}

static long long EMCEpochMs(void) { return (long long)(NSDate.date.timeIntervalSince1970 * 1000); }

static NSString *EMCClean(id s) {
    if ([s isKindOfClass:NSAttributedString.class]) s = [(NSAttributedString *)s string];
    if (![s isKindOfClass:NSString.class]) return nil;
    NSString *t = [(NSString *)s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!t.length) return nil;
    if (t.length > 200) t = [t substringWithRange:[t rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, 200)]];
    return t;
}

static NSString *EMCJ(NSDictionary *o, NSString *k) {
    if (![o isKindOfClass:NSDictionary.class]) return nil;
    id v = o[k];
    return ([v isKindOfClass:NSString.class] && [v length]) ? v : nil;
}
static double EMCJN(NSDictionary *o, NSString *k, double def) {
    if (![o isKindOfClass:NSDictionary.class]) return def;
    id v = o[k];
    return [v isKindOfClass:NSNumber.class] ? [v doubleValue] : def;
}

static BOOL EMCSame(NSString *a, NSString *b) {
    if (!a || !b) return NO;
    NSCharacterSet *ws = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    return [[a stringByTrimmingCharactersInSet:ws] isEqualToString:[b stringByTrimmingCharactersInSet:ws]];
}

static id<UICoordinateSpace> EMCFixed(void) { return UIScreen.mainScreen.fixedCoordinateSpace; }

static CGRect EMCScreenRect(UIView *v) {
    return [v convertRect:v.bounds toCoordinateSpace:EMCFixed()];
}

static NSArray<UIWindow *> *EMCWindows(void) {
    NSMutableArray<UIWindow *> *out = [NSMutableArray array];
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if ([s isKindOfClass:UIWindowScene.class])
            for (UIWindow *w in ((UIWindowScene *)s).windows) if (![out containsObject:w]) [out addObject:w];
    }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    for (UIWindow *w in UIApplication.sharedApplication.windows) if (![out containsObject:w]) [out addObject:w];
#pragma clang diagnostic pop
    [out sortUsingComparator:^NSComparisonResult(UIWindow *a, UIWindow *b) {
        if (a.windowLevel == b.windowLevel) return NSOrderedSame;
        return a.windowLevel > b.windowLevel ? NSOrderedAscending : NSOrderedDescending;   // ustteki once
    }];
    return out;
}

static BOOL EMCIsKeyboardWindow(UIWindow *w) {
    NSString *c = NSStringFromClass(w.class);
    return [c containsString:@"Keyboard"] || [c isEqualToString:@"UITextEffectsWindow"];
}

static BOOL EMCVisible(UIView *v) { return !v.hidden && v.alpha > 0.01; }

static BOOL EMCIsEditable(UIView *v) {
    if ([v isKindOfClass:UITextField.class]) return ((UITextField *)v).enabled;
    if ([v isKindOfClass:UITextView.class]) return ((UITextView *)v).editable;
    if ([v conformsToProtocol:@protocol(UITextInput)] && ![NSStringFromClass(v.class) hasPrefix:@"WK"])
        return v.canBecomeFirstResponder;
    return NO;
}

static NSString *EMCTextOf(UIView *v) {
    if ([v isKindOfClass:UILabel.class]) return EMCClean(((UILabel *)v).text);
    if ([v isKindOfClass:UIButton.class]) { UIButton *b = (UIButton *)v; return EMCClean(b.currentTitle ?: b.titleLabel.text); }
    if ([v isKindOfClass:UITextField.class]) return EMCClean(((UITextField *)v).text);
    if ([v isKindOfClass:UITextView.class]) return EMCClean(((UITextView *)v).text);
    if ([v isKindOfClass:UISegmentedControl.class]) {
        UISegmentedControl *s = (UISegmentedControl *)v;
        return s.selectedSegmentIndex >= 0 ? EMCClean([s titleForSegmentAtIndex:s.selectedSegmentIndex]) : nil;
    }
    return nil;
}

// Kap gorunumlerinde (hucre, ozel buton) tek bir yazi etiketi varsa onu kimlik olarak kullan
static void EMCCollectLabels(UIView *v, int depth, NSMutableArray *out) {
    if (depth > 3 || out.count > 1) return;
    for (UIView *s in v.subviews) {
        if (!EMCVisible(s)) continue;
        NSString *t = [s isKindOfClass:UILabel.class] ? EMCTextOf(s) : nil;
        if (t) [out addObject:t];
        else EMCCollectLabels(s, depth + 1, out);
    }
}
static NSString *EMCSingleLabelText(UIView *v) {
    NSMutableArray *labels = [NSMutableArray array];
    EMCCollectLabels(v, 0, labels);
    return labels.count == 1 ? labels[0] : nil;
}

static NSString *EMCPlaceholderOf(UIView *v) {
    if ([v isKindOfClass:UITextField.class]) {
        UITextField *f = (UITextField *)v;
        return EMCClean(f.placeholder ?: f.attributedPlaceholder.string);
    }
    @try {
        if ([v respondsToSelector:@selector(placeholder)]) return EMCClean([v valueForKey:@"placeholder"]);
        if ([v respondsToSelector:@selector(attributedPlaceholder)]) return EMCClean([v valueForKey:@"attributedPlaceholder"]);
    } @catch (NSException *e) {}
    return nil;
}

static NSString *EMCFieldText(UIView *v) {
    if ([v isKindOfClass:UITextField.class]) return ((UITextField *)v).text ?: @"";
    if ([v isKindOfClass:UITextView.class]) return ((UITextView *)v).text ?: @"";
    if ([v conformsToProtocol:@protocol(UITextInput)]) {
        UIView<UITextInput> *ti = (UIView<UITextInput> *)v;
        UITextRange *all = [ti textRangeFromPosition:ti.beginningOfDocument toPosition:ti.endOfDocument];
        return all ? ([ti textInRange:all] ?: @"") : @"";
    }
    return @"";
}

static BOOL EMCEnabled(UIView *v) {
    for (UIView *x = v; x; x = x.superview) {
        if ([x isKindOfClass:UIControl.class] && !((UIControl *)x).enabled) return NO;
        if (x != v && !x.userInteractionEnabled) return NO;
    }
    return YES;
}

static NSNumber *EMCNum(double d) { return @(isfinite(d) ? d : 0); }

// Android ClickService.targetAt / fieldTarget karsiligi
static NSDictionary *EMCTargetDict(UIView *v, CGPoint p, BOOL usePoint) {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    if (gBid) d[@"pkg"] = gBid;
    BOOL ed = EMCIsEditable(v);
    NSString *ident = EMCClean(v.accessibilityIdentifier);
    NSString *text = ed ? nil : (EMCTextOf(v) ?: EMCSingleLabelText(v));   // alanlarin icerigi degisir: kimlik sayilmaz
    NSString *desc = ed ? nil : EMCClean(v.accessibilityLabel);
    if ([desc isEqualToString:text]) desc = nil;
    NSString *hint = EMCPlaceholderOf(v);
    if (ident) d[@"id"] = ident;
    if (text) d[@"text"] = text;
    if (desc) d[@"desc"] = desc;
    if (hint) d[@"hint"] = hint;
    d[@"cls"] = NSStringFromClass(v.class);
    CGRect r = EMCScreenRect(v);
    d[@"l"] = @((int)lround(CGRectGetMinX(r))); d[@"t"] = @((int)lround(CGRectGetMinY(r)));
    d[@"r"] = @((int)lround(CGRectGetMaxX(r))); d[@"b"] = @((int)lround(CGRectGetMaxY(r)));
    double fx = 0.5, fy = 0.5;
    if (usePoint && r.size.width > 0 && r.size.height > 0) {
        fx = MIN(1, MAX(0, (p.x - r.origin.x) / r.size.width));
        fy = MIN(1, MAX(0, (p.y - r.origin.y) / r.size.height));
    }
    d[@"fx"] = EMCNum(fx); d[@"fy"] = EMCNum(fy);
    d[@"ed"] = @(ed);
    return d;
}

// Dokunulan en ic gorunumden, anlamli (tiklanabilir / kimlikli) ataya cik
static UIView *EMCMeaningful(UIView *v) {
    UIView *cur = v;
    for (int i = 0; cur && i < 10; i++, cur = cur.superview) {
        if ([cur isKindOfClass:UIWindow.class]) break;
        if (EMCIsEditable(cur) || [cur isKindOfClass:UIControl.class] || EMCClean(cur.accessibilityIdentifier) ||
            [cur isKindOfClass:UITableViewCell.class] || [cur isKindOfClass:UICollectionViewCell.class] ||
            (cur.isAccessibilityElement && EMCClean(cur.accessibilityLabel)))
            return cur;
    }
    return v;
}

#pragma mark - Ilk yanitlayici (first responder)

static __weak id gFoundFR;
@interface UIResponder (EMCFirstResponder)
- (void)emc_reportFirstResponder:(id)sender;
@end
@implementation UIResponder (EMCFirstResponder)
- (void)emc_reportFirstResponder:(id)sender { gFoundFR = self; }
@end

static UIView *EMCFirstResponder(void) {
    gFoundFR = nil;
    [UIApplication.sharedApplication sendAction:@selector(emc_reportFirstResponder:) to:nil from:nil forEvent:nil];
    id r = gFoundFR;
    return [r isKindOfClass:UIView.class] ? r : nil;
}

#pragma mark - Agac tarama

typedef BOOL (^EMCViewFilter)(UIView *v);

static void EMCWalk(UIView *v, EMCViewFilter f, NSMutableArray<UIView *> *out, CGRect screen) {
    if (!EMCVisible(v)) return;
    if (f(v)) {
        CGRect r = EMCScreenRect(v);
        if (r.size.width > 0 && r.size.height > 0 && CGRectIntersectsRect(r, screen)) [out addObject:v];
    }
    for (UIView *s in v.subviews) EMCWalk(s, f, out, screen);
}

static NSArray<UIView *> *EMCFindViews(EMCViewFilter f) {
    NSMutableArray *out = [NSMutableArray array];
    CGRect screen = EMCFixed().bounds;
    for (UIWindow *w in EMCWindows()) {
        if (!EMCVisible(w) || EMCIsKeyboardWindow(w)) continue;
        EMCWalk(w, f, out, screen);
    }
    return out;
}

static double EMCDistToRect(CGPoint p, CGRect r) {
    double dx = MAX(MAX(CGRectGetMinX(r) - p.x, 0), p.x - CGRectGetMaxX(r));
    double dy = MAX(MAX(CGRectGetMinY(r) - p.y, 0), p.y - CGRectGetMaxY(r));
    return hypot(dx, dy);
}

static BOOL EMCHasBounds(NSDictionary *t) { return EMCJN(t, @"r", 0) > EMCJN(t, @"l", 0) && EMCJN(t, @"b", 0) > EMCJN(t, @"t", 0); }
static CGPoint EMCRecordedCenter(NSDictionary *t, double sx, double sy) {
    return CGPointMake((EMCJN(t, @"l", 0) + EMCJN(t, @"r", 0)) / 2 * sx, (EMCJN(t, @"t", 0) + EMCJN(t, @"b", 0)) / 2 * sy);
}

#pragma mark - Islemler

static NSDictionary *EMCOpHit(NSDictionary *a) {
    CGPoint p = CGPointMake(EMCJN(a, @"x", 0), EMCJN(a, @"y", 0));
    BOOL kb = gKbVisible && CGRectContainsPoint(gKbFrame, p);
    if (kb) return @{ @"ok": @YES, @"kb": @YES };
    for (UIWindow *w in EMCWindows()) {
        if (!EMCVisible(w)) continue;
        CGPoint lp = [w convertPoint:p fromCoordinateSpace:EMCFixed()];
        if (!CGRectContainsPoint(w.bounds, lp)) continue;
        UIView *h = [w hitTest:lp withEvent:nil];
        if (!h) continue;
        if (EMCIsKeyboardWindow(w)) return @{ @"ok": @YES, @"kb": @YES };
        return @{ @"ok": @YES, @"kb": @NO, @"target": EMCTargetDict(EMCMeaningful(h), p, YES) };
    }
    return @{ @"ok": @YES, @"kb": @NO };
}

// Android ClickService.find birebir mantik
static NSDictionary *EMCOpFind(NSDictionary *a) {
    NSDictionary *t = [a[@"target"] isKindOfClass:NSDictionary.class] ? a[@"target"] : @{};
    double sx = EMCJN(a, @"sx", 1), sy = EMCJN(a, @"sy", 1);
    NSString *ident = EMCJ(t, @"id"), *text = EMCJ(t, @"text"), *desc = EMCJ(t, @"desc"), *hint = EMCJ(t, @"hint");
    if (!ident && !text && !desc && !hint) return @{ @"ok": @YES, @"found": @NO, @"problem": @"öğenin adı/kimliği yok" };

    NSArray<UIView *> *cands = EMCFindViews(^BOOL(UIView *v) {
        if (ident) return [EMCClean(v.accessibilityIdentifier) isEqualToString:ident];
        if (text) return EMCSame(EMCTextOf(v), text);
        if (desc) return EMCSame(EMCClean(v.accessibilityLabel), desc);
        return EMCSame(EMCPlaceholderOf(v), hint);
    });
    CGRect screen = EMCFixed().bounds;
    NSMutableArray<UIView *> *views = [NSMutableArray array];
    NSMutableArray<NSValue *> *rects = [NSMutableArray array];
    for (UIView *v in cands) { [views addObject:v]; [rects addObject:[NSValue valueWithCGRect:CGRectIntersection(EMCScreenRect(v), screen)]]; }

    // baska bir adayi iceren kaplari at (en icteki kalsin), ayni dikdortgenleri tekille
    NSMutableArray<NSNumber *> *inner = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (NSUInteger i = 0; i < views.count; i++) {
        CGRect ri = rects[i].CGRectValue;
        BOOL container = NO;
        for (NSUInteger j = 0; j < views.count && !container; j++) {
            if (i == j) continue;
            CGRect rj = rects[j].CGRectValue;
            if (!CGRectEqualToRect(ri, rj) && CGRectContainsRect(ri, rj)) container = YES;
        }
        if (container) continue;
        if ([seen containsObject:NSStringFromCGRect(ri)]) continue;
        [seen addObject:NSStringFromCGRect(ri)];
        [inner addObject:@(i)];
    }
    if (!inner.count) return @{ @"ok": @YES, @"found": @NO, @"problem": @"ekranda bulunamadı" };

    NSArray<NSNumber *> *pool = inner;
    if (ident && text) {
        NSMutableArray *same = [NSMutableArray array];
        for (NSNumber *i in inner) if (EMCSame(EMCTextOf(views[i.unsignedIntegerValue]), text)) [same addObject:i];
        if (same.count) pool = same;
    }
    NSUInteger pick;
    if (pool.count == 1) pick = pool[0].unsignedIntegerValue;
    else {
        if (!EMCHasBounds(t))
            return @{ @"ok": @YES, @"found": @NO, @"matches": @(pool.count),
                      @"problem": [NSString stringWithFormat:@"%lu benzer öğe var, hangisi olduğu belirsiz", (unsigned long)pool.count] };
        CGPoint c = EMCRecordedCenter(t, sx, sy);
        double best = DBL_MAX; pick = pool[0].unsignedIntegerValue;
        for (NSNumber *i in pool) {
            double d = EMCDistToRect(c, rects[i.unsignedIntegerValue].CGRectValue);
            if (d < best) { best = d; pick = i.unsignedIntegerValue; }
        }
        if (best > 80)
            return @{ @"ok": @YES, @"found": @NO, @"matches": @(pool.count),
                      @"problem": [NSString stringWithFormat:@"%lu benzer öğe var ve hiçbiri kayıttaki yerde değil", (unsigned long)pool.count] };
    }
    CGRect r = rects[pick].CGRectValue;
    return @{ @"ok": @YES, @"found": @YES, @"enabled": @(EMCEnabled(views[pick])), @"matches": @(pool.count),
              @"rect": @[EMCNum(round(r.origin.x)), EMCNum(round(r.origin.y)), EMCNum(round(r.size.width)), EMCNum(round(r.size.height))] };
}

static BOOL EMCFieldMatches(UIView *v, NSDictionary *t) {
    NSString *ident = EMCJ(t, @"id"), *hint = EMCJ(t, @"hint"), *desc = EMCJ(t, @"desc");
    if (ident) return [EMCClean(v.accessibilityIdentifier) isEqualToString:ident];
    if (hint) return EMCSame(EMCPlaceholderOf(v), hint);
    if (desc) return EMCSame(EMCClean(v.accessibilityLabel), desc);
    return NO;
}

// Android waitForField karsiligi
static UIView *EMCResolveField(NSDictionary *t) {
    UIView *fr = EMCFirstResponder();
    BOOL hasIdent = EMCJ(t, @"id") || EMCJ(t, @"hint") || EMCJ(t, @"desc");
    if (fr && EMCIsEditable(fr) && (!hasIdent || EMCFieldMatches(fr, t))) return fr;
    NSArray<UIView *> *eds = EMCFindViews(^BOOL(UIView *v) { return EMCIsEditable(v); });
    NSMutableArray<UIView *> *pool = [NSMutableArray array];
    if (hasIdent) for (UIView *v in eds) if (EMCFieldMatches(v, t)) [pool addObject:v];
    if (!pool.count && eds.count == 1) [pool addObject:eds[0]];
    if (!pool.count) return (fr && EMCIsEditable(fr)) ? fr : nil;
    if (pool.count == 1 || !EMCHasBounds(t)) return pool[0];
    CGPoint c = EMCRecordedCenter(t, 1, 1);
    UIView *best = pool[0]; double bd = DBL_MAX;
    for (UIView *v in pool) { double d = EMCDistToRect(c, EMCScreenRect(v)); if (d < bd) { bd = d; best = v; } }
    return best;
}

static void EMCReplaceAll(UIView *v, NSString *text) {
    if (![v conformsToProtocol:@protocol(UITextInput)]) return;
    UIView<UITextInput> *f = (UIView<UITextInput> *)v;
    UITextRange *all = [f textRangeFromPosition:f.beginningOfDocument toPosition:f.endOfDocument];
    if (all && !all.isEmpty) f.selectedTextRange = all;     // insertText secimi degistirir
    if (text.length) [f insertText:text];                     // klavyeyle ayni yol: delegate + EditingChanged tetiklenir
    else if (all && !all.isEmpty) [f deleteBackward];
}

static void EMCSetTextDirect(UIView *v, NSString *text) {
    if ([v isKindOfClass:UITextField.class]) {
        UITextField *f = (UITextField *)v;
        f.text = text;
        [f sendActionsForControlEvents:UIControlEventEditingChanged];
        [NSNotificationCenter.defaultCenter postNotificationName:UITextFieldTextDidChangeNotification object:f];
    } else if ([v isKindOfClass:UITextView.class]) {
        UITextView *tv = (UITextView *)v;
        tv.text = text;
        if ([tv.delegate respondsToSelector:@selector(textViewDidChange:)]) [tv.delegate textViewDidChange:tv];
        [NSNotificationCenter.defaultCenter postNotificationName:UITextViewTextDidChangeNotification object:tv];
    }
}

static void EMCOpType(NSDictionary *a, void (^done)(NSDictionary *)) {
    NSString *text = [a[@"text"] isKindOfClass:NSString.class] ? a[@"text"] : @"";
    UIView *f = EMCResolveField(a[@"target"]);
    if (!f) { done(@{ @"ok": @NO, @"code": @"nofield", @"problem": @"yazı alanı bulunamadı" }); return; }
    BOOL wasFR = f.isFirstResponder;
    if (!wasFR) [f becomeFirstResponder];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((wasFR ? 0.02 : 0.2) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        NSString *how = @"insertText";
        EMCReplaceAll(f, text);
        if (!EMCSame(EMCFieldText(f), text) && !(text.length == 0 && EMCFieldText(f).length == 0)) {
            EMCSetTextDirect(f, text);
            how = @"doğrudan";
        }
        NSString *now = EMCFieldText(f);
        BOOL ok = EMCSame(now, text) || (text.length == 0 && now.length == 0);
        done(@{ @"ok": @(ok), @"how": how, @"text": now ?: @"", @"focused": @(f.isFirstResponder),
                @"code": ok ? @"" : @"mismatch",
                @"problem": ok ? @"" : [NSString stringWithFormat:@"yazı alana yazılamadı (alan: “%@”)", now] });
    });
}

static void EMCOpEnter(NSDictionary *a, void (^done)(NSDictionary *)) {
    UIView *f = EMCResolveField(a[@"target"]);
    if (!f) { done(@{ @"ok": @NO, @"code": @"nofield", @"problem": @"yazı alanı bulunamadı" }); return; }
    NSString *before = EMCFieldText(f);
    if ([f isKindOfClass:UITextField.class]) {
        // Klavyedeki Return/Gonder tusunun UIKit'teki karsiligi
        UITextField *tf = (UITextField *)f;
        if ([tf.delegate respondsToSelector:@selector(textFieldShouldReturn:)]) [tf.delegate textFieldShouldReturn:tf];
        [tf sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
        [tf sendActionsForControlEvents:UIControlEventEditingDidEndOnExit];
    } else if ([f conformsToProtocol:@protocol(UIKeyInput)]) {
        // Cok satirli alanlar: "\n" girdisi; mesajlasma uygulamalari bunu delegate'te "gonder" olarak yakalar
        [(id<UIKeyInput>)f insertText:@"\n"];
    }
    __weak UIView *wf = f;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIView *sf = wf;
        NSString *after = sf ? EMCFieldText(sf) : @"";
        NSString *effect;
        if (!sf || !sf.window) effect = @"closed";
        else if (before.length && !after.length) effect = @"cleared";
        else if (!sf.isFirstResponder || !gKbVisible) effect = @"closed";
        else if (![after isEqualToString:before]) effect = @"changed";
        else effect = @"none";
        done(@{ @"ok": @YES, @"effect": effect, @"before": before ?: @"", @"after": after ?: @"" });
    });
}

#pragma mark - Kayit olaylari

static void EMCEmit(NSDictionary *evt) {
    if (!gDir) return;
    NSData *d = [NSJSONSerialization dataWithJSONObject:evt options:0 error:nil];
    if (!d) return;
    NSString *name = [NSString stringWithFormat:@"%@%013lld-%06lu.json", EMC_EVT_PREFIX, EMCEpochMs(), ++gEvtCounter];
    [d writeToFile:[gDir stringByAppendingPathComponent:name] atomically:YES];
    notify_post(EMC_N_EVT);
}

static __weak UIView *gPendingField;
static NSUInteger gPendingGen;

static void EMCFlushText(void) {
    UIView *f = gPendingField;
    gPendingField = nil;
    gPendingGen++;
    if (!f) return;
    BOOL secure = [f respondsToSelector:@selector(isSecureTextEntry)] && [(id<UITextInputTraits>)f isSecureTextEntry];
    EMCEmit(@{ @"type": @"text", @"field": EMCTargetDict(f, CGPointZero, NO), @"text": secure ? @"" : EMCFieldText(f), @"secure": @(secure) });
}

static void EMCTextChanged(id obj) {
    if (![obj isKindOfClass:UIView.class] || !EMCRecording()) return;
    UIView *v = obj;
    if (gPendingField && gPendingField != v) EMCFlushText();
    gPendingField = v;
    NSUInteger gen = ++gPendingGen;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (gen == gPendingGen) EMCFlushText();
    });
}

static NSUInteger EMCNewlines(NSString *s) { return [s componentsSeparatedByString:@"\n"].count; }

%group KeyboardReturn
%hook UIKeyboardImpl
// Kullanici klavyede Return/Gonder tusuna bastiginda (yalnizca akilli kayit sirasinda) ENTER adimi uret
- (void)handleKeyWithString:(NSString *)s forKeyEvent:(id)event executionContext:(id)ctx {
    if (![s isEqualToString:@"\n"] || !EMCRecording()) { %orig; return; }
    UIView *f = EMCFirstResponder();
    NSString *before = f ? EMCFieldText(f) : nil;
    EMCFlushText();
    %orig;
    if (!f) return;
    NSDictionary *field = EMCTargetDict(f, CGPointZero, NO);
    if ([f isKindOfClass:UITextField.class]) {
        EMCEmit(@{ @"type": @"enter", @"field": field, @"before": before ?: @"" });
        return;
    }
    // Cok satirli alan: "\n" yaziya eklendiyse bu sadece yeni satirdir; eklenmediyse uygulama gonder olarak yakaladi
    dispatch_async(dispatch_get_main_queue(), ^{
        if (EMCNewlines(EMCFieldText(f)) <= EMCNewlines(before)) EMCEmit(@{ @"type": @"enter", @"field": field, @"before": before ?: @"" });
    });
}
%end
%end

#pragma mark - Istek isleme

static void EMCWriteResponse(long long seq, NSDictionary *res) {
    NSMutableDictionary *m = [res mutableCopy] ?: [NSMutableDictionary dictionary];
    m[@"seq"] = @(seq);
    NSData *d = [NSJSONSerialization dataWithJSONObject:m options:0 error:nil];
    if (!d) d = [NSJSONSerialization dataWithJSONObject:@{ @"seq": @(seq), @"ok": @NO, @"code": @"error", @"problem": @"cevap kodlanamadı" } options:0 error:nil];
    [d writeToFile:[gDir stringByAppendingPathComponent:EMC_RES_FILE] atomically:YES];
    notify_post(EMC_N_RES);
}

static void EMCHandleRequest(void) {
    if (!gDir) return;
    NSString *reqPath = [gDir stringByAppendingPathComponent:EMC_REQ_FILE];
    NSData *d = [NSData dataWithContentsOfFile:reqPath];
    if (!d) return;
    NSDictionary *req = [NSJSONSerialization JSONObjectWithData:d options:0 error:nil];
    if (![req isKindOfClass:NSDictionary.class] || ![EMCJ(req, @"bid") isEqualToString:gBid]) return;
    long long seq = [req[@"seq"] longLongValue];
    if (seq == gLastSeq) return;
    gLastSeq = seq;
    [NSFileManager.defaultManager removeItemAtPath:reqPath error:nil];

    NSString *op = EMCJ(req, @"op");
    NSDictionary *args = [req[@"args"] isKindOfClass:NSDictionary.class] ? req[@"args"] : @{};
    void (^reply)(NSDictionary *) = ^(NSDictionary *res) { EMCWriteResponse(seq, res); };
    @try {
        if ([op isEqualToString:@"hit"]) reply(EMCOpHit(args));
        else if ([op isEqualToString:@"find"]) reply(EMCOpFind(args));
        else if ([op isEqualToString:@"type"]) EMCOpType(args, reply);
        else if ([op isEqualToString:@"enter"]) EMCOpEnter(args, reply);
        else if ([op isEqualToString:@"text"]) {
            UIView *f = EMCResolveField(args[@"target"]);
            reply(f ? @{ @"ok": @YES, @"text": EMCFieldText(f) } : @{ @"ok": @NO, @"code": @"nofield", @"problem": @"yazı alanı bulunamadı" });
        }
        else if ([op isEqualToString:@"kb"]) reply(@{ @"ok": @YES, @"visible": @(gKbVisible) });
        else reply(@{ @"ok": @NO, @"code": @"badop", @"problem": [NSString stringWithFormat:@"bilinmeyen istek: %@", op] });
    } @catch (NSException *e) {
        reply(@{ @"ok": @NO, @"code": @"error", @"problem": [NSString stringWithFormat:@"ajan hatası: %@", e.reason] });
    }
}

%ctor {
    @autoreleasepool {
        NSBundle *mb = NSBundle.mainBundle;
        gBid = mb.bundleIdentifier;
        // Sadece gercek uygulamalar: SpringBoard, eklenti (.appex) ve daemon'lar haric
        if (!gBid || ![mb.bundlePath hasSuffix:@".app"] || [gBid isEqualToString:EMC_SB_BUNDLE]) return;

        gDir = [NSTemporaryDirectory() stringByAppendingPathComponent:EMC_IPC_SUBDIR];
        [NSFileManager.defaultManager createDirectoryAtPath:gDir withIntermediateDirectories:YES attributes:nil error:nil];

        notify_register_check(EMC_N_REC, &gRecTok);
        int reqTok;
        notify_register_dispatch(EMC_N_REQ, &reqTok, dispatch_get_main_queue(), ^(int t) { EMCHandleRequest(); });

        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        NSOperationQueue *mq = NSOperationQueue.mainQueue;
        [nc addObserverForName:UIKeyboardWillChangeFrameNotification object:nil queue:mq usingBlock:^(NSNotification *n) {
            CGRect r = [n.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
            r = [UIScreen.mainScreen.coordinateSpace convertRect:r toCoordinateSpace:EMCFixed()];
            gKbFrame = r;
            gKbVisible = r.size.height > 1 && CGRectIntersectsRect(r, EMCFixed().bounds);
        }];
        [nc addObserverForName:UIKeyboardDidHideNotification object:nil queue:mq usingBlock:^(NSNotification *n) { gKbVisible = NO; }];
        [nc addObserverForName:UITextFieldTextDidChangeNotification object:nil queue:mq usingBlock:^(NSNotification *n) { EMCTextChanged(n.object); }];
        [nc addObserverForName:UITextViewTextDidChangeNotification object:nil queue:mq usingBlock:^(NSNotification *n) { EMCTextChanged(n.object); }];

        Class kb = objc_getClass("UIKeyboardImpl");
        if (kb && class_getInstanceMethod(kb, @selector(handleKeyWithString:forKeyEvent:executionContext:))) %init(KeyboardReturn);
    }
}
