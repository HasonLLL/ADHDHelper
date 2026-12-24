#import <AppKit/AppKit.h>

@interface Praise : NSObject
-(void)showMinutes:(NSInteger)minutes;
-(void)showGoalReminderAfterMinutes:(NSInteger)minutes;
-(BOOL)reminding;
-(void)hide;
-(BOOL)visible;
@end
