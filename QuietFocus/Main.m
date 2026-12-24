#import <AppKit/AppKit.h>
#import "Camera.h"
#import "Praise.h"
#import "Guide.h"
#import "Trial.h"
#import "History.h"
#import "Rules.h"
#include <sys/stat.h>

static BOOL recentAction(double interval) {
    // No key codes, mouse locations, event taps or stored input history.
    const CGEventType types[]={kCGEventKeyDown,kCGEventLeftMouseDown,kCGEventRightMouseDown,
                              kCGEventScrollWheel,kCGEventLeftMouseDragged};
    for(unsigned i=0;i<sizeof(types)/sizeof(types[0]);i++)
        if(CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState,types[i])<interval)return YES;
    return NO;
}

static BOOL defaultWork(NSString *name) {
    static NSSet *apps;
    if(!apps)apps=[NSSet setWithArray:@[@"ChatGPT",@"Codex",@"Microsoft Word",@"Microsoft Excel",
        @"Microsoft PowerPoint",@"Pages",@"Numbers",@"Keynote",@"Xcode",@"Code",@"Visual Studio Code",
        @"Cursor",@"Obsidian",@"Notion",@"备忘录",@"Notes",@"飞书文档",@"WPS Office",@"Final Cut Pro",
        @"Figma",@"Sketch",@"Logic Pro",@"剪映专业版",@"DaVinci Resolve",@"Microsoft OneNote"]];
    return [apps containsObject:name];
}

static BOOL active(void){
    NSDictionary *s=CFBridgingRelease(CGSessionCopyCurrentDictionary());
    return s&&![s[@"CGSSessionScreenIsLocked"] boolValue]&&[s[(id)kCGSessionOnConsoleKey] boolValue]&&!CGDisplayIsAsleep(CGMainDisplayID());
}
static NSString *clockText(NSDate *date,BOOL full){
    NSDateFormatter *fmt=[NSDateFormatter new];
    fmt.dateFormat=full?@"yyyy年MM月dd日 HH:mm":@"HH:mm:ss";
    return [fmt stringFromDate:date];
}
// Goal keywords stay in memory even while a round is suspended.
// It has no timer, desktop sample, camera handle or pending notification.
@interface QFRound : NSObject {
@public
    NSDate *begin,*stopped;
    NSUUID *identifier;
    NSDictionary *guideInfo;
    GoalProfile *goal;
    Alignment alignment;
    TrialTiming timing;
    NSMutableArray *achievements,*events,*returns;
    NSInteger planned,pauses,resumes;
    double elapsed,focusSeconds,remindedAt;
    BOOL duringPause,awaitingReturn,checkpointFailed;
    BOOL sessionTitles,muted,hasTitle,requested,hadCamera,hadDesktop,cameraAvailable;
}
-(double)remaining;
@end
@implementation QFRound
-(double)remaining {return MAX(0,60*planned-elapsed);}
@end

@interface QFReviewMenu:NSMenu
@property(nonatomic,copy) NSArray *sessions;
@end
@implementation QFReviewMenu
@end

