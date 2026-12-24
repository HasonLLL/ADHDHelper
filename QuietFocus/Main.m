#import <AppKit/AppKit.h>
#import "Camera.h"
#import "Praise.h"
#import "Guide.h"
#import "Trial.h"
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
    fmt.dateFormat=full?@"MM月dd日 HH:mm":@"HH:mm:ss";
    return [fmt stringFromDate:date];
}
// A suspended round holds estimates and goal keywords in memory only.
// It has no timer, desktop sample, camera handle or pending notification.
@interface QFRound : NSObject {
@public
    NSDate *begin,*stopped;
    NSUUID *identifier;
    NSDictionary *guideInfo;
    GoalProfile *goal;
    Alignment alignment;
    TrialTiming timing;
    NSMutableArray *achievements,*events;
    NSInteger planned,pauses;
    double elapsed;
    BOOL sessionTitles,muted,hasTitle,requested,hadCamera,hadDesktop,cameraAvailable;
}
-(double)remaining;
@end
@implementation QFRound
-(double)remaining {return MAX(0,60*planned-elapsed);}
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
    double lastTick;
    Detector *detector;
    NSMutableArray *history;
    NSString *file,*message;
    NSInteger minutes;
    BOOL dots,readingTitles,waiting,dot,testing;
    NSUInteger token;
}
-(void)openGuide:(id)sender;
-(void)chooseStart:(NSMenuItem *)item;
-(void)requestCamera:(BOOL)camera titles:(BOOL)titles;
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
    if(testing)return;
    NSData *data=[NSJSONSerialization dataWithJSONObject:history options:0 error:NULL];
    if(!data||![data writeToFile:file options:NSDataWritingAtomic error:NULL])
        message=@"记录未能写入磁盘，本次仅保留在内存中";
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
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:NULL];
    file=[dir stringByAppendingPathComponent:@"history.json"];
    NSData *data=[NSData dataWithContentsOfFile:file];
    id saved=data?[NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:NULL]:nil;
    history=[saved isKindOfClass:NSArray.class]?saved:[NSMutableArray new];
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
    while(paused.count)[self finishPaused:nil];
    [self finish:nil];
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
    [self finish:sender];
}
-(void)tick:(id)sender {
    if(!current->begin || (sender && sender!=timer))return;
    double t=NSProcessInfo.processInfo.systemUptime;
    if(NSDate.date.timeIntervalSince1970>=limit.timeIntervalSince1970||!active()||t-lastTick>10) {
        [self finish:nil];return;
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
    [self processApp:front.localizedName?:@"" title:title seat:seat phone:hit input:input dt:dt elapsed:current->elapsed+(t-startedAt)];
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
        Reward reward=focusStep(&focus,e,dt);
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
            if(!testing)[praise showGoalReminderAfterMinutes:earnedMinutes];
            earnedMinutes=0;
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
    }
    current->requested=camera;
    current->hadCamera|=camera;
    current->hadDesktop|=!camera;
    current->stopped=nil;
    [praise hide];
    focus=(Focus){0};tracker=(Tracker){0};earnedMinutes=0;
    limit=[NSDate.date dateByAddingTimeInterval:current.remaining];
    startedAt=lastTick=NSProcessInfo.processInfo.systemUptime;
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
    tracker=(Tracker){0};
    QFRound *task=current;
    [self resetRound];limit=nil;
    return task;
}
-(void)saveRound:(QFRound *)task {
    NSString *mode=@"仅桌面";
    if(task->hadCamera){
        mode=task->hadDesktop?@"部分时段使用摄像头":@"桌面和摄像头";
        if(!task->cameraAvailable)mode=[mode stringByAppendingString:@" · 相机停止前无有效信号"];
    }
    if(task->sessionTitles&&!task->hasTitle)mode=[mode stringByAppendingString:@" · 未取得窗口标题"];
    NSMutableDictionary *record=[@{@"start":clockText(task->begin,YES),@"end":clockText(task->stopped,NO),
        @"events":task->events,@"mode":mode,@"achievements":task->achievements?:@[]} mutableCopy];
    if(task->pauses){
        record[@"pauses"]=@(task->pauses);
        record[@"activeSeconds"]=@((NSInteger)task->elapsed);
    }
    if(collect)record[@"trial"]=trialData(task->guideInfo,task->timing,encourage,task->planned?:minutes,
                                         task->elapsed,task->goal?&task->alignment:NULL);
    [history insertObject:record atIndex:0];
    if(history.count>30)[history removeLastObject];
    [self save];
}
-(void)pauseFocus:(id)sender {
    if(!current->begin || waiting || guide)return;
    [praise hide];
    QFRound *task=[self stopSegment];
    if(task.remaining>0){
        task->pauses++;
        [paused addObject:task];
    } else [self saveRound:task];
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
    QFRound *task=[self taskForItem:sender];
    if(!task)return;
    message=nil;
    [paused removeObjectIdenticalTo:task];
    [self saveRound:task];
    [self icon:NO];
}
-(void)finish:(id)sender {
    [guide cancel];
    token++;waiting=NO;
    if(praise.reminding || ![sender isKindOfClass:NSMenuItem.class])[praise hide];
    if(current->begin)[self saveRound:[self stopSegment]];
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
    if(praise.reminding)[praise hide];
}
-(void)mark:(NSMenuItem*)item {
    NSMutableDictionary *event=item.representedObject;
    event[@"label"]=item.title;[self save];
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
-(void)review:(NSMenu*)menu {
    NSMenu *list=[self sub:menu text:@"回顾记录"];
    if(!history.count)[self add:list text:@"结束一次记录后在这里回看" action:NULL];
    for(NSDictionary *session in history){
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
    if(menu==workMenu){[self listWorkApps:menu];return;}
    [self add:menu text:@"静默专注" action:NULL];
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
            NSString *path=[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/QuietFocus/history.json"];
            NSData *raw=[NSData dataWithContentsOfFile:path];
            id rows=raw?[NSJSONSerialization JSONObjectWithData:raw options:0 error:NULL]:nil;
            if(raw&&![rows isKindOfClass:NSArray.class])return 2;
            for(NSString *line in trialSummary(rows?:@[]))puts(line.UTF8String);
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
