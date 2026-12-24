#pragma once
#include <stdbool.h>
#include <stdint.h>

// A clock sample is taken once a second. Missing camera data is never absence.
typedef enum { CameraOff, UnknownSeat, Present, Empty } Seat;
typedef enum { NoBreak, LeisureBreak, PhoneBreak, AwayBreak, ManualBreak, SilentEnd } BreakKind;
typedef struct {
    bool work, leisure, phoneWithHand, input;
    Seat seat;
} Evidence;
typedef struct {
    double seconds;
    int paused, idle, leisure, empty, returned, present, waitingSeconds;
    bool seen, waiting;
    uint64_t phone;
} Focus;
typedef struct {
    int minutes;
    BreakKind reason;
    bool show;
} Reward;

static inline Reward closeRun(Focus *f, BreakKind reason, bool show) {
    int minutes = (int)(f->seconds / 60);
    *f = (Focus){0};
    if(minutes < 30) return (Reward){0};
    return (Reward){minutes, reason, show};
}

// An earned reward stays private until an observed break. If we cannot tell
// whether work has already resumed, keep it only in the review.
static inline Reward focusStep(Focus *f, Evidence e, double dt) {
    if(dt <= 0 || dt > 1.8) return closeRun(f, SilentEnd, false);
    f->idle = e.input ? 0 : f->idle+1;
    if(f->waiting) {
        if(e.input || e.seat == CameraOff || ++f->waitingSeconds>300) return closeRun(f, AwayBreak, false);
        if(e.seat == Present) ++f->returned;
        else f->returned = 0;
        if(f->returned >= 3) return closeRun(f, AwayBreak, true);
        return (Reward){0};
    }
    f->present = e.seat == Present ? f->present+1 : 0;
    if(f->present >= 10) f->seen = true;
    f->empty = e.seat == Empty && !e.input ? f->empty+1 : 0;
    bool here = e.seat == CameraOff || e.seat == Present;
    f->leisure = e.leisure && here ? f->leisure+1 : 0;
    f->phone = ((f->phone<<1) | (e.phoneWithHand && e.seat == Present)) & ((1ULL<<60)-1);
    if(f->empty >= 30 && f->seen) {
        if(f->seconds >= 1800) f->waiting = true;
        else *f=(Focus){0};
        return (Reward){0};
    }
    if(f->leisure >= 90) return closeRun(f, LeisureBreak, true);
    if(f->idle >= 45 && (f->phone & 7)==7 && __builtin_popcountll(f->phone)>=48)
        return closeRun(f, PhoneBreak, true);

    // A positive input anchors a work interval. Brief uncertainties pause
    // accrual. They cannot by themselves put anything on screen.
    if(e.work && !e.leisure && !e.phoneWithHand && here &&
       (e.input || (f->seconds > 0 && f->idle <= 90))) {
        f->seconds += dt;
        f->paused=0;
    } else if(++f->paused >= 120) {
        return closeRun(f, SilentEnd, false);
    }
    return (Reward){0};
}