@interface Quiet:NSObject<NSApplicationDelegate,NSMenuDelegate> {
    Guide *guide;
    QFRound *current;
    NSMutableArray<QFRound *> *paused;
    int earnedMinutes;
    BOOL collect;
    double startedAt;
    Tracker tracker;
    Focus focus;
    Praise *praise;
    NSMutableSet *extraWork,*excludedWork;
    BOOL encourage;
    NSStatusItem *status;
    __weak NSMenu *workMenu;
    NSTimer *timer;
    NSDate *limit;
    double lastTick,lastCheckpoint;
    Detector *detector;
    NSMutableArray *history;
    QFHistory *store;
    NSString *message;
    NSInteger minutes;
    BOOL dots,readingTitles,waiting,dot,testing;
    NSUInteger token;
}
-(void)openGuide:(id)sender;
-(void)chooseStart:(NSMenuItem *)item;
-(void)requestCamera:(BOOL)camera titles:(BOOL)titles;
-(void)checkpoint:(QFRound *)task;
-(void)finish:(id)sender reason:(NSString *)reason;
-(int)test;
@end
@implementation Quiet
-(instancetype)init {
    if((self=[super init])){
        paused=[NSMutableArray new];
        current=[QFRound new];
    }
    return self;
}
-(void)save {
    [store save];
}
-(void)icon:(BOOL)warning {
    dot=warning;
    if(!current->begin && paused.count){
        status.button.title=@"静 Ⅱ";
        status.button.toolTip=@"静默专注 · 已暂停，点按继续或换任务";
        return;
    }
    status.button.title=warning?@"静 ◉":(current->begin?@"静 ●":@"静");
    status.button.toolTip=current->begin?@"静默专注 · 记录中，点按可暂停或换任务":@"静默专注 · 点按开始";
}
-(void)applicationDidFinishLaunching:(NSNotification*)notification {
    NSString *dir=[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/QuietFocus"];
    store=[[QFHistory alloc] initWithDirectory:dir];
    if(!store){NSLog(@"记录目录不可用或已有另一份静默专注在运行");[NSApp terminate:nil];return;}
    history=store.rows;
    minutes=50;
    collect=![NSUserDefaults.standardUserDefaults boolForKey:@"DisableTrial"];
    encourage=![NSUserDefaults.standardUserDefaults boolForKey:@"NoPraise"];
    extraWork=[NSMutableSet set];excludedWork=[NSMutableSet set];
    praise=[Praise new];
    status=[NSStatusBar.systemStatusBar statusItemWithLength:46.0];
    status.menu=[NSMenu new];status.menu.delegate=self;
    [self icon:NO];
    [NSDistributedNotificationCenter.defaultCenter addObserver:self selector:@selector(openGuide:)
        name:@"local.adhdhelper.QuietFocus.showGuide" object:nil];
    [NSDistributedNotificationCenter.defaultCenter addObserver:self selector:@selector(finish:)
        name:@"com.apple.screenIsLocked" object:nil];
    if([NSProcessInfo.processInfo.arguments containsObject:@"--guide"])
        [self performSelector:@selector(openGuide:) withObject:nil afterDelay:0];
    for(NSString *event in @[NSWorkspaceWillSleepNotification,NSWorkspaceSessionDidResignActiveNotification,NSWorkspaceScreensDidSleepNotification])
        [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(finish:) name:event object:nil];
}
-(void)applicationWillTerminate:(NSNotification*)n {
    [self finish:nil reason:@"退出应用"];
    while(paused.count)[self finishPaused:nil reason:@"退出应用"];
    if(store.needsAttention)[self save];
}
-(void)resetRound {
    current=[QFRound new];
    earnedMinutes=0;
}
-(void)openGuide:(id)sender {
    if(current->begin||waiting||(!testing&&!active()))return;
    if(!guide){
        [praise hide];
        __weak Quiet *weakSelf=self;
        guide=[[Guide alloc] initWithMinutes:minutes titles:readingTitles
            completion:^(BOOL start,BOOL camera,NSDictionary *metrics,GoalProfile *profile,BOOL titles){
            Quiet *owner=weakSelf;
            if(!owner)return;
            owner->guide=nil;
            [owner icon:NO];
            if(!start)return;
            owner->current->guideInfo=owner->collect?metrics:nil;
            owner->current->goal=profile;
            [owner requestCamera:camera titles:titles];
        }];
        if(paused.count)[guide prepareForSwitch];
        status.button.title=@"静 ◌";
        status.button.toolTip=@"正在准备，尚未开始观察";
    }
    if(!testing)[guide present];
}
-(void)cancelGuide:(id)sender {[guide cancel];}
-(void)toggleTrial:(id)sender {
    collect=!collect;
    [NSUserDefaults.standardUserDefaults setBool:!collect forKey:@"DisableTrial"];
}
-(void)clearTrial:(id)sender {
    for(NSInteger i=0;i<(NSInteger)history.count;i++){
        NSMutableDictionary *row=[history[i] mutableCopy];
        [row removeObjectForKey:@"trial"];history[i]=row;
    }
    [self save];
}
-(void)record:(NSString*)kind {
    [current->events addObject:[@{@"time":clockText(NSDate.date,NO),@"kind":kind,@"label":@"待回看"} mutableCopy]];
}
-(BOOL)isWork:(NSString *)name {
    return name.length && ![excludedWork containsObject:name] &&
        (defaultWork(name)||[extraWork containsObject:name]);
}
-(void)credit:(Reward)reward {
    if(!reward.minutes)return;
    [current->achievements addObject:@(reward.minutes)];
    if(!testing && reward.show && encourage && !praise.reminding && active() &&
       (reward.reason!=PhoneBreak || !recentAction(2))) {
        [praise showMinutes:reward.minutes];
        current->alignment.cooldown=MAX(current->alignment.cooldown,60);
    }
}
-(void)endByChoice:(id)sender {
    if(current->begin && encourage && !focus.waiting && NSProcessInfo.processInfo.systemUptime-lastTick<2)
        [self credit:closeRun(&focus,ManualBreak,YES)];
    [self finish:sender reason:@"手动结束"];
}
-(void)tick:(id)sender {
    if(!current->begin || (sender && sender!=timer))return;
    double t=NSProcessInfo.processInfo.systemUptime;
    if(NSDate.date.timeIntervalSince1970>=limit.timeIntervalSince1970){
        [self finish:nil reason:@"计时结束"];return;
    }
    if(!active()||t-lastTick>10) {
        [self finish:nil reason:@"系统中断"];return;
    }
    double dt=t-lastTick;
    if(dt>1.8)tracker=(Tracker){0};
    lastTick=t;
    NSRunningApplication *front=NSWorkspace.sharedWorkspace.frontmostApplication;
    NSString *title=@"";
    if(current->sessionTitles){
        NSArray *windows=CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly|kCGWindowListExcludeDesktopElements,kCGNullWindowID));
        for(NSDictionary *win in windows) {
            if([win[(id)kCGWindowOwnerPID] intValue]==front.processIdentifier&&[win[(id)kCGWindowLayer] intValue]==0){
                title=win[(id)kCGWindowName]?:@"";
                if(title.length)current->hasTitle=YES;
                break;
            }
        }
    }
    Seat seat=CameraOff;
    BOOL hit=[detector takeHitWithSeat:&seat];
    BOOL input=(encourage || current->goal) && recentAction(MIN(dt,1.8));
    NSUInteger eventsBefore=current->events.count,returnsBefore=current->returns.count;
    NSUInteger awardsBefore=current->achievements.count;
    [self processApp:front.localizedName?:@"" title:title seat:seat phone:hit input:input dt:dt elapsed:current->elapsed+(t-startedAt)];
    if(t-lastCheckpoint>=30 || eventsBefore!=current->events.count ||
       returnsBefore!=current->returns.count || awardsBefore!=current->achievements.count)
        [self checkpoint:current];
}
-(void)processApp:(NSString *)name title:(NSString *)title seat:(Seat)seat phone:(BOOL)hit
           input:(BOOL)input dt:(double)dt elapsed:(double)elapsed {
    if(!current->begin)return;
    Activity activity=assessActivity(current->goal,name,current->sessionTitles?title:@"");
    enum Topic topic=activity.topic;
    Decision d=sample(&tracker,topic,hit,dots);
    BOOL here=seat==CameraOff || seat==Present;
    BOOL work=[self isWork:name] && activity.match!=OffGoal;
    if(!here || hit || activity.match!=OffGoal || dt>1.8){
        earnedMinutes=0;
        if(praise.reminding)[praise hide];
    }
    if(encourage) {
        if(praise.visible && work && topic==Other && input)[praise hide];
        Evidence e={.work=work,.leisure=topic!=Other,.phoneWithHand=hit,.input=input,.seat=seat};
        double before=focus.seconds;
        Reward reward=focusStep(&focus,e,dt);
        if(collect)current->focusSeconds+=MAX(0,focus.seconds-before);
        // Avoid congratulating and nudging during the same off-goal episode.
        if(current->goal && !current->muted && activity.match==OffGoal && reward.reason==LeisureBreak && reward.show){
            earnedMinutes=reward.minutes;
            reward.show=NO;
        }
        [self credit:reward];
        if(collect)trackTrial(&current->timing,elapsed,focus.seconds,work && input && topic==Other && !hit && here);
    }
    if(current->goal && !current->muted){
        BOOL ready=observeGoal(&current->alignment,activity.match,here && !hit,input,dt);
        if(ready){
            [self record:GoalReminderEvent];
            current->awaitingReturn=collect;
            current->remindedAt=elapsed;
            if(!testing)[praise showGoalReminderAfterMinutes:earnedMinutes];
            earnedMinutes=0;
        }else if(current->awaitingReturn && current->alignment.window.returned>=30){
            [current->returns addObject:@(lround(elapsed-current->remindedAt))];
            current->awaitingReturn=NO;
        }
    }
    if(d.logPage)[self record:topic==ShortVideo?@"短视频相关页面 ≥ 90 秒":@"小说相关页面 ≥ 90 秒"];
    if(d.logPhone)[self record:@"手和疑似手机持续同框"];
    if(d.showDot!=dot)[self icon:d.showDot];
}
-(BOOL)startSegment:(QFRound *)task camera:(BOOL)camera {
    if(current->begin || (!testing && !active()))return NO;
    if(camera){
        if(testing || [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo]!=AVAuthorizationStatusAuthorized){
            message=@"摄像头未授权，可选择仅桌面";return NO;
        }
        detector=[Detector new];
        detector.measureSeat=encourage || task->goal!=nil;
        if(![detector start]){
            [detector stop];detector=nil;message=@"摄像头不可用，可选择仅桌面";return NO;
        }
    }
    current=task;
    if(!current->begin){
        current->identifier=NSUUID.UUID;
        current->planned=minutes;
        current->begin=NSDate.date;
        current->timing=(TrialTiming){.firstInput=-1};
        current->achievements=[NSMutableArray new];
        current->events=[NSMutableArray new];
        current->returns=[NSMutableArray new];
        current->duringPause=paused.count>0;
    }else current->resumes++;
    current->requested=camera;
    current->hadCamera|=camera;
    current->hadDesktop|=!camera;
    current->stopped=nil;
    [praise hide];
    focus=(Focus){0};tracker=(Tracker){0};earnedMinutes=0;
    limit=[NSDate.date dateByAddingTimeInterval:current.remaining];
    startedAt=lastTick=NSProcessInfo.processInfo.systemUptime;
    [self checkpoint:current];
    [self icon:NO];
    if(!testing){
        timer=[NSTimer timerWithTimeInterval:1 target:self selector:@selector(tick:) userInfo:nil repeats:YES];
        [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
    }
    return YES;
}
-(void)start:(BOOL)camera { [self startSegment:current camera:camera]; }
-(void)chooseStart:(NSMenuItem*)item {
    if(current->begin||waiting||guide)return;
    [self requestCamera:item.tag!=0 titles:readingTitles];
}
-(void)requestCamera:(BOOL)camera titles:(BOOL)titles {
    message=nil;
    current->sessionTitles=titles;
    if(!camera || testing)[self start:camera];
    else {
        AVAuthorizationStatus s=[AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
        if(s==AVAuthorizationStatusAuthorized)[self start:YES];
        else if(s==AVAuthorizationStatusNotDetermined){
            waiting=YES;NSUInteger requestID=++token;
            status.button.title=@"静 ◌";
            status.button.toolTip=@"等待摄像头授权";
            [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo completionHandler:^(BOOL ok){
                dispatch_async(dispatch_get_main_queue(),^{
                    if(self->token!=requestID)return;
                    self->waiting=NO;
                    if(ok)[self start:YES];else self->message=@"摄像头未授权，未开始记录";
                    if(!self->current->begin){[self resetRound];[self icon:NO];}
                });
            }];
        } else message=@"摄像头未授权，未开始记录";
    }
    if(!current->begin && !waiting){[self resetRound];[self icon:NO];}
}
-(QFRound *)stopSegment {
    [timer invalidate];timer=nil;
    current->stopped=NSDate.date;
    current->elapsed+=MIN(current.remaining,MAX(0,NSProcessInfo.processInfo.systemUptime-startedAt));
    [self credit:closeRun(&focus,SilentEnd,NO)];
    if(detector)current->cameraAvailable=[detector recent];
    [detector stop];detector=nil;
    // Preserve lifetime totals, but never join evidence across an interruption.
    current->alignment.window=(GoalWindow){0};
    current->awaitingReturn=NO;
    tracker=(Tracker){0};
    QFRound *task=current;
    [self resetRound];limit=nil;
    return task;
}
// Used for both the journal and the final review. Never serialize QFRound itself.
-(NSMutableDictionary *)reviewFor:(QFRound *)task reason:(NSString *)reason {
    BOOL live=task==current && task->begin!=nil;
    double elapsed=task->elapsed;
    if(live)elapsed+=MIN(task.remaining,MAX(0,NSProcessInfo.processInfo.systemUptime-startedAt));
    NSDate *end=task->stopped?:NSDate.date;
    NSString *mode=@"仅桌面";
    if(task->hadCamera){
        mode=task->hadDesktop?@"部分时段使用摄像头":@"桌面和摄像头";
        if(!live && !task->cameraAvailable)mode=[mode stringByAppendingString:@" · 相机停止前无有效信号"];
    }
    if(task->sessionTitles&&!task->hasTitle)mode=[mode stringByAppendingString:@" · 未取得窗口标题"];
    NSMutableDictionary *record=[@{
        @"id":(task->identifier?:NSUUID.UUID).UUIDString,
        @"start":clockText(task->begin,YES),@"end":clockText(end,NO),
        @"startedAt":@((long long)task->begin.timeIntervalSince1970),
        @"endedAt":@((long long)end.timeIntervalSince1970),
        @"activeSeconds":@((NSInteger)elapsed),@"endReason":reason,
        @"events":task->events,@"mode":mode,@"achievements":task->achievements?:@[]
    } mutableCopy];
    if(task->pauses)record[@"pauses"]=@(task->pauses);
    if(collect){
        NSMutableDictionary *trial=[trialData(task->guideInfo,task->timing,encourage,task->planned?:minutes,
                                              elapsed,task->goal?&task->alignment:NULL) mutableCopy];
        trial[@"version"]=NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"]?:@"development";
        trial[@"resumes"]=@(task->resumes);
        trial[@"duringPause"]=@(task->duringPause);
        if(encourage)trial[@"focusSeconds"]=@((NSInteger)MIN(elapsed,task->focusSeconds));
        if(task->goal){
            trial[@"returnSeconds"]=task->returns?:@[];
            trial[@"muted"]=@(task->muted);
            trial[@"titlesEnabled"]=@(task->sessionTitles);
        }
        record[@"trial"]=trial;
    }
    return record;
}
-(void)checkpoint:(QFRound *)task {
    if(!store || !task->begin)return;
    lastCheckpoint=NSProcessInfo.processInfo.systemUptime;
    NSMutableDictionary *record=[self reviewFor:task reason:@"意外中断"];
    record[@"interrupted"]=@YES;
    task->checkpointFailed=![store checkpoint:record];
}
-(void)saveRound:(QFRound *)task reason:(NSString *)reason {
    NSMutableDictionary *record=[self reviewFor:task reason:reason];
    if(store)[store finish:record];
    else [history insertObject:record atIndex:0]; // In-memory simulations.
}
-(void)pauseFocus:(id)sender {
    if(!current->begin || waiting || guide)return;
    [praise hide];
    QFRound *task=[self stopSegment];
    if(task.remaining>0){
        task->pauses++;
        [paused addObject:task];
        [self checkpoint:task];
    } else [self saveRound:task reason:@"计时结束"];
    [self icon:NO];
}
-(void)changeTask:(id)sender {
    if(guide || waiting || (!current->begin && !paused.count))return;
    [self pauseFocus:nil];
    message=nil;
    [self openGuide:nil];
}
// Menu items retain only an opaque identifier, never a paused goal.
-(QFRound *)taskForItem:(NSMenuItem *)item {
    if(!item)return paused.lastObject;
    for(QFRound *task in paused)
        if([task->identifier isEqual:item.representedObject])return task;
    return nil;
}
-(void)resumeFocus:(NSMenuItem *)sender {
    if(current->begin || waiting || guide)return;
    QFRound *task=[self taskForItem:sender];
    if(!task)return;
    message=nil;
    BOOL camera=task->requested && sender.tag==1;
    if([self startSegment:task camera:camera])[paused removeObjectIdenticalTo:task];
}
-(void)finishPaused:(NSMenuItem *)sender {
    [self finishPaused:sender reason:@"暂停后结束"];
}
-(void)finishPaused:(NSMenuItem *)sender reason:(NSString *)reason {
    QFRound *task=[self taskForItem:sender];
    if(!task)return;
    message=nil;
    [paused removeObjectIdenticalTo:task];
    [self saveRound:task reason:reason];
    [self icon:NO];
}
-(void)finish:(id)sender {
    [self finish:sender reason:@"系统中断"];
}
-(void)finish:(id)sender reason:(NSString *)reason {
    [guide cancel];
    token++;waiting=NO;
    if(praise.reminding || ![sender isKindOfClass:NSMenuItem.class])[praise hide];
    if(current->begin)[self saveRound:[self stopSegment] reason:reason];
    else [self resetRound];
    [self icon:NO];
}
-(void)chooseMinutes:(NSMenuItem*)item {minutes=item.tag;}
-(void)toggleEncouragement:(id)sender {
    encourage=!encourage;
    [NSUserDefaults.standardUserDefaults setBool:!encourage forKey:@"NoPraise"];
}
-(void)toggleApp:(NSMenuItem*)item {
    NSString *name=item.representedObject;
    if(!name.length)return;
    if([self isWork:name]){
        [extraWork removeObject:name];[excludedWork addObject:name];
    }else{
        [excludedWork removeObject:name];[extraWork addObject:name];
    }
}
-(void)preview:(id)sender {if(!current->begin&&!waiting)[praise showMinutes:30];}
-(void)toggleDot:(id)sender {dots=!dots;}
-(void)toggleTitle:(id)sender {readingTitles=!readingTitles;}
-(void)muteGoal:(id)sender {
    current->muted=YES;
    current->awaitingReturn=NO;
    [self checkpoint:current];
    if(praise.reminding)[praise hide];
}
-(void)mark:(NSMenuItem*)item {
    NSMutableDictionary *event=item.representedObject;
    event[@"label"]=item.title;[self save];
}
-(void)rate:(NSMenuItem*)item {
    NSMutableDictionary *trial=item.representedObject;
    if([item.title isEqual:@"未评价"])[trial removeObjectForKey:@"feedback"];
    else trial[@"feedback"]=item.title;
    [self save];
}
-(void)erase:(id)sender {[history removeAllObjects];[self save];}
-(NSMenuItem*)add:(NSMenu*)menu text:(NSString*)title action:(SEL)action {
    NSMenuItem *item=[menu addItemWithTitle:title action:action keyEquivalent:@""];
    item.target=self;return item;
}
-(NSMenu*)sub:(NSMenu*)menu text:(NSString*)title {
    NSMenuItem *i=[self add:menu text:title action:NULL];
    i.submenu=[NSMenu new];return i.submenu;
}
-(void)reviewRows:(NSArray *)rows inMenu:(NSMenu *)list {
    for(NSDictionary *session in rows){
        NSArray *items=session[@"events"];
        NSString *name=[NSString stringWithFormat:@"%@ – %@　%lu 条线索",session[@"start"],session[@"end"],(unsigned long)items.count];
        NSMenu *one=[self sub:list text:name];
        [self add:one text:session[@"mode"] action:NULL];
        if(session[@"pauses"]){
            NSInteger seconds=[session[@"activeSeconds"] integerValue];
            [self add:one text:[NSString stringWithFormat:@"暂停 %@ 次 · 扣除暂停后 %ld 分 %02ld 秒",
                session[@"pauses"],(long)(seconds/60),(long)(seconds%60)] action:NULL];
        }
        for(NSString *line in alignmentSummary(session[@"trial"][@"alignment"]))
            [self add:one text:line action:NULL];
        for(NSNumber *n in session[@"achievements"])
            [self add:one text:[NSString stringWithFormat:@"✓  约 %@ 分钟投入",n] action:NULL];
        if(!items.count)[self add:one text:@"没有达到记录门槛的线索" action:NULL];
        for(NSDictionary *e in items){
            NSMenu *entry=[self sub:one text:[NSString stringWithFormat:@"%@  %@  ·  %@",e[@"time"],e[@"kind"],e[@"label"]]];
            for(NSString *label in @[@"正在思考",@"工作或研究",@"主动休息",@"确实分心",@"识别有误",@"待回看"]){
                NSMenuItem *choice=[self add:entry text:label action:@selector(mark:)];
                choice.representedObject=e;choice.state=[label isEqual:e[@"label"]]?NSControlStateValueOn:NSControlStateValueOff;
            }
        }
        if(session[@"endReason"]){
            NSInteger duration=[session[@"activeSeconds"] integerValue];
            NSString *text=session[@"pauses"]?session[@"endReason"]:
                [NSString stringWithFormat:@"%@ · 记录 %ld 分 %02ld 秒",session[@"endReason"],
                 (long)(duration/60),(long)(duration%60)];
            [self add:one text:text action:NULL];
        }
        NSDictionary *trial=session[@"trial"];
        if(trial[@"focusSeconds"]){
            NSInteger seconds=[trial[@"focusSeconds"] integerValue];
            [self add:one text:[NSString stringWithFormat:@"估计投入 %ld 分 %02ld 秒 · 最长一段 %@ 秒",
                (long)(seconds/60),(long)(seconds%60),trial[@"longest"]] action:NULL];
        }
        if(trial){
            NSString *rating=trial[@"feedback"]?:@"未评价";
            NSMenu *feedback=[self sub:one text:[@"这轮工具的作用 · " stringByAppendingString:rating]];
            for(NSString *label in @[@"有帮助",@"没明显影响",@"打断了我",@"未评价"]){
                NSMenuItem *choice=[self add:feedback text:label action:@selector(rate:)];
                choice.representedObject=trial;
                choice.state=[label isEqual:rating];
            }
        }
    }
}
-(void)review:(NSMenu*)menu {
    NSMenu *list=[self sub:menu text:@"回顾记录"];
    if(!history.count)[self add:list text:@"结束一次记录后在这里回看" action:NULL];
    NSUInteger recent=MIN(20,history.count);
    [self reviewRows:[history subarrayWithRange:NSMakeRange(0,recent)] inMenu:list];
    if(history.count>recent){
        NSMenu *archive=[self sub:list text:@"更早的记录"];
        NSMutableDictionary *months=[NSMutableDictionary new];
        for(NSUInteger i=recent;i<history.count;i++){
            NSDictionary *row=history[i];
            NSString *date=row[@"start"];
            NSString *key=row[@"startedAt"] && date.length>=8?[date substringToIndex:8]:@"早期版本";
            if(!months[key])months[key]=[NSMutableArray new];
            [months[key] addObject:row];
        }
        for(NSString *key in [months.allKeys sortedArrayUsingSelector:@selector(compare:)].reverseObjectEnumerator){
            QFReviewMenu *page=[QFReviewMenu new];
            page.sessions=months[key];page.delegate=self;
            [self add:page text:@"回顾" action:NULL];
            NSString *title=[NSString stringWithFormat:@"%@ · %lu 轮",key,(unsigned long)page.sessions.count];
            [self add:archive text:title action:NULL].submenu=page;
        }
    }
    if(history.count){
        [list addItem:NSMenuItem.separatorItem];
        [self add:[self sub:list text:@"清空历史…"] text:@"确认删除所有本地记录" action:@selector(erase:)];
    }
}
-(void)listWorkApps:(NSMenu*)work {
    [self add:work text:@"勾选计入时间的已打开应用，本次启动有效" action:NULL];
    NSMutableSet *names=[NSMutableSet new];
    if(!testing)for(NSRunningApplication *app in NSWorkspace.sharedWorkspace.runningApplications){
        if(app.activationPolicy==NSApplicationActivationPolicyRegular && app.localizedName.length)
            [names addObject:app.localizedName];
    }
    for(NSString *name in [names.allObjects sortedArrayUsingSelector:@selector(localizedStandardCompare:)]){
        NSMenuItem *entry=[self add:work text:name action:@selector(toggleApp:)];
        entry.representedObject=name;entry.state=[self isWork:name];
    }
}
-(NSString *)pausedTitle:(QFRound *)task {
    NSInteger left=(NSInteger)ceil(task.remaining);
    return [NSString stringWithFormat:@"%@ 开始 · 剩余 %ld 分 %02ld 秒",clockText(task->begin,NO),
            (long)(left/60),(long)(left%60)];
}
-(void)addResume:(QFRound *)task menu:(NSMenu *)menu {
    if(task->requested){
        NSMenuItem *camera=[self add:menu text:@"继续专注当前任务 · 桌面和摄像头" action:@selector(resumeFocus:)];
        camera.tag=1;camera.representedObject=task->identifier;
    }
    NSString *title=task->requested?@"继续专注当前任务 · 仅桌面":@"继续专注当前任务";
    [self add:menu text:title action:@selector(resumeFocus:)].representedObject=task->identifier;
}
-(void)addEnd:(QFRound *)task menu:(NSMenu *)menu {
    [self add:menu text:@"结束并保存当前任务" action:@selector(finishPaused:)].representedObject=task->identifier;
}
-(void)menuNeedsUpdate:(NSMenu*)menu {
    [menu removeAllItems];
    if([menu isKindOfClass:QFReviewMenu.class]){
        [self reviewRows:((QFReviewMenu *)menu).sessions inMenu:menu];return;
    }
    if(menu==workMenu){[self listWorkApps:menu];return;}
    [self add:menu text:@"静默专注" action:NULL];
    BOOL saveWarning=store.needsAttention || current->checkpointFailed;
    for(QFRound *task in paused)saveWarning|=task->checkpointFailed;
    if(saveWarning)[self add:menu text:@"部分记录读写异常，请检查本地记录目录" action:NULL];
    if(message)[self add:menu text:message action:NULL];
    if(guide){
        [self add:menu text:@"继续开始前的引导" action:@selector(openGuide:)];
        [self add:menu text:@"取消引导" action:@selector(cancelGuide:)];
    }else if(current->begin||waiting){
        if(waiting)[self add:menu text:@"等待摄像头授权" action:NULL];
        else {
            [self add:menu text:[NSString stringWithFormat:@"将于 %@ 静默结束",clockText(limit,NO)] action:NULL];
            [self add:menu text:@"暂停专注" action:@selector(pauseFocus:)];
            [self add:menu text:@"重新开始专注 · 新任务…" action:@selector(changeTask:)];
            if(paused.count)[self add:menu text:@"结束本轮后可继续上一项" action:NULL];
            [menu addItem:NSMenuItem.separatorItem];
            if(detector)[self add:menu text:[detector recent]?@"摄像头分析中":@"等待摄像头信号" action:NULL];
            if(current->goal){
                if(current->muted)[self add:menu text:@"本轮目标提醒已关闭" action:NULL];
                else {
                    [self add:menu text:current->sessionTitles?@"目标匹配 · 应用和可用标题":@"目标匹配 · 仅应用名" action:NULL];
                    [self add:menu text:@"关闭本轮目标提醒" action:@selector(muteGoal:)];
                }
            }
            if(current->sessionTitles&&!current->hasTitle)[self add:menu text:@"暂未取得窗口标题" action:NULL];
        }
        [self add:menu text:waiting?@"取消":@"结束并保存" action:@selector(endByChoice:)];
    }else if(paused.count){
        QFRound *task=paused.lastObject;
        [self add:menu text:@"已暂停 · 桌面和摄像头均已停止" action:NULL];
        [self add:menu text:[self pausedTitle:task] action:NULL];
        [self addResume:task menu:menu];
        [self add:menu text:@"重新开始专注 · 新任务…" action:@selector(changeTask:)];
        if(paused.count>1){
            NSMenu *others=[self sub:menu text:@"其他暂停的任务"];
            for(QFRound *earlier in paused.reverseObjectEnumerator){
                if(earlier==task)continue;
                NSMenu *options=[self sub:others text:[self pausedTitle:earlier]];
                [self addResume:earlier menu:options];
                [self addEnd:earlier menu:options];
            }
        }
        [menu addItem:NSMenuItem.separatorItem];
        [self addEnd:task menu:menu];
    }else{
        [self add:menu text:@"我想开始专注 · 约 2 分钟" action:@selector(openGuide:)];
        NSMenu *duration=[self sub:menu text:[NSString stringWithFormat:@"本次时长　%ld 分钟",(long)minutes]];
        for(NSNumber *n in @[@5,@15,@25,@50,@90,@120]){
            NSMenuItem *item=[self add:duration text:[NSString stringWithFormat:@"%@ 分钟",n] action:@selector(chooseMinutes:)];
            item.tag=n.integerValue;item.state=item.tag==minutes?NSControlStateValueOn:NSControlStateValueOff;
        }
        [self add:menu text:@"开始 · 仅桌面" action:@selector(chooseStart:)];
        [self add:menu text:@"开始 · 桌面和摄像头" action:@selector(chooseStart:)].tag=1;
        [menu addItem:NSMenuItem.separatorItem];
        [self add:menu text:@"不保存窗口原文或输入内容" action:NULL];
        [self add:menu text:@"同时匹配窗口标题" action:@selector(toggleTitle:)].state=readingTitles;
        [self add:menu text:@"连续 90 秒短视频或小说时标记菜单栏" action:@selector(toggleDot:)].state=dots;
        [menu addItem:NSMenuItem.separatorItem];
        [self add:menu text:@"投入 30 分钟后，等停下来再鼓励" action:@selector(toggleEncouragement:)].state=encourage;
        if(encourage) {
            if(minutes<=30)[self add:menu text:@"本次时长较短，建议选择 50 分钟以上" action:NULL];
            NSMenu *work=[self sub:menu text:@"工作与创作应用"];
            workMenu=work;
            work.delegate=self;
            [self add:work text:@"选择应用" action:NULL];
            [self add:menu text:@"预览 1.5 秒鼓励" action:@selector(preview:)];
        }
        [menu addItem:NSMenuItem.separatorItem];
        [self review:menu];
        NSMenu *trial=[self sub:menu text:@"试用分析"];
        [self add:trial text:@"记录本机试用数据" action:@selector(toggleTrial:)].state=collect;
        [self add:trial text:@"记录仅保存在本机，保留到手动删除" action:NULL];
        [trial addItem:NSMenuItem.separatorItem];
        for(NSString *line in trialSummary(history))[self add:trial text:line action:NULL];
        [trial addItem:NSMenuItem.separatorItem];
        [self add:[self sub:trial text:@"删除试用数据…"] text:@"仅删除分析字段，保留原来的回顾" action:@selector(clearTrial:)];
    }
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *quit=[menu addItemWithTitle:@"退出静默专注" action:@selector(terminate:) keyEquivalent:@"q"];
    quit.target=NSApp;
}
-(void)testBreaks {
    NSMenu *menu=[NSMenu new];
    [self erase:nil];
    minutes=50;collect=YES;encourage=YES;
    current->goal=[GoalProfile goal:@"项目 Atlas" first:@"内部资料"];
    current->guideInfo=@{@"prep":@20,@"game":@NO};
    [self requestCamera:NO titles:YES];
    NSCAssert(current->begin && !detector && !timer,@"simulated start");
    for(int i=1;i<=119;i++)
        [self processApp:@"Word" title:@"项目 Venus" seat:CameraOff phone:NO input:YES dt:1 elapsed:i];
    startedAt-=720;
    [self pauseFocus:nil];[self pauseFocus:nil];
    [self menuNeedsUpdate:menu];
    NSCAssert([menu itemWithTitle:@"继续专注当前任务"] && [menu itemWithTitle:@"重新开始专注 · 新任务…"] &&
              ![menu itemWithTitle:@"暂停专注"],@"paused menu");
    NSCAssert(paused.count==1 && !current->begin && !timer && !detector && !limit && !history.count,@"pause is silent");
    QFRound *original=paused.lastObject;
    NSCAssert(fabs(original.remaining-2280)<1 && original->alignment.offGoal==119,@"remaining time and totals retained");
    for(int i=0;i<300;i++)[self processApp:@"抖音" title:@"" seat:CameraOff phone:YES input:YES dt:1 elapsed:i];
    [self tick:nil];[self finish:nil]; // Simulated sleep while explicitly paused.
    NSCAssert(paused.count==1 && !history.count && original->events.count==0,@"no observations while away");
    [self resumeFocus:[menu itemWithTitle:@"继续专注当前任务"]];
    NSCAssert(current==original && !paused.count && current->sessionTitles &&
              fabs(limit.timeIntervalSinceNow-2280)<1,@"same goal and time budget");
    [self processApp:@"Word" title:@"项目 Venus" seat:CameraOff phone:NO input:YES dt:1 elapsed:721];
    NSCAssert(!current->events.count && current->alignment.offGoal==120,@"no inherited near-trigger");
    startedAt-=60;
    [self changeTask:nil];
    NSCAssert(guide && paused.count==1 && !current->begin && !current->goal,@"new guide with old work on hold");
    [self cancelGuide:nil];
    NSCAssert(!guide && paused.lastObject==original && !current->begin,@"cancelling does not restart monitoring");
    current->goal=[GoalProfile goal:@"项目 Venus" first:@""];
    [self requestCamera:NO titles:YES];
    [self processApp:@"Pages" title:@"项目 Venus" seat:CameraOff phone:NO input:YES dt:1 elapsed:1];
    NSCAssert(current->alignment.related==1 && !current->alignment.offGoal && current.remaining==3000,@"different goal and budget");
    startedAt-=600;
    [self finish:nil];
    NSCAssert(!current->begin && paused.lastObject==original && history.count==1,@"no automatic restart after urgent work");
    [self resumeFocus:nil];
    NSCAssert(current==original && fabs(current.remaining-2220)<1,@"urgent work costs no original time");
    startedAt-=120;
    [self finish:nil];
    NSCAssert([history[0][@"trial"][@"duration"] integerValue]==900 &&
              [history[1][@"trial"][@"duration"] integerValue]==600 &&
              [history[0][@"pauses"] integerValue]==2 && history.count==2,@"separate active durations");
    NSCAssert(![history.description.lowercaseString containsString:@"atlas"] &&
              ![history.description.lowercaseString containsString:@"venus"],@"no project text persisted");
    puts("PASS  pause, sleep, resume, cancelled switch, separate urgent task, private totals");
    [self erase:nil];
    current->goal=[GoalProfile goal:@"项目 Atlas" first:@""];
    [self requestCamera:NO titles:YES];
    [self muteGoal:nil];
    focus.seconds=1860;
    startedAt-=1860;
    [self pauseFocus:nil];
    original=paused.lastObject;
    [self requestCamera:NO titles:NO];
    [self pauseFocus:nil];
    [self menuNeedsUpdate:menu];
    NSMenu *others=[menu itemWithTitle:@"其他暂停的任务"].submenu;
    NSCAssert(others.numberOfItems==1,@"can return to an earlier interrupted project without discarding the latest one");
    NSMenu *first=[others itemAtIndex:0].submenu;
    NSMenuItem *resume=[first itemWithTitle:@"继续专注当前任务"];
    NSCAssert(resume && [NSApp sendAction:resume.action to:resume.target from:resume],@"resume menu action");
    NSCAssert(current==original && current->muted && !focus.seconds && paused.count==1,@"separate settings and work stretches");
    [self finish:nil];
    NSCAssert([history[0][@"achievements"] isEqual:@[@31]],@"earned credit kept once across pause");
    [self finishPaused:nil];
    NSCAssert(!paused.count && history.count==2,@"end held task without restarting");
    puts("PASS  nested interruptions, selected resume, retained settings, silent credit");
    collect=NO;
    [self requestCamera:NO titles:NO];
    // Simulate a round whose last segment used the camera. No device is opened.
    current->requested=YES;current->hadCamera=YES;current->hadDesktop=NO;
    current->cameraAvailable=YES;
    NSTimer *pending=[NSTimer timerWithTimeInterval:60 repeats:YES block:^(NSTimer *unused){}];
    timer=pending;
    [self pauseFocus:nil];
    NSCAssert(!pending.valid && !timer,@"timer invalidated when paused");
    [self menuNeedsUpdate:menu];
    NSMenuItem *camera=[menu itemWithTitle:@"继续专注当前任务 · 桌面和摄像头"];
    NSMenuItem *desktop=[menu itemWithTitle:@"继续专注当前任务 · 仅桌面"];
    NSCAssert(camera && desktop && camera.tag==1 && !desktop.tag,@"explicit camera choice");
    [self resumeFocus:camera];
    NSCAssert(!current->begin && !detector && paused.count==1,@"camera unavailable leaves original on hold");
    [self resumeFocus:desktop];
    NSCAssert(current->begin && !detector && !current->requested && !paused.count,@"explicit desktop fallback");
    [self pauseFocus:nil];
    [self applicationWillTerminate:[NSNotification notificationWithName:NSApplicationWillTerminateNotification object:NSApp]];
    NSCAssert(!paused.count && !current->begin && history.count==3 && !history[0][@"trial"],@"quit finalizes held tasks once with opt-out honored");
    puts("PASS  timer stopped, unavailable camera, desktop fallback and quit");
}
-(void)testHistory {
    NSString *dir=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSFileManager *fm=NSFileManager.defaultManager;
    store=[[QFHistory alloc] initWithDirectory:dir];
    NSCAssert(store && !store.needsAttention,@"isolated history");
    NSCAssert(![[QFHistory alloc] initWithDirectory:dir],@"do not recover an active app's journal");
    history=store.rows;
    minutes=50;collect=YES;encourage=YES;
    for(int i=0;i<35;i++){
        [self requestCamera:NO titles:NO];
        startedAt-=60;
        [self endByChoice:nil];
    }
    NSString *oldest=history.lastObject[@"id"];
    store=nil;
    store=[[QFHistory alloc] initWithDirectory:dir];
    history=store.rows;
    NSCAssert(history.count==35 && [history.lastObject[@"id"] isEqual:oldest],@"keep more than 30 after restart");
    NSMenu *menu=[NSMenu new];
    [self menuNeedsUpdate:menu];
    NSMenu *list=[menu itemWithTitle:@"回顾记录"].submenu;
    NSMenu *archive=[list itemWithTitle:@"更早的记录"].submenu;
    NSMenu *month=[archive itemAtIndex:0].submenu;
    [self menuNeedsUpdate:month];
    NSCAssert(month.numberOfItems>0,@"older reviews remain accessible");
    NSMenu *rating=[[[month itemAtIndex:0] submenu] itemWithTitle:@"这轮工具的作用 · 未评价"].submenu;
    [self rate:[rating itemWithTitle:@"打断了我"]];
    NSArray *saved=[QFHistory readCompleted:dir];
    NSCAssert([[[saved valueForKey:@"trial"] valueForKey:@"feedback"] containsObject:@"打断了我"],@"rating persisted");
    puts("PASS  35 rounds retained, older reviews, optional feedback, single writer");

    current->goal=[GoalProfile goal:@"项目 Atlas" first:@"NEVER_STORE"];
    current->guideInfo=@{@"prep":@15,@"game":@YES,@"text":@"NEVER_STORE"};
    [self requestCamera:NO titles:YES];
    for(int i=1;i<=120;i++)
        [self processApp:@"Pages" title:@"项目 Venus" seat:CameraOff phone:NO input:YES dt:1 elapsed:i];
    for(int i=121;i<=150;i++)
        [self processApp:@"Pages" title:@"项目 Atlas" seat:CameraOff phone:NO input:YES dt:1 elapsed:i];
    startedAt-=150;
    [self pauseFocus:nil];
    [self resumeFocus:nil];
    for(int i=151;i<=195;i++)
        [self processApp:@"Pages" title:@"项目 Atlas" seat:CameraOff phone:NO input:YES dt:1 elapsed:i];
    startedAt-=45;
    [self endByChoice:nil];
    NSDictionary *trial=history[0][@"trial"];
    NSCAssert([trial[@"focusSeconds"] intValue]==75 && [trial[@"longest"] intValue]==45 &&
              [trial[@"duration"] intValue]==195 && [trial[@"resumes"] intValue]==1,@"segment totals");
    NSCAssert([trial[@"returnSeconds"] isEqual:@[@30]],@"one confirmed return");
    NSString *report=[trialSummary(history) componentsJoinedByString:@" "];
    NSCAssert([report containsString:@"36 轮"] && [report containsString:@"打断 1 次"] &&
              [report containsString:@"1 / 1 次"] && [report containsString:@"1 分 15 秒"],@"actual summary");
    puts("PASS  measured time across pauses and a sustained return after a reminder");

    current->goal=[GoalProfile goal:@"项目 Atlas" first:@"NEVER_STORE"];
    [self requestCamera:NO titles:YES];
    for(int i=1;i<=120;i++)
        [self processApp:@"Pages" title:@"项目 Venus" seat:CameraOff phone:NO input:YES dt:1 elapsed:i];
    startedAt-=120;
    [self pauseFocus:nil];
    [self requestCamera:NO titles:NO];
    startedAt-=33;
    [self checkpoint:current];
    NSCAssert([QFHistory readCompleted:dir].count==36,@"incomplete rows are not completed");
    NSArray *files=[fm contentsOfDirectoryAtPath:dir error:NULL];
    NSCAssert(files.count==3,@"one progress file for each live or paused round");
    for(NSString *name in files){
        NSString *path=[dir stringByAppendingPathComponent:name];
        NSString *json=[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
        for(NSString *secret in @[@"Atlas",@"Venus",@"NEVER_STORE",@"Pages"])
            NSCAssert(![json containsString:secret],@"no task, title or app in journal or archive");
        NSCAssert(([[fm attributesOfItemAtPath:path error:NULL] filePosixPermissions]&077)==0,@"private files");
    }
    // Simulate the process disappearing without the normal termination callback.
    [paused removeAllObjects];[self resetRound];store=nil;
    store=[[QFHistory alloc] initWithDirectory:dir];history=store.rows;
    NSCAssert(history.count==38 && [history[0][@"interrupted"] boolValue] && [history[1][@"interrupted"] boolValue] &&
              [history[0][@"activeSeconds"] intValue]+[history[1][@"activeSeconds"] intValue]==153,@"last checkpoints retained");
    NSCAssert(!current->begin && !detector && !timer && !paused.count,@"never resume monitoring after recovery");
    report=[trialSummary(history) componentsJoinedByString:@" "];
    NSCAssert([report containsString:@"意外中断 2 轮"] && [report containsString:@"共 36 轮"],@"no bias from incomplete trials");
    NSCAssert([store checkpoint:history[0]],@"simulate crash after archive write but before journal removal");
    store=nil;store=[[QFHistory alloc] initWithDirectory:dir];history=store.rows;
    NSCAssert(history.count==38 && [fm contentsOfDirectoryAtPath:dir error:NULL].count==1,@"idempotent recovery");
    [self clearTrial:nil];
    for(NSDictionary *row in [QFHistory readCompleted:dir])NSCAssert(!row[@"trial"],@"erase only trial data");
    [self erase:nil];
    NSCAssert(![QFHistory readCompleted:dir].count,@"erase all history");
    collect=NO;
    [self requestCamera:NO titles:NO];
    [self endByChoice:nil];
    NSCAssert(![QFHistory readCompleted:dir][0][@"trial"],@"opt-out survives writes");
    store=nil;
    puts("PASS  on-disk recovery, deduplication, private fields, opt-out, erasure");
    NSString *path=[dir stringByAppendingPathComponent:@"history.json"];
    NSData *legacy=[NSJSONSerialization dataWithJSONObject:@[@{@"start":@"01月01日 10:00",
        @"end":@"10:20:00",@"mode":@"仅桌面",@"events":@[],@"achievements":@[]}] options:0 error:NULL];
    [legacy writeToFile:path atomically:YES];
    store=[[QFHistory alloc] initWithDirectory:dir];history=store.rows;
    [self requestCamera:NO titles:NO];[self endByChoice:nil];
    NSCAssert([QFHistory readCompleted:dir].count==2 && !history[1][@"id"],@"keep unversioned reviews");
    store=nil;
    NSData *broken=[@"[" dataUsingEncoding:NSUTF8StringEncoding];
    [broken writeToFile:path atomically:YES];
    store=[[QFHistory alloc] initWithDirectory:dir];history=store.rows;
    [self requestCamera:NO titles:NO];[self endByChoice:nil];
    NSCAssert(store.needsAttention && [[NSData dataWithContentsOfFile:path] isEqual:broken],@"never overwrite unreadable data");
    store=nil;
    [legacy writeToFile:path atomically:YES];
    store=[[QFHistory alloc] initWithDirectory:dir];
    NSCAssert(store.rows.count==2 && !store.rows[0][@"interrupted"],@"retain final review across failed writes");
    store=nil;
    [fm removeItemAtPath:dir error:NULL];
    puts("PASS  legacy reviews, unreadable archive protection and write retry");
}
-(int)test {
    testing=YES;
    testTrials();
    [Guide test];
    NSCAssert(assessActivity(nil,@"ChatGPT",@"如何研究抖音投放").topic==Other,@"false match");
    NSCAssert(assessActivity(nil,@"Safari",@"章节 - 起点中文网").topic==Fiction,@"fiction");
    NSCAssert(assessActivity(nil,@"Safari",@"短片 - YouTube Shorts").topic==ShortVideo,@"video");
    minutes=50;history=[NSMutableArray new];encourage=YES;
    extraWork=[NSMutableSet new];excludedWork=[NSMutableSet new];
    NSCAssert([self isWork:@"ChatGPT"]&&![self isWork:@"Safari"],@"conservative app defaults");
    NSMenuItem *appChoice=[NSMenuItem new];appChoice.representedObject=@"Safari";
    [self toggleApp:appChoice];NSCAssert([self isWork:@"Safari"],@"custom work apps");
    [self toggleApp:appChoice];NSCAssert(![self isWork:@"Safari"],@"exclude");
    [self openGuide:nil];
    NSCAssert(guide && !current->begin && !detector && !timer,@"guide does not start monitoring");
    Guide *existing=guide;[self openGuide:nil];
    NSCAssert(existing==guide,@"reopen keeps answers");
    [self cancelGuide:nil];
    NSCAssert(!guide && !current->guideInfo && !current->begin && !history.count,@"cancel leaves no trial");
    current->achievements=[NSMutableArray new];focus.seconds=2100;
    NSMenu *menu=[NSMenu new];
    [self menuNeedsUpdate:menu];
    NSCAssert(!dots&&!readingTitles&&!current->begin&&!detector&&[menu itemWithTitle:@"开始 · 仅桌面"],@"idle");
    NSCAssert([menu itemWithTitle:@"我想开始专注 · 约 2 分钟"]&&[menu itemWithTitle:@"试用分析"],@"entry points");
    current->begin=NSDate.date;limit=[current->begin dateByAddingTimeInterval:-1];current->events=[NSMutableArray new];
    [self openGuide:nil];NSCAssert(!guide,@"do not interrupt existing work");
    [self record:@"手和疑似手机持续同框"];
    [self menuNeedsUpdate:menu];
    NSCAssert([menu itemWithTitle:@"暂停专注"] && [menu itemWithTitle:@"重新开始专注 · 新任务…"],@"pause or start a different task while working");
    NSCAssert(![menu itemWithTitle:@"回顾记录"]&&[menu itemWithTitle:@"结束并保存"],@"no mid-session feedback");
    [self tick:nil];
    NSCAssert(!current->begin&&history.count==1,@"silent timer");
    NSCAssert([history[0][@"achievements"] isEqual:@[@35]],@"review credit");
    NSData *encoded=[NSJSONSerialization dataWithJSONObject:history options:0 error:NULL];
    history=[NSJSONSerialization JSONObjectWithData:encoded options:NSJSONReadingMutableContainers error:NULL];
    NSCAssert(history.count==1,@"history round trip");
    [self menuNeedsUpdate:menu];
    NSMenu *historyMenu=[menu itemWithTitle:@"回顾记录"].submenu;
    NSMenu *labels=[[[historyMenu itemAtIndex:0].submenu itemAtIndex:2] submenu];
    [self mark:[labels itemWithTitle:@"正在思考"]];
    NSCAssert([history[0][@"events"][0][@"label"] isEqual:@"正在思考"],@"review");
    current->begin=NSDate.date;current->events=[NSMutableArray new];focus.seconds=1830;
    current->achievements=[NSMutableArray new];lastTick=NSProcessInfo.processInfo.systemUptime;
    [self endByChoice:[NSMenuItem new]];
    NSCAssert([history[0][@"achievements"] isEqual:@[@30]],@"one credit on manual end");
    NSCAssert(!history[0][@"trial"],@"opt-out");
    collect=YES;current->guideInfo=@{@"prep":@125,@"game":@YES};
    current->timing=(TrialTiming){.firstInput=17,.longest=850};
    startedAt=NSProcessInfo.processInfo.systemUptime-900;
    current->begin=NSDate.date;current->events=[NSMutableArray new];current->achievements=[NSMutableArray new];
    [self finish:nil];
    NSCAssert([history[0][@"trial"][@"guided"] boolValue]&&!current->guideInfo,@"guide recorded");
    [self clearTrial:nil];
    NSCAssert(!history[0][@"trial"]&&history.count==3,@"remove only analytics");
    [self erase:nil];NSCAssert(history.count==0,@"erase");
    current->begin=NSDate.date;current->events=[NSMutableArray new];current->achievements=[NSMutableArray new];
    startedAt=NSProcessInfo.processInfo.systemUptime-300;
    encourage=NO;collect=YES;current->sessionTitles=YES;
    current->goal=[GoalProfile goal:@"项目 Apollo" first:@"Check SecretStep"];
    current->guideInfo=@{@"game":@NO,@"prep":@100};
    for(int t=1;t<=120;t++)
        [self processApp:@"Word" title:@"Project Apollo internal" seat:CameraOff phone:NO input:YES dt:1 elapsed:t];
    NSCAssert(current->events.count==0,@"related work remains quiet");
    for(int t=121;t<=240;t++)
        [self processApp:@"Word" title:@"Project Venus internal" seat:CameraOff phone:NO input:YES dt:1 elapsed:t];
    NSCAssert(current->events.count==1,@"one reminder even with encouragement off");
    [self finish:nil];
    NSCAssert(!current->goal && !current->alignment.reminders && [history[0][@"trial"][@"alignment"][@"reminders"] intValue]==1,@"session privacy");
    NSData *json=[NSJSONSerialization dataWithJSONObject:history options:0 error:NULL];
    NSString *plain=[[[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] lowercaseString];
    for(NSString *secret in @[@"apollo",@"secretstep",@"venus",@"internal",@"word"])
        NSCAssert(![plain containsString:secret],@"no goal, first step, app, keywords or title in history");
    [self clearTrial:nil];
    NSCAssert(!history[0][@"trial"] && [history[0][@"events"] count]==1,@"review without analytics");
    current->begin=NSDate.date;current->events=[NSMutableArray new];current->achievements=[NSMutableArray new];
    tracker=(Tracker){0};focus=(Focus){0};
    encourage=YES;collect=NO;
    current->goal=[GoalProfile goal:@"研究抖音投放，项目 A" first:@""];
    for(int t=1;t<=125;t++)
        [self processApp:@"抖音" title:@"" seat:Present phone:NO input:YES dt:1 elapsed:t];
    NSCAssert(current->events.count==0 && current->alignment.related==125,@"related platform suppresses legacy leisure events");
    for(int t=126;t<=250;t++)
        [self processApp:@"Safari" title:@"项目 B" seat:Present phone:NO input:YES dt:1 elapsed:t];
    NSCAssert(!current->alignment.reminders && current->alignment.unclear==125,@"no title matching without opt-in");
    current->sessionTitles=YES;
    for(int t=251;t<=375;t++)
        [self processApp:@"Safari" title:@"项目 B" seat:UnknownSeat phone:NO input:YES dt:1 elapsed:t];
    NSCAssert(!current->alignment.reminders,@"missing camera evidence");
    for(int t=376;t<=500;t++)
        [self processApp:@"Safari" title:@"项目 B" seat:Present phone:NO input:YES dt:1 elapsed:t];
    NSCAssert(current->alignment.reminders==1 && current->events.count==1,@"matching independent of trial opt-in");
    [self muteGoal:nil];
    for(int t=501;t<=900;t++)
        [self processApp:@"Safari" title:t<570?@"项目 A":@"项目 B" seat:Present phone:NO input:YES dt:1 elapsed:t];
    NSCAssert(current->events.count==1,@"mute for this round");
    [self finish:nil];
    NSCAssert(!current->goal && !current->muted && !current->sessionTitles && !history[0][@"trial"],@"reset after opt-out");
    waiting=YES;current->goal=[GoalProfile goal:@"研究抖音投放" first:@""];
    [self finish:nil];
    NSCAssert(!waiting && !current->goal && history.count==2,@"cancelled permission prompt retains no goal");
    current->begin=NSDate.date;current->events=[NSMutableArray new];current->achievements=[NSMutableArray new];
    current->goal=[GoalProfile goal:@"修改客户方案" first:@""];
    tracker=(Tracker){0};focus=(Focus){.seconds=1860};
    for(int t=1;t<=90;t++)
        [self processApp:@"抖音" title:@"" seat:CameraOff phone:NO input:YES dt:1 elapsed:t];
    NSCAssert(earnedMinutes==31 && current->alignment.reminders==0,@"defer earned praise until decision");
    for(int t=91;t<=120;t++)
        [self processApp:@"抖音" title:@"" seat:CameraOff phone:NO input:YES dt:1 elapsed:t];
    NSCAssert(!earnedMinutes && current->alignment.reminders==1 && [current->achievements isEqual:@[@31]],@"keep the credit with one nudge");
    [self finish:nil];
    [self testBreaks];
    [self testHistory];
    puts("PASS  one combined message after a productive stretch");
    puts("PASS  independent controls, no titles by default, camera gaps, mute, cancellation");
    puts("PASS  simulated alignment, one reminder, session cleanup, private history");
    puts("PASS  title filtering, private defaults, manual review, timer, marking, deletion");
    return 0;
}
@end
int main(int argc,char**argv){
    @autoreleasepool{
        umask(0077);
        if(argc==2 && !strcmp(argv[1],"--trial-summary")){
            NSString *path=[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/QuietFocus"];
            NSArray *rows=[QFHistory readCompleted:path];
            if(!rows)return 2;
            for(NSString *line in trialSummary(rows))puts(line.UTF8String);
            return 0;
        }
        if(argc==2 && !strcmp(argv[1],"--request-guide")){
            for(NSRunningApplication *other in [NSRunningApplication runningApplicationsWithBundleIdentifier:@"local.adhdhelper.QuietFocus"]){
                if(other.processIdentifier==NSProcessInfo.processInfo.processIdentifier)continue;
                [NSDistributedNotificationCenter.defaultCenter postNotificationName:@"local.adhdhelper.QuietFocus.showGuide"
                  object:nil userInfo:nil deliverImmediately:YES];
                return 0;
            }
            return 3;
        }
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        __attribute__((objc_precise_lifetime)) Quiet *app=[Quiet new];
        if(argc==2&&!strcmp(argv[1],"--self-test"))return [app test];
        NSApp.delegate=app;
        [NSApp run];
    }
    return 0;
}
