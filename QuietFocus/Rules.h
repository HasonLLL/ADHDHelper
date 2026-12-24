#pragma once
#include <stdbool.h>
#include <stdint.h>
enum Topic { Other, ShortVideo, Fiction };
typedef struct {
    enum Topic topic;
    int pageSeconds;
    uint64_t phoneBits;
    bool phoneEpisode;
} Tracker;
typedef struct { bool logPage, logPhone, showDot; } Decision;

// One call per second. No input for gaze, posture, keyboard or inactivity.
static inline Decision sample(Tracker *s, enum Topic topic, bool phoneWithHand, bool allowDot) {
    if (topic != s->topic) {
        s->topic = topic;
        s->pageSeconds = 0;
    }
    s->pageSeconds = topic == Other ? 0 : s->pageSeconds+1;
    s->phoneBits = ((s->phoneBits << 1) | phoneWithHand) & ((1ULL << 40)-1);
    int hits = __builtin_popcountll(s->phoneBits);
    bool event = phoneWithHand && !s->phoneEpisode && hits >= 30;
    if (event) s->phoneEpisode = true;
    if (!hits) s->phoneEpisode = false;
    return (Decision){s->pageSeconds == 90, event,
                      allowDot && topic != Other && s->pageSeconds >= 90};
}
