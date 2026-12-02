#import "EMCPanel.h"
#import "EMCCore.h"
#import "EMCController.h"

typedef NS_ENUM(NSInteger, EMCSection) { EMCSecRecord = 0, EMCSecMacros, EMCSecSettings, EMCSecMore, EMCSecCount };
typedef NS_ENUM(NSInteger, EMCSetting) {
    EMCSetSpeed = 0, EMCSetRepeat, EMCSetGap, EMCSetTimeout, EMCSetCountdown,
    EMCSetVerify, EMCSetHumanize, EMCSetVolume, EMCSetCount
};

static void EMCPresentSheet(UIViewController *vc, UIAlertController *a, UIView *src) {
    if (a.popoverPresentationController) {
        a.popoverPresentationController.sourceView = src ?: vc.view;
        a.popoverPresentationController.sourceRect = (src ?: vc.view).bounds;
    }
    [vc presentViewController:a animated:YES completion:nil];
}

static void EMCInfo(UIViewController *vc, NSString *title, NSString *msg) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Tamam" style:UIAlertActionStyleCancel handler:nil]];
    [vc presentViewController:a animated:YES completion:nil];
}

#pragma mark - Ana panel

@implementation EMCPanelVC

- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"EkMedia Click";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Kapat" style:UIBarButtonItemStyleDone
                                                                             target:self action:@selector(closeTap)];
}
- (void)closeTap { [EMCController.shared closePanel]; }
- (void)reload { [self.tableView reloadData]; }

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return EMCSecCount; }

- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s {
    switch (s) {
        case EMCSecRecord:   return @"Yeni kayıt";
        case EMCSecMacros:   return [NSString stringWithFormat:@"Kayıtlar (%lu)", (unsigned long)EMCStore.shared.macros.count];
        case EMCSecSettings: return @"Oynatma ayarları";
        default:             return @"Diğer";
    }
}
- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)s {
    if (s == EMCSecRecord) return @"Akıllı görev: dokunduğun öğeyi adı/kimliği ve görüntüsüyle bulur, yazdıklarını kaydeder. Dokunma kaydı: sadece ekran konumu.";
    if (s == EMCSecSettings) return @"Oynatma sırasında baloncuğa dokunmak veya ses kısma tuşu oynatmayı durdurur.";
    if (s == EMCSecMore) return [NSString stringWithFormat:@"Yedek dosyası: %@", EMCStore.backupPath];
    return nil;
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    switch (s) {
        case EMCSecRecord:   return 2;
        case EMCSecMacros:   return MAX(1, (NSInteger)EMCStore.shared.macros.count);
        case EMCSecSettings: return EMCSetCount;
        default:             return 3;
    }
}

- (UITableViewCell *)cell:(UITableViewCellStyle)style {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:style reuseIdentifier:nil];
    c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    return c;
}

