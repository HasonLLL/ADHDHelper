#import <Foundation/Foundation.h>
#import "Goal.h"

FOUNDATION_EXPORT NSString *const GoalReminderEvent;

typedef struct {
    double firstInput, longest;
} TrialTiming;

// Called only with the already available, positive work signal.
static inline void trackTrial(TrialTiming *t, double elapsed, double runSeconds, BOOL workInput) {
    if(workInput && t->firstInput<0)t->firstInput=elapsed;
    if(runSeconds>t->longest)t->longest=runSeconds;
}

NSDictionary *trialData(NSDictionary *guide, TrialTiming timing, BOOL measured,
                        NSInteger plannedMinutes, double actualSeconds, const Alignment *alignment);
NSArray<NSString *> *alignmentSummary(NSDictionary *stats);
NSArray<NSString *> *trialSummary(NSArray *history);
void testTrials(void);
