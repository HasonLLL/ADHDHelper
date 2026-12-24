#import <Foundation/Foundation.h>
#include "Rules.h"

typedef enum { Unclear, Related, OffGoal } GoalMatch;
typedef struct { enum Topic topic; GoalMatch match; } Activity;

@interface GoalProfile : NSObject
+(instancetype)goal:(NSString *)goal first:(NSString *)first;
@end

Activity assessActivity(GoalProfile *goal, NSString *app, NSString *title);

typedef struct {
    GoalMatch lastInput;
    int idle,streak,returned,position,count,hits;
    BOOL recent[120];
} GoalWindow;
typedef struct {
    GoalWindow window;
    double related,offGoal,unclear,cooldown;
    int reminders;
    BOOL notified;
} Alignment;

BOOL observeGoal(Alignment *a,GoalMatch match,BOOL available,BOOL input,double dt);
