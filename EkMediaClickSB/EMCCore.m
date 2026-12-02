#import "EMCCore.h"

#pragma mark - Ayarlar

@implementation EMCPrefs {
    NSUserDefaults *_d;
}
+ (instancetype)shared {
    static EMCPrefs *p; static dispatch_once_t once;
    dispatch_once(&once, ^{ p = [self new]; });
    return p;
}
- (instancetype)init {
    if ((self = [super init])) {
        _d = [[NSUserDefaults alloc] initWithSuiteName:@"com.ekmedia.click"];
        [_d registerDefaults:@{ @"speed": @1.0f, @"repeat": @1, @"repeat_gap": @1, @"verify_mode": @1,
                                @"wait_timeout": @10, @"countdown": @3, @"humanize": @NO, @"volume_stop": @YES,
                                @"bubble_x": @(-1), @"bubble_y": @300 }];
    }
    return self;
}
static int EMCClamp(int v, int lo, int hi) { return v < lo ? lo : (v > hi ? hi : v); }
- (float)speed { float s = [_d floatForKey:@"speed"]; return s < 0.25f ? 0.25f : (s > 8.f ? 8.f : s); }
- (void)setSpeed:(float)v { [_d setFloat:v forKey:@"speed"]; }
- (int)repeat { return EMCClamp((int)[_d integerForKey:@"repeat"], 0, 99); }
- (void)setRepeat:(int)v { [_d setInteger:EMCClamp(v, 0, 99) forKey:@"repeat"]; }
- (int)repeatGapSec { return EMCClamp((int)[_d integerForKey:@"repeat_gap"], 0, 60); }
- (void)setRepeatGapSec:(int)v { [_d setInteger:EMCClamp(v, 0, 60) forKey:@"repeat_gap"]; }
- (int)verifyMode { return EMCClamp((int)[_d integerForKey:@"verify_mode"], 0, 1); }
- (void)setVerifyMode:(int)v { [_d setInteger:EMCClamp(v, 0, 1) forKey:@"verify_mode"]; }
- (int)waitTimeoutSec { return EMCClamp((int)[_d integerForKey:@"wait_timeout"], 3, 60); }
- (void)setWaitTimeoutSec:(int)v { [_d setInteger:EMCClamp(v, 3, 60) forKey:@"wait_timeout"]; }
- (int)countdownSec { return EMCClamp((int)[_d integerForKey:@"countdown"], 0, 10); }
- (void)setCountdownSec:(int)v { [_d setInteger:EMCClamp(v, 0, 10) forKey:@"countdown"]; }
- (BOOL)humanize { return [_d boolForKey:@"humanize"]; }
- (void)setHumanize:(BOOL)v { [_d setBool:v forKey:@"humanize"]; }
- (BOOL)volumeStop { return [_d boolForKey:@"volume_stop"]; }
- (void)setVolumeStop:(BOOL)v { [_d setBool:v forKey:@"volume_stop"]; }
- (CGPoint)bubblePos { return CGPointMake([_d doubleForKey:@"bubble_x"], [_d doubleForKey:@"bubble_y"]); }
- (void)setBubblePos:(CGPoint)p { [_d setDouble:p.x forKey:@"bubble_x"]; [_d setDouble:p.y forKey:@"bubble_y"]; }
+ (NSArray<NSNumber *> *)speedChoices { return @[@0.25, @0.5, @0.75, @1, @1.5, @2, @3, @4, @6, @8]; }
+ (NSString *)speedLabel:(float)s {
    return fmodf(s, 1.f) == 0 ? [NSString stringWithFormat:@"%dx", (int)s] : [NSString stringWithFormat:@"%gx", s];
}
+ (NSString *)repeatLabel:(int)n { return n == 0 ? @"sonsuz" : [NSString stringWithFormat:@"%d kez", n]; }
@end

#pragma mark - Gunluk

