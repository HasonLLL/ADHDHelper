#include <assert.h>
#include <stdio.h>
#include "Focus.h"

static const Evidence work={.work=true,.input=true,.seat=Present};
static const Evidence phone={.work=true,.phoneWithHand=true,.seat=Present};
static const Evidence reading={.work=true,.seat=Present};
static const Evidence video={.leisure=true,.seat=CameraOff};
static const Evidence out={.seat=Empty};
static void quiet(Focus *f,Evidence e,int n){
    for(int i=0;i<n;i++){
        Reward r=focusStep(f,e,1);
        assert(!r.show && !r.minutes);
    }
}
int main(void){
    Focus f={0};
    quiet(&f,work,1799);
    assert(!closeRun(&f,ManualBreak,true).minutes);
    quiet(&f,work,3600);
    quiet(&f,video,89);
    Reward r=focusStep(&f,video,1);
    assert(r.minutes==60 && r.show && r.reason==LeisureBreak);
    quiet(&f,video,200);
    quiet(&f,work,1800);
    quiet(&f,phone,10);
    quiet(&f,reading,10);
    quiet(&f,work,90);
    quiet(&f,phone,47);
    r=focusStep(&f,phone,1);
    assert(r.show && r.reason==PhoneBreak && r.minutes==31);
    quiet(&f,phone,100);
    quiet(&f,work,1800);
    quiet(&f,out,60);
    quiet(&f,reading,2);
    r=focusStep(&f,reading,1);
    assert(r.show && r.reason==AwayBreak && r.minutes==30);
    quiet(&f,work,1800);
    quiet(&f,out,35);
    r=focusStep(&f,work,1);
    assert(!r.show && r.minutes==30 && r.reason==AwayBreak);
    quiet(&f,work,1800);
    quiet(&f,(Evidence){.seat=UnknownSeat},45);
    quiet(&f,work,10);
    assert(!closeRun(&f,SilentEnd,false).show);
    quiet(&f,reading,2400);
    quiet(&f,video,100);
    quiet(&f,work,950);
    quiet(&f,(Evidence){.seat=CameraOff},130);
    quiet(&f,work,950);
    assert(!closeRun(&f,ManualBreak,true).show);
    quiet(&f,work,1790);
    quiet(&f,(Evidence){.seat=Present},10);
    quiet(&f,work,10);
    r=closeRun(&f,ManualBreak,true);
    assert(r.show && r.minutes==30);
    quiet(&f,work,1800);
    r=focusStep(&f,work,8);
    assert(!r.show && r.minutes==30);
    quiet(&f,work,1800);
    for(int i=0;i<900;i++)assert(!focusStep(&f,reading,1).show);
    assert(!f.seconds);
    quiet(&f,work,1800);
    quiet(&f,out,330);
    r=focusStep(&f,out,1);
    assert(!r.show && r.minutes==30);
    quiet(&f,work,1800);
    for(int k=0;k<100;k++){
        Evidence hint=phone;
        hint.input=(k%20==0);
        assert(!focusStep(&f,hint,1).show);
    }
    assert(closeRun(&f,SilentEnd,false).minutes==30);
    quiet(&f,work,1799);
    quiet(&f,phone,60);
    assert(!closeRun(&f,ManualBreak,true).minutes);
    puts("PASS  30/60 min, deferred reward, idle, phone, departure, immediate resumption, gaps, deduplication");
}
