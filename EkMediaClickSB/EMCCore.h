// EkMedia Click iOS - ayarlar, calisma gunlugu, kayit deposu
#import "EMCModels.h"

@interface EMCPrefs : NSObject
+ (instancetype)shared;
@property (nonatomic) float speed;           // 0.25 .. 8
@property (nonatomic) int repeat;            // 0 = sonsuz, 1..99
@property (nonatomic) int repeatGapSec;      // 0..60
@property (nonatomic) int verifyMode;        // 0 kapali, 1 uygulama kontrolu
@property (nonatomic) int waitTimeoutSec;    // 3..60
@property (nonatomic) int countdownSec;      // 0..10
@property (nonatomic) BOOL humanize;
@property (nonatomic) BOOL volumeStop;       // ses azaltma tusu oynatmayi durdurur
@property (nonatomic) CGPoint bubblePos;
+ (NSArray<NSNumber *> *)speedChoices;
+ (NSString *)speedLabel:(float)s;
+ (NSString *)repeatLabel:(int)n;
@end

@interface EMCLog : NSObject
+ (void)start:(NSString *)title;
+ (void)add:(NSString *)line;
+ (NSString *)text;
@end

@interface EMCStore : NSObject
+ (instancetype)shared;
@property (nonatomic, readonly) NSArray<EMCMacro *> *macros;
+ (NSString *)dataDir;
+ (NSString *)backupPath;
- (void)load;
- (void)save;
- (void)addMacro:(EMCMacro *)m;
- (void)removeMacro:(EMCMacro *)m;
- (void)macroChanged:(EMCMacro *)m;
- (EMCMacro *)macroWithId:(long long)mid;
- (NSString *)exportBackup:(NSError **)err;           // yedek dosya yolunu dondurur
- (NSInteger)importBackupFrom:(NSString *)path error:(NSError **)err;  // eklenen kayit sayisi
@end