@implementation EMCLog
static NSMutableArray<NSString *> *gLines;
static NSLock *gLogLock;
+ (void)initialize {
    if (self == EMCLog.class) { gLines = [NSMutableArray array]; gLogLock = [NSLock new]; }
}
static NSString *EMCStamp(void) {
    static NSDateFormatter *f; static dispatch_once_t once;
    dispatch_once(&once, ^{ f = [NSDateFormatter new]; f.dateFormat = @"HH:mm:ss.SSS"; });
    return [f stringFromDate:NSDate.date];
}
+ (void)start:(NSString *)title {
    [gLogLock lock];
    [gLines removeAllObjects];
    [gLines addObject:[NSString stringWithFormat:@"%@ ▶ %@", EMCStamp(), title]];
    [gLogLock unlock];
    NSLog(@"[EkMediaClick] ▶ %@", title);
}
+ (void)add:(NSString *)line {
    [gLogLock lock];
    [gLines addObject:[NSString stringWithFormat:@"%@ %@", EMCStamp(), line]];
    if (gLines.count > 500) [gLines removeObjectsInRange:NSMakeRange(0, gLines.count - 500)];
    [gLogLock unlock];
    NSLog(@"[EkMediaClick] %@", line);
}
+ (NSString *)text {
    [gLogLock lock];
    NSString *s = gLines.count ? [gLines componentsJoinedByString:@"\n"] : @"Henüz çalıştırma yok.";
    [gLogLock unlock];
    return s;
}
@end

#pragma mark - Depo

@implementation EMCStore {
    NSMutableArray<EMCMacro *> *_list;
}
+ (instancetype)shared {
    static EMCStore *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [self new]; [s load]; });
    return s;
}
+ (NSString *)dataDir { return @"/var/mobile/Library/EkMediaClick"; }
+ (NSString *)backupPath { return @"/var/mobile/Documents/EkMediaClick-yedek.json"; }
- (NSString *)file { return [EMCStore.dataDir stringByAppendingPathComponent:@"macros.json"]; }
- (NSArray<EMCMacro *> *)macros { return [_list copy]; }

static NSArray *EMCParseMacroArray(NSData *data, NSError **err) {
    if (!data) return nil;
    id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:err];
    NSArray *arr = [root isKindOfClass:NSArray.class] ? root : EMCJArr(root, @"macros");
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *o in arr ?: @[]) {
        @try {
            EMCMacro *m = [EMCMacro fromJson:o];
            if (m) [out addObject:m];
        } @catch (NSException *e) {
            NSLog(@"[EkMediaClick] bozuk kayit atlandi: %@", e);
        }
    }
    return out;
}
- (void)load {
    NSData *data = [NSData dataWithContentsOfFile:self.file];
    _list = [(EMCParseMacroArray(data, NULL) ?: @[]) mutableCopy];
}
- (void)save {
    [NSFileManager.defaultManager createDirectoryAtPath:EMCStore.dataDir withIntermediateDirectories:YES attributes:nil error:nil];
    NSMutableArray *arr = [NSMutableArray array];
    for (EMCMacro *m in _list) [arr addObject:m.json];
    NSData *d = [NSJSONSerialization dataWithJSONObject:arr options:0 error:nil];
    [d writeToFile:self.file atomically:YES];   // atomik: yarim yazilmis dosya kalmaz
}
- (long long)freshId {
    long long mid = (long long)(NSDate.date.timeIntervalSince1970 * 1000);
    while ([self macroWithId:mid]) mid++;
    return mid;
}
- (void)addMacro:(EMCMacro *)m {
    if (m.mid == 0 || [self macroWithId:m.mid]) m.mid = [self freshId];
    [_list insertObject:m atIndex:0];
    [self save];
}
- (void)removeMacro:(EMCMacro *)m { [_list removeObject:m]; [self save]; }
- (void)macroChanged:(EMCMacro *)m { [self save]; }
- (EMCMacro *)macroWithId:(long long)mid {
    for (EMCMacro *m in _list) if (m.mid == mid) return m;
    return nil;
}
- (NSString *)exportBackup:(NSError **)err {
    NSMutableArray *arr = [NSMutableArray array];
    for (EMCMacro *m in _list) [arr addObject:m.json];
    NSDictionary *root = @{ @"app": @"EkMedia Click", @"format": @1, @"macros": arr };
    NSData *d = [NSJSONSerialization dataWithJSONObject:root options:NSJSONWritingPrettyPrinted error:err];
    if (!d) return nil;
    NSString *path = EMCStore.backupPath;
    [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    return [d writeToFile:path options:NSDataWritingAtomic error:err] ? path : nil;
}
- (NSInteger)importBackupFrom:(NSString *)path error:(NSError **)err {
    NSData *data = [NSData dataWithContentsOfFile:path options:0 error:err];
    NSArray *ms = EMCParseMacroArray(data, err);
    if (!ms) return -1;
    for (EMCMacro *m in ms.reverseObjectEnumerator) {
        if (m.mid == 0 || [self macroWithId:m.mid]) m.mid = [self freshId];
        [_list insertObject:m atIndex:0];
    }
    [self save];
    return (NSInteger)ms.count;
}
@end
