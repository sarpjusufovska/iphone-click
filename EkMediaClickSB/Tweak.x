// EkMedia Click iOS - SpringBoard giris noktasi
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "EMCController.h"

@interface SpringBoard : UIApplication
@end

%hook SpringBoard
- (void)applicationDidFinishLaunching:(id)application {
    %orig;
    // SpringBoard sahneleri tam hazir olsun diye kisa gecikme
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [[EMCController shared] boot];
    });
}
%end

// Android "ses tusuyla durdur" karsiligi: oynatma suruyorsa ses kisma tusu oynatmayi durdurur
%group Volume
%hook SBVolumeControl
- (void)decreaseVolume {
    if ([[EMCController shared] handleVolumeDown]) return;
    %orig;
}
%end
%end

%ctor {
    NSLog(@"[EkMediaClick] SpringBoard eklentisi yuklendi");
    %init;
    Class vc = objc_getClass("SBVolumeControl");
    if (vc && class_getInstanceMethod(vc, @selector(decreaseVolume))) %init(Volume);
}