- (UISwitch *)switchOn:(BOOL)on tag:(NSInteger)tag {
    UISwitch *sw = [UISwitch new];
    sw.on = on; sw.tag = tag;
    [sw addTarget:self action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];
    return sw;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    EMCPrefs *p = EMCPrefs.shared;
    if (ip.section == EMCSecRecord) {
        UITableViewCell *c = [self cell:UITableViewCellStyleSubtitle];
        c.textLabel.text = ip.row == 0 ? @"● Akıllı görev kaydı" : @"● Dokunma kaydı";
        c.textLabel.textColor = UIColor.systemRedColor;
        c.detailTextLabel.text = ip.row == 0 ? @"Öğe + görüntü + yazı" : @"Sadece konum (hızlı, her ekranda)";
        return c;
    }
    if (ip.section == EMCSecMacros) {
        NSArray *ms = EMCStore.shared.macros;
        UITableViewCell *c = [self cell:UITableViewCellStyleSubtitle];
        if (!ms.count) {
            c.textLabel.text = @"Henüz kayıt yok";
            c.textLabel.textColor = UIColor.secondaryLabelColor;
            c.selectionStyle = UITableViewCellSelectionStyleNone;
            return c;
        }
        EMCMacro *m = ms[ip.row];
        c.textLabel.text = [NSString stringWithFormat:@"▶︎ %@", m.name];
        c.detailTextLabel.text = m.fromAndroid ? [m.summary stringByAppendingString:@" · Android"] : m.summary;
        c.accessoryType = UITableViewCellAccessoryDetailButton;
        return c;
    }
    if (ip.section == EMCSecSettings) {
        UITableViewCell *c = [self cell:UITableViewCellStyleValue1];
        switch ((EMCSetting)ip.row) {
            case EMCSetSpeed:     c.textLabel.text = @"Hız"; c.detailTextLabel.text = [EMCPrefs speedLabel:p.speed]; break;
            case EMCSetRepeat:    c.textLabel.text = @"Tekrar"; c.detailTextLabel.text = [EMCPrefs repeatLabel:p.repeat]; break;
            case EMCSetGap:       c.textLabel.text = @"Turlar arası bekleme"; c.detailTextLabel.text = [NSString stringWithFormat:@"%d sn", p.repeatGapSec]; break;
            case EMCSetTimeout:   c.textLabel.text = @"Öğe bekleme süresi"; c.detailTextLabel.text = [NSString stringWithFormat:@"%d sn", p.waitTimeoutSec]; break;
            case EMCSetCountdown: c.textLabel.text = @"Başlamadan geri sayım"; c.detailTextLabel.text = [NSString stringWithFormat:@"%d sn", p.countdownSec]; break;
            case EMCSetVerify:    c.textLabel.text = @"Konumda uygulama kontrolü"; c.accessoryView = [self switchOn:p.verifyMode != 0 tag:EMCSetVerify]; c.selectionStyle = UITableViewCellSelectionStyleNone; break;
            case EMCSetHumanize:  c.textLabel.text = @"İnsan gibi dokun (±2 pt)"; c.accessoryView = [self switchOn:p.humanize tag:EMCSetHumanize]; c.selectionStyle = UITableViewCellSelectionStyleNone; break;
            case EMCSetVolume:    c.textLabel.text = @"Ses kısma tuşu durdurur"; c.accessoryView = [self switchOn:p.volumeStop tag:EMCSetVolume]; c.selectionStyle = UITableViewCellSelectionStyleNone; break;
            default: break;
        }
        if (!c.accessoryView) c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return c;
    }
    UITableViewCell *c = [self cell:UITableViewCellStyleDefault];
    c.textLabel.text = @[@"Son çalıştırma günlüğü", @"Yedekle (dosyaya)", @"Geri yükle (dosyadan, Android yedeği de olur)"][ip.row];
    c.textLabel.textColor = UIColor.systemBlueColor;
    return c;
}

- (void)switchChanged:(UISwitch *)sw {
    EMCPrefs *p = EMCPrefs.shared;
    if (sw.tag == EMCSetVerify) p.verifyMode = sw.on ? 1 : 0;
    else if (sw.tag == EMCSetHumanize) p.humanize = sw.on;
    else if (sw.tag == EMCSetVolume) p.volumeStop = sw.on;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    UIView *src = [tv cellForRowAtIndexPath:ip];
    switch (ip.section) {
        case EMCSecRecord:
            [EMCController.shared startRecording:ip.row == 0 ? EMCRecordModeSmart : EMCRecordModePosition];
            break;
        case EMCSecMacros: {
            NSArray *ms = EMCStore.shared.macros;
            if (ms.count) [EMCController.shared playMacro:ms[ip.row]];
            break;
        }
        case EMCSecSettings: [self editSetting:(EMCSetting)ip.row from:src]; break;
        default: [self moreAction:ip.row]; break;
    }
}

- (void)tableView:(UITableView *)tv accessoryButtonTappedForRowWithIndexPath:(NSIndexPath *)ip {
    NSArray *ms = EMCStore.shared.macros;
    if (ip.section == EMCSecMacros && ms.count) [self macroMenu:ms[ip.row] from:[tv cellForRowAtIndexPath:ip]];
}

#pragma mark kayit menusu

