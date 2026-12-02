// EkMedia Click iOS - veri modeli (Android 2.7 Macro.kt ile ayni JSON bicimi)
// Koordinatlar iOS'ta "point" cinsinden ve portre (fixedCoordinateSpace) eksenindedir.
// Android yedegi ice aktarilinca screenW/screenH oranindan otomatik olceklenir.
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, EMCAction) {
    EMCActionTap = 0,
    EMCActionLongPress,
    EMCActionSwipe,
    EMCActionType,
    EMCActionEnter,
};

typedef NS_ENUM(NSInteger, EMCRecordMode) {
    EMCRecordModeSmart = 0,   // "Akilli gorev"
    EMCRecordModePosition,    // "Dokunma kaydi"
};

#define EMC_LONG_PRESS_MS   500
#define EMC_SWIPE_THRESHOLD 12.0   // pt (Android: 24 px)

#ifdef __cplusplus
extern "C" {
#endif
NSString *EMCActionName(EMCAction a);
EMCAction EMCActionFromName(id s);
NSString *EMCRecordModeName(EMCRecordMode m);
NSString *EMCRecordModeLabel(EMCRecordMode m);
BOOL EMCSameText(NSString *a, NSString *b);
long long EMCNowMs(void);
CGSize EMCScreenSize(void);   // portre, point

// Guvenli JSON okuyuculari (NSNull / eksik anahtar / tur hatasi toleransli)
NSString *EMCJStr(NSDictionary *o, NSString *k);
double EMCJNum(NSDictionary *o, NSString *k, double def);
long long EMCJLong(NSDictionary *o, NSString *k, long long def);
BOOL EMCJBool(NSDictionary *o, NSString *k, BOOL def);
NSArray *EMCJArr(NSDictionary *o, NSString *k);
NSDictionary *EMCJDict(NSDictionary *o, NSString *k);
#ifdef __cplusplus
}
#endif

@interface EMCTouchPoint : NSObject
@property (nonatomic) CGFloat x, y;
@property (nonatomic) long long t;   // ms, dokunmanin basindan itibaren
+ (instancetype)x:(CGFloat)x y:(CGFloat)y t:(long long)t;
@end

@interface EMCKeyTap : NSObject
@property (nonatomic) CGFloat x, y;
@property (nonatomic) long long delay, duration;
@end

@interface EMCTextVariant : NSObject
@property (nonatomic, copy) NSString *text;
@property (nonatomic) BOOL hearts;
+ (instancetype)text:(NSString *)t hearts:(BOOL)h;
@end

@interface EMCGrayImage : NSObject
@property (nonatomic, readonly) int w, h;
@property (nonatomic, readonly, strong) NSData *data;
- (instancetype)initWithW:(int)w h:(int)h data:(NSData *)data;
- (const uint8_t *)px;
- (EMCGrayImage *)downsample:(int)f;
- (EMCGrayImage *)cropLeft:(int)l top:(int)t w:(int)cw h:(int)ch;
- (double)stddev;
@end

@interface EMCImageTemplate : NSObject
@property (nonatomic, strong) EMCGrayImage *img;
@property (nonatomic) int offX, offY;
- (NSDictionary *)json;
+ (instancetype)fromJson:(NSDictionary *)o;
+ (instancetype)aroundShot:(EMCGrayImage *)shot x:(CGFloat)x y:(CGFloat)y toShot:(CGFloat)k sizes:(NSArray<NSNumber *> *)sizes;
@end

@interface EMCTarget : NSObject
@property (nonatomic, copy) NSString *pkg, *ident, *text, *desc, *hint, *cls;
@property (nonatomic) int left, top, right, bottom;
@property (nonatomic) CGFloat fx, fy;
@property (nonatomic) BOOL editable;
+ (instancetype)pkgOnly:(NSString *)pkg;
- (BOOL)hasIdentity;
- (BOOL)hasBounds;
- (NSString *)shortName;
- (NSString *)findability;
- (BOOL)sameField:(EMCTarget *)o;
- (NSDictionary *)json;
+ (instancetype)fromJson:(NSDictionary *)o;
@end

@interface EMCStep : NSObject
@property (nonatomic) EMCAction action;
@property (nonatomic, strong) NSMutableArray<EMCTouchPoint *> *points;
@property (nonatomic) long long duration, delay;
@property (nonatomic, strong) EMCTarget *target;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, strong) NSMutableArray<EMCKeyTap *> *keys;
@property (nonatomic, strong) EMCImageTemplate *image;
@property (nonatomic, strong) NSMutableArray<EMCTextVariant *> *variants;
@property (nonatomic) BOOL multi, shuffle;
@property (nonatomic, copy) NSString *keysText;
- (NSArray<EMCTextVariant *> *)textVariants;
- (NSArray<EMCTextVariant *> *)activeVariants;
- (NSString *)describe;
- (NSDictionary *)json;
+ (instancetype)fromJson:(NSDictionary *)o;
+ (EMCAction)classify:(NSArray<EMCTouchPoint *> *)points duration:(long long)duration;
@end

@interface EMCMacro : NSObject
@property (nonatomic) long long mid;
@property (nonatomic, copy) NSString *name;
@property (nonatomic) long long createdAt;
@property (nonatomic) int screenW, screenH;
@property (nonatomic, strong) NSMutableArray<EMCStep *> *steps;
@property (nonatomic) EMCRecordMode mode;
@property (nonatomic) BOOL keyboard;
@property (nonatomic) BOOL fromAndroid;   // Android yedeginden geldi: paket adlari/kimlikler iOS'ta gecersiz
- (long long)totalMs;
- (BOOL)hasTypingSteps;
- (NSString *)summary;
- (NSDictionary *)json;
+ (instancetype)fromJson:(NSDictionary *)o;
+ (NSString *)formatDuration:(long long)ms;
@end

// Android Hearts + TextPicker birebir
@interface EMCTextPicker : NSObject
- (NSString *)pickForStep:(EMCStep *)step index:(NSInteger)idx number:(NSInteger *)number of:(NSInteger *)of;
@end
