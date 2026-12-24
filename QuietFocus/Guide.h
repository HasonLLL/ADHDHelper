#import <AppKit/AppKit.h>
#import "Goal.h"

typedef void (^GuideResult)(BOOL started, BOOL camera, NSDictionary *metrics,
                            GoalProfile *profile, BOOL titles);
@interface Guide : NSObject <NSWindowDelegate>
-(instancetype)initWithMinutes:(NSInteger)minutes titles:(BOOL)titles completion:(GuideResult)completion;
-(void)prepareForSwitch;
-(void)present;
-(void)cancel;
+(void)test;
@end