- (void)macroMenu:(EMCMacro *)m from:(UIView *)src {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:m.name message:m.summary preferredStyle:UIAlertControllerStyleActionSheet];
    [a addAction:[UIAlertAction actionWithTitle:@"▶︎ Oynat" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        [EMCController.shared playMacro:m];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Adımlar ve yazılar" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        [self.navigationController pushViewController:[[EMCStepsVC alloc] initWithMacro:m] animated:YES];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Yeniden adlandır" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        [self renameMacro:m];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Sil" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
        UIAlertController *c = [UIAlertController alertControllerWithTitle:@"Silinsin mi?" message:m.name preferredStyle:UIAlertControllerStyleAlert];
        [c addAction:[UIAlertAction actionWithTitle:@"Vazgeç" style:UIAlertActionStyleCancel handler:nil]];
        [c addAction:[UIAlertAction actionWithTitle:@"Sil" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *y) {
            [EMCStore.shared removeMacro:m]; [self reload];
        }]];
        [self presentViewController:c animated:YES completion:nil];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Vazgeç" style:UIAlertActionStyleCancel handler:nil]];
    EMCPresentSheet(self, a, src);
}

- (void)renameMacro:(EMCMacro *)m {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Yeniden adlandır" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.text = m.name; tf.clearButtonMode = UITextFieldViewModeAlways; }];
    [a addAction:[UIAlertAction actionWithTitle:@"Vazgeç" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Kaydet" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *n = [a.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (n.length) { m.name = n; [EMCStore.shared macroChanged:m]; [self reload]; }
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)askSaveSteps:(NSArray<EMCStep *> *)steps mode:(EMCRecordMode)mode {
    NSString *def = [NSString stringWithFormat:@"Kayıt %lu", (unsigned long)EMCStore.shared.macros.count + 1];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Kaydı kaydet"
        message:[NSString stringWithFormat:@"%lu adım kaydedildi (%@).", (unsigned long)steps.count, EMCRecordModeLabel(mode)]
        preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.text = def; tf.clearButtonMode = UITextFieldViewModeAlways; }];
    [a addAction:[UIAlertAction actionWithTitle:@"Sil" style:UIAlertActionStyleDestructive handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Kaydet" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        EMCMacro *m = [EMCMacro new];
        NSString *n = [a.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        m.name = n.length ? n : def;
        CGSize s = EMCScreenSize();
        m.screenW = (int)lround(s.width); m.screenH = (int)lround(s.height);
        m.mode = mode;
        [m.steps addObjectsFromArray:steps];
        [EMCStore.shared addMacro:m];
        [self reload];
    }]];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self presentViewController:a animated:YES completion:nil];
    });
}

#pragma mark ayarlar

