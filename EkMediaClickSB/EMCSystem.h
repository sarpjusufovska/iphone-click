// EkMedia Click iOS - sistem katmani (SpringBoard icinde calisir)
//   EMCTouch  : IOHIDEvent ile sistem geneli parmak dokunusu (Android dispatchGesture karsiligi)
//   EMCScreen : ekran goruntusu -> gri goruntu + sablon eslestirme (Android ImageMatcher birebir)
//   EMCIPC    : on plandaki uygulamanin ajaniyla konusma
#import "EMCModels.h"

@interface EMCTouch : NSObject
+ (BOOL)available;
// Hepsi BLOKLAR: ana is parcaciginda (main thread) cagirmayin.
+ (void)tapAt:(CGPoint)p durationMs:(long long)ms;
// points: portre point koordinatlari, t ms. Her nokta (x*sx+ox, y*sy+oy), zaman t*timeScale.
+ (void)performPath:(NSArray<EMCTouchPoint *> *)points sx:(CGFloat)sx sy:(CGFloat)sy offset:(CGPoint)off timeScale:(double)k;
@end

@interface EMCScreen : NSObject
// Ekranin point cozunurlugunde gri kopyasi (iPhone 7 Plus: 414x736). Her is parcacigindan cagrilabilir.
+ (EMCGrayImage *)captureGray;
// Android ImageMatcher.find: en iyi eslesmeyi (sol-ust) ve benzerlik skorunu verir; yoksa NO
+ (BOOL)match:(EMCGrayImage *)screen template:(EMCGrayImage *)tpl priorLeft:(float)pl priorTop:(float)pt
      outLeft:(int *)ol outTop:(int *)ot score:(float *)score;
@end

@interface EMCIPC : NSObject
+ (void)setup;
+ (NSString *)frontBundleID;   // nil = ana ekran / kilit ekrani
+ (NSString *)frontBundleIDOrSB;
// Bloklayan istek (main thread DISINDA). Cevap: @{ok, code, problem, ...}
+ (NSDictionary *)request:(NSString *)op args:(NSDictionary *)args timeout:(double)sec;
// Asenkron istek; completion main thread'de
+ (void)requestAsync:(NSString *)op args:(NSDictionary *)args timeout:(double)sec completion:(void (^)(NSDictionary *res))cb;
+ (void)setRecording:(BOOL)on;
@property (class, nonatomic, copy) void (^eventHandler)(NSDictionary *evt);   // main thread
@end
