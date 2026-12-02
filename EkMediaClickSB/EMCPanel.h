// EkMedia Click iOS - panel ekranlari (Android MainActivity / StepsActivity / yazi ayarlari karsiligi)
#import "EMCModels.h"

@interface EMCPanelVC : UITableViewController
- (void)reload;
- (void)askSaveSteps:(NSArray<EMCStep *> *)steps mode:(EMCRecordMode)mode;
@end

@interface EMCStepsVC : UITableViewController
- (instancetype)initWithMacro:(EMCMacro *)m;
@end

@interface EMCVariantsVC : UIViewController
- (instancetype)initWithMacro:(EMCMacro *)m step:(EMCStep *)s;
@end

@interface EMCLogVC : UIViewController
@end
