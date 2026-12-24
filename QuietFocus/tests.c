#include "Rules.h"
#include <assert.h>
#include <stdio.h>
int main(void) {
    Tracker t={0};
    for(int i=0;i<7200;i++){
        Decision d=sample(&t,Other,false,true);
        assert(!d.showDot && !d.logPhone && !d.logPage);
    }
    // Last trial, counting even the ten uncertain detections as hand + phone.
    for(int i=0;i<20;i++){
        Decision d=sample(&t,Other,i<10,true);
        assert(!d.showDot && !d.logPhone);
    }
    for(int i=0;i<45;i++)assert(!sample(&t,Other,false,true).logPhone);
    int events=0;
    for(int i=0;i<300;i++){
        Decision d=sample(&t,Other,true,true);
        events+=d.logPhone;
        assert(!d.showDot);
    }
    assert(events==1);
    t=(Tracker){0};
    for(int i=0;i<89;i++)assert(!sample(&t,ShortVideo,false,true).showDot);
    for(int i=0;i<89;i++)assert(!sample(&t,Fiction,false,true).showDot);
    Decision d=sample(&t,Fiction,false,false);
    assert(d.logPage && !d.showDot);
    d=sample(&t,Fiction,false,true);
    assert(d.showDot && !d.logPage);
    assert(!sample(&t,Other,false,true).showDot);
    puts("PASS  silence, transient phone, sustained phone, category changes, opt-in, return");
}