- (void)chooseFrom:(NSArray<NSNumber *> *)vals label:(NSString *(^)(NSNumber *))label title:(NSString *)title
              from:(UIView *)src apply:(void (^)(NSNumber *))apply {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSNumber *v in vals)
        [a addAction:[UIAlertAction actionWithTitle:label(v) style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { apply(v); [self reload]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Vazgeç" style:UIAlertActionStyleCancel handler:nil]];
    EMCPresentSheet(self, a, src);
}

- (void)editSetting:(EMCSetting)s from:(UIView *)src {
    EMCPrefs *p = EMCPrefs.shared;
    NSString *(^sec)(NSNumber *) = ^NSString *(NSNumber *v) { return [NSString stringWithFormat:@"%@ sn", v]; };
    // ARC: blok iceren case govdeleri kendi kapsaminda olmali
    switch (s) {
        case EMCSetSpeed: {
            [self chooseFrom:EMCPrefs.speedChoices label:^NSString *(NSNumber *v) { return [EMCPrefs speedLabel:v.floatValue]; }
                       title:@"Oynatma hızı" from:src apply:^(NSNumber *v) { p.speed = v.floatValue; }];
            break;
        }
        case EMCSetRepeat: {
            [self chooseFrom:@[@1, @2, @3, @5, @10, @20, @50, @99, @0] label:^NSString *(NSNumber *v) { return [EMCPrefs repeatLabel:v.intValue]; }
                       title:@"Kaç kez oynatılsın?" from:src apply:^(NSNumber *v) { p.repeat = v.intValue; }];
            break;
        }
        case EMCSetGap: {
            [self chooseFrom:@[@0, @1, @2, @3, @5, @10, @15, @30, @60] label:sec title:@"Turlar arası bekleme" from:src
                       apply:^(NSNumber *v) { p.repeatGapSec = v.intValue; }];
            break;
        }
        case EMCSetTimeout: {
            [self chooseFrom:@[@3, @5, @10, @15, @20, @30, @60] label:sec title:@"Öğe en fazla ne kadar beklensin?" from:src
                       apply:^(NSNumber *v) { p.waitTimeoutSec = v.intValue; }];
            break;
        }
        case EMCSetCountdown: {
            [self chooseFrom:@[@0, @1, @2, @3, @5, @10] label:sec title:@"Başlamadan geri sayım" from:src
                       apply:^(NSNumber *v) { p.countdownSec = v.intValue; }];
            break;
        }
        default:
            break;
    }
}

#pragma mark diger

- (void)moreAction:(NSInteger)row {
    if (row == 0) { [self.navigationController pushViewController:[EMCLogVC new] animated:YES]; return; }
    NSError *err = nil;
    if (row == 1) {
        NSString *path = [EMCStore.shared exportBackup:&err];
        EMCInfo(self, path ? @"Yedeklendi" : @"Yedeklenemedi",
                path ? [NSString stringWithFormat:@"%lu kayıt şuraya yazıldı:\n%@\n(Filza ile kopyalayabilirsin)", (unsigned long)EMCStore.shared.macros.count, path]
                     : err.localizedDescription);
        return;
    }
    NSString *path = EMCStore.backupPath;
    if (![NSFileManager.defaultManager fileExistsAtPath:path]) {
        EMCInfo(self, @"Yedek dosyası yok", [NSString stringWithFormat:@"Yedek dosyasını (Android'deki “Yedekle” çıktısı da olur) şu ada kopyala:\n%@", path]);
        return;
    }
    NSInteger n = [EMCStore.shared importBackupFrom:path error:&err];
    [self reload];
    EMCInfo(self, n >= 0 ? @"Geri yüklendi" : @"Geri yüklenemedi",
            n >= 0 ? [NSString stringWithFormat:@"%ld kayıt eklendi. Android kayıtları konum ölçeklenerek oynatılır; akıllı adımlar için iOS'ta yeniden kayıt önerilir.", (long)n]
                   : err.localizedDescription);
}
@end

#pragma mark - Adimlar

@implementation EMCStepsVC {
    EMCMacro *_m;
}
- (instancetype)initWithMacro:(EMCMacro *)m {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) { _m = m; self.title = m.name; }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.rightBarButtonItem = self.editButtonItem;
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self.tableView reloadData]; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return (NSInteger)_m.steps.count; }
- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)s {
    return @"Yazı adımına dokun: yazıları ve tikleri düzenle. Diğer adımlara dokun: bekleme süresini değiştir. Sola kaydır: sil.";
}
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    EMCStep *s = _m.steps[ip.row];
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    c.textLabel.text = [NSString stringWithFormat:@"%ld. %@", (long)ip.row + 1, s.describe];
    c.textLabel.numberOfLines = 2;
    NSString *how = s.action == EMCActionType || s.action == EMCActionEnter ? @"yazı alanına" : (s.target ? s.target.findability : @"konumla");
    if (s.image && s.action != EMCActionSwipe) how = [how stringByAppendingString:@" · görüntü yedeği"];
    c.detailTextLabel.text = [NSString stringWithFormat:@"önce %@ bekle · %@", [EMCMacro formatDuration:s.delay], how];
    c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return c;
}
- (void)tableView:(UITableView *)tv commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)ip {
    if (style != UITableViewCellEditingStyleDelete) return;
    [_m.steps removeObjectAtIndex:ip.row];
    [EMCStore.shared macroChanged:_m];
    [tv deleteRowsAtIndexPaths:@[ip] withRowAnimation:UITableViewRowAnimationAutomatic];
}
- (BOOL)tableView:(UITableView *)tv canMoveRowAtIndexPath:(NSIndexPath *)ip { return YES; }
- (void)tableView:(UITableView *)tv moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    EMCStep *s = _m.steps[from.row];
    [_m.steps removeObjectAtIndex:from.row];
    [_m.steps insertObject:s atIndex:to.row];
    [EMCStore.shared macroChanged:_m];
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    EMCStep *s = _m.steps[ip.row];
    if (s.action == EMCActionType) {
        [self.navigationController pushViewController:[[EMCVariantsVC alloc] initWithMacro:_m step:s] animated:YES];
        return;
    }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Adımdan önce bekleme" message:@"Milisaniye (1000 = 1 sn)"
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.keyboardType = UIKeyboardTypeNumberPad; tf.text = @(s.delay).stringValue; }];
    [a addAction:[UIAlertAction actionWithTitle:@"Vazgeç" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Kaydet" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        s.delay = MAX(0, MIN(600000, a.textFields.firstObject.text.longLongValue));
        [EMCStore.shared macroChanged:self->_m];
        [self.tableView reloadData];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
@end

#pragma mark - Yazi ayarlari

@implementation EMCVariantsVC {
    EMCMacro *_m;
    EMCStep *_s;
    UITextView *_tv;
    UISwitch *_multi, *_shuffle, *_hearts;
}
- (instancetype)initWithMacro:(EMCMacro *)m step:(EMCStep *)s {
    if ((self = [super init])) { _m = m; _s = s; self.title = @"Yazı ayarları"; }
    return self;
}
- (UIView *)row:(NSString *)title sw:(UISwitch *)sw {
    UILabel *l = [UILabel new];
    l.text = title; l.font = [UIFont systemFontOfSize:15]; l.numberOfLines = 2;
    UIStackView *h = [[UIStackView alloc] initWithArrangedSubviews:@[l, sw]];
    h.axis = UILayoutConstraintAxisHorizontal; h.spacing = 8; h.alignment = UIStackViewAlignmentCenter;
    return h;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Kaydet" style:UIBarButtonItemStyleDone
                                                                             target:self action:@selector(save)];
    UILabel *info = [UILabel new];
    info.text = @"Her satır bir yazı. Çoklu açıkken her oynatmada sıradaki (ya da rastgele) satır yazılır.";
    info.font = [UIFont systemFontOfSize:13]; info.textColor = UIColor.secondaryLabelColor; info.numberOfLines = 0;

    _tv = [UITextView new];
    _tv.font = [UIFont systemFontOfSize:16];
    _tv.layer.cornerRadius = 10;
    _tv.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    NSMutableArray *lines = [NSMutableArray array];
    for (EMCTextVariant *v in [_s textVariants]) [lines addObject:v.text ?: @""];
    _tv.text = [lines componentsJoinedByString:@"\n"];

    BOOL anyHeart = NO; for (EMCTextVariant *v in [_s textVariants]) anyHeart |= v.hearts;
    _multi = [UISwitch new];   _multi.on = _s.multi;
    _shuffle = [UISwitch new]; _shuffle.on = _s.shuffle;
    _hearts = [UISwitch new];  _hearts.on = anyHeart;

    UIStackView *st = [[UIStackView alloc] initWithArrangedSubviews:@[
        info, _tv,
        [self row:@"Çoklu yazı (her oynatmada bir satır)" sw:_multi],
        [self row:@"Rastgele sıra (art arda aynısı gelmez)" sw:_shuffle],
        [self row:@"Sonuna 1-3 kalp ekle ❤️" sw:_hearts]]];
    st.axis = UILayoutConstraintAxisVertical; st.spacing = 14;
    st.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:st];
    UILayoutGuide *g = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [st.topAnchor constraintEqualToAnchor:g.topAnchor constant:16],
        [st.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:16],
        [st.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-16],
        [_tv.heightAnchor constraintEqualToConstant:180],
    ]];
}
- (void)save {
    NSMutableArray<EMCTextVariant *> *vs = [NSMutableArray array];
    for (NSString *line in [_tv.text componentsSeparatedByString:@"\n"]) {
        if ([line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].length)
            [vs addObject:[EMCTextVariant text:line hearts:_hearts.on]];
    }
    if (!vs.count) [vs addObject:[EMCTextVariant text:@"" hearts:_hearts.on]];
    _s.variants = vs;
    _s.text = vs.firstObject.text;
    _s.multi = _multi.on && vs.count > 1;
    _s.shuffle = _shuffle.on;
    _s.keys = [NSMutableArray array];   // yazi degisti: kayittaki tuslar artik gecersiz
    _s.keysText = nil;
    [EMCStore.shared macroChanged:_m];
    [self.navigationController popViewControllerAnimated:YES];
}
@end

#pragma mark - Gunluk

@implementation EMCLogVC {
    UITextView *_tv;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Günlük";
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    _tv = [[UITextView alloc] initWithFrame:self.view.bounds];
    _tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tv.editable = NO;
    _tv.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    [self.view addSubview:_tv];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Kopyala" style:UIBarButtonItemStylePlain
                                                                             target:self action:@selector(copyLog)];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _tv.text = EMCLog.text;
}
- (void)copyLog { UIPasteboard.generalPasteboard.string = EMCLog.text; }
@end
