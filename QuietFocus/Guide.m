#import "Guide.h"
#import <QuartzCore/QuartzCore.h>

static NSColor *ink(unsigned rgb) {
    return [NSColor colorWithSRGBRed:((rgb>>16)&255)/255.0 green:((rgb>>8)&255)/255.0
                             blue:(rgb&255)/255.0 alpha:1];
}
@interface GuideCanvas : NSView
@end
@implementation GuideCanvas
-(BOOL)isFlipped{return YES;}
@end

// A native button keeps keyboard navigation and VoiceOver semantics.
@interface GuideButton : NSButton
@property NSInteger style;
@end
@implementation GuideButton
-(void)drawRect:(NSRect)dirty {
    BOOL filled=self.style==1, tile=self.style==2;
    NSColor *bg=ink(filled?0x176553:tile?0xe3eee8:0xebf1ec);
    if(self.highlighted)bg=ink(filled?0x124b40:0xcde5d9);
    if(!self.enabled)bg=ink(0x176553);
    [bg setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:10 yRadius:10] fill];
    NSDictionary *attrs=@{NSFontAttributeName:[NSFont systemFontOfSize:tile?19:14 weight:NSFontWeightSemibold],
                          NSForegroundColorAttributeName:filled||!self.enabled?NSColor.whiteColor:ink(0x205b4d)};
    NSSize size=[self.title sizeWithAttributes:attrs];
    [self.title drawAtPoint:NSMakePoint(round((NSWidth(self.bounds)-size.width)/2),
                                        round((NSHeight(self.bounds)-size.height)/2)) withAttributes:attrs];
}
@end

@implementation Guide {
    NSWindow *window;
    GuideCanvas *canvas;
    GuideResult complete;
    NSInteger length,step,expected;
    NSString *goal,*first;
    NSTextField *entry,*prompt;
    NSArray<NSNumber *> *layout;
    BOOL gameDone,finished,showing,useTitles,switching;
    double openedAt;
}
-(instancetype)initWithMinutes:(NSInteger)minutes titles:(BOOL)titles completion:(GuideResult)callback {
    if((self=[super init])){
        complete=[callback copy];length=minutes;useTitles=titles;goal=@"";first=@"";
        window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,540,480)
            styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable
            backing:NSBackingStoreBuffered defer:NO];
        window.title=@"静默专注";
        window.titlebarAppearsTransparent=YES;
        window.backgroundColor=ink(0xf6f8f5);
        window.appearance=[NSAppearance appearanceNamed:NSAppearanceNameAqua];
        window.releasedWhenClosed=NO;
        window.restorable=NO;
        window.delegate=self;
        canvas=[[GuideCanvas alloc]initWithFrame:NSMakeRect(0,0,540,480)];
        window.contentView=canvas;
        [window center];
        openedAt=NSProcessInfo.processInfo.systemUptime;
        [self render];
    }
    return self;
}
-(NSTextField*)line:(NSString*)text frame:(NSRect)frame size:(CGFloat)size color:(unsigned)rgb bold:(BOOL)bold {
    NSTextField *label=[NSTextField labelWithString:text];
    label.frame=frame;
    label.font=[NSFont systemFontOfSize:size weight:bold?NSFontWeightSemibold:NSFontWeightRegular];
    label.textColor=ink(rgb);
    label.lineBreakMode=NSLineBreakByTruncatingTail;
    [canvas addSubview:label];
    return label;
}
-(GuideButton*)button:(NSString*)title frame:(NSRect)frame style:(NSInteger)style action:(SEL)action {
    GuideButton *b=[[GuideButton alloc]initWithFrame:frame];
    b.bordered=NO;b.title=title;b.style=style;b.target=self;b.action=action;
    b.focusRingType=NSFocusRingTypeExterior;
    [canvas addSubview:b];return b;
}
-(void)fieldWithText:(NSString*)text placeholder:(NSString*)hint {
    entry=[[NSTextField alloc] initWithFrame:NSMakeRect(34,204,472,42)];
    entry.bezelStyle=NSTextFieldRoundedBezel;entry.controlSize=NSControlSizeLarge;
    entry.font=[NSFont systemFontOfSize:17];entry.placeholderString=hint;
    entry.stringValue=text;entry.target=self;entry.action=@selector(next:);
    entry.usesSingleLineMode=YES;entry.lineBreakMode=NSLineBreakByTruncatingTail;
    entry.automaticTextCompletionEnabled=NO;
    [entry setAccessibilityLabel:hint];
    [canvas addSubview:entry];
    if(showing)[window makeFirstResponder:entry];
}
-(void)remember {
    if(!entry)return;
    NSString *text=[entry.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if(step==0)goal=text;
    if(step==1)first=text;
    entry.action=NULL;
    [window makeFirstResponder:nil];
    entry.stringValue=@"";entry=nil;
    [window.undoManager removeAllActions];
}
-(void)toggleTitles:(NSButton*)sender {useTitles=sender.state==NSControlStateValueOn;}
-(void)titleOption {
    NSButton *check=[NSButton checkboxWithTitle:@"本轮同时匹配窗口标题，帮助区分网页和项目"
                      target:self action:@selector(toggleTitles:)];
    check.frame=NSMakeRect(34,318,478,25);
    check.state=useTitles;
    [canvas addSubview:check];
}
-(void)render {
    for(NSView *v in [canvas.subviews copy])[v removeFromSuperview];
    prompt=nil;
    NSArray *chapters=@[@"选一件事",@"把第一步缩小",@"收回注意力",@"准备动手"];
    NSArray *paces=@[@"约 30 秒",@"约 45 秒",@"约 20 秒",@"约 40 秒"];
    NSString *top=[NSString stringWithFormat:@"0%ld  /  04     %@",(long)step+1,chapters[step]];
    [self line:top frame:NSMakeRect(34,13,310,23) size:14 color:0x176553 bold:YES];
    NSTextField *pace=[self line:paces[step] frame:NSMakeRect(370,13,136,23) size:14 color:0x566e62 bold:NO];
    pace.alignment=NSTextAlignmentRight;
    for(int k=0;k<4;k++){
        NSView *bar=[[NSView alloc]initWithFrame:NSMakeRect(36+119*k,46,111,4)];
        bar.wantsLayer=YES;bar.layer.cornerRadius=2;
        bar.layer.backgroundColor=ink(k<=step?0x267963:0xdde6de).CGColor;
        [canvas addSubview:bar];
    }
    NSArray *questions=@[@"这一轮，最想推进哪一件事？",@"两分钟内，能先做哪一步？",
                         @"从 1 到 9，依次点亮。",@"现在，只做刚才那一步。"];
    BOOL quick=switching && step==0;
    [self line:quick?@"现在要先处理哪件事？":questions[step] frame:NSMakeRect(33,78,478,44) size:27 color:0x17372f bold:YES];
    NSString *primary=@"下一步";
    if(step<=1){
        NSString *hint=step==0?@"想象结束时，有什么小变化就算有进展？":
            (goal.length?[NSString stringWithFormat:@"这一轮想做的事　%@",goal]:@"小到现在就能做，哪怕只写一句话。");
        if(quick)hint=@"上一项已暂停。处理完这件事，可以回去接着做。";
        [self line:hint frame:NSMakeRect(34,136,472,28) size:16 color:0x435c53 bold:NO];
        [self fieldWithText:step?first:goal placeholder:step?@"例如，打开文档，改第一句开场白":@"例如，把客户话术改出一个初稿"];
        NSString *help=step?@"卡住时，可以选一个开头":@"写上项目名更容易匹配。留空就跳过目标提醒。";
        if(quick)help=@"赶时间可以直接开始。留空目标就跳过本轮目标提醒。";
        [self line:help
              frame:NSMakeRect(34,269,474,25) size:14 color:0x54685e bold:NO];
        if(step){
            NSArray *a=@[@"写下第一句",@"改好一处",@"找到一条资料"];
            for(int i=0;i<3;i++)
                [self button:a[i] frame:NSMakeRect(30+158*i,300,150,38) style:0 action:@selector(suggest:)];
        }
        if(!step)[self titleOption];
        [self line:@"只在本机用关键词匹配本轮目标，结束即清除。原文和标题不保存。"
              frame:NSMakeRect(34,365,475,23) size:13 color:0x54685e bold:NO];
    }else if(step==2){
        if(!layout){
            NSMutableArray *cells=[@[@1,@2,@3,@4,@5,@6,@7,@8,@9] mutableCopy];
            for(uint32_t i=9;i>1;i--)[cells exchangeObjectAtIndex:i-1 withObjectAtIndex:arc4random_uniform(i)];
            layout=[cells copy];expected=1;
        }
        for(int pos=0;pos<9;pos++){
            int n=layout[pos].intValue;
            GuideButton *b=[self button:n<expected?@"✓":[NSString stringWithFormat:@"%d",n]
                frame:NSMakeRect(132+(pos%3)*94,177+(pos/3)*62,88,55) style:2 action:@selector(tap:)];
            b.tag=n;b.enabled=n>=expected;
        }
        prompt=[self line:@"" frame:NSMakeRect(34,132,472,29) size:16 color:0x435c53 bold:NO];
        [self refreshGame];
        primary=gameDone?@"下一步":@"跳过小游戏";
    }else {
        [self line:goal.length?goal:@"只推进一件事就好。"
              frame:NSMakeRect(34,136,472,26) size:16 color:0x435c53 bold:NO];
        [self line:first.length?first:@"打开需要的材料，先做两分钟。"
              frame:NSMakeRect(34,185,472,34) size:21 color:0x176553 bold:YES];
        [self line:@"把手机放到够不到的地方，留下要用的窗口。"
              frame:NSMakeRect(34,246,476,26) size:16 color:0x30483f bold:NO];
        BOOL hasGoal=[GoalProfile goal:goal first:first]!=nil;
        [self titleOption];
        [self line:hasGoal?@"持续偏离约两分钟才静默提示，无需回应。":@"没有明确的目标关键词，本轮不做目标提醒。"
              frame:NSMakeRect(34,280,476,26) size:16 color:0x30483f bold:NO];
        [self line:[NSString stringWithFormat:@"本轮 %ld 分钟。仅在选择「桌面和摄像头」后启用相机。",(long)length]
              frame:NSMakeRect(34,359,478,26) size:13 color:0x54685e bold:NO];
        primary=@"开始 · 仅桌面";
    }
    [self button:step?@"上一步":@"取消" frame:NSMakeRect(22,408,83,44) style:0 action:@selector(back:)];
    if(step==3){
        [self button:@"开始 · 桌面和摄像头" frame:NSMakeRect(129,408,187,44) style:0 action:@selector(camera:)];
    }else{
        [self button:@"直接开始 · 仅桌面" frame:NSMakeRect(129,408,187,44) style:quick?1:0 action:@selector(skip:)];
    }
    [self button:primary frame:NSMakeRect(328,408,177,44) style:quick?0:1 action:@selector(next:)].tag=100;
}
-(void)refreshGame {
    prompt.stringValue=gameDone?@"点完了。准备好就进入下一步。":
        [NSString stringWithFormat:@"找一找 %ld。点错也没关系，随时可以跳过。",(long)expected];
}
-(void)tap:(NSButton*)b {
    if(step!=2||b.tag!=expected||gameDone)return;
    b.enabled=NO;b.title=@"✓";expected++;
    gameDone=expected==10;
    [self refreshGame];
    if(gameDone)[(NSButton*)[canvas viewWithTag:100] setTitle:@"下一步"];
}
-(void)suggest:(NSButton*)sender {entry.stringValue=sender.title;[window makeFirstResponder:entry];}
-(void)next:(id)sender {
    if(step==3){[self end:YES camera:NO];return;}
    [self remember];step++;[self render];
}
-(void)back:(id)sender {
    if(!step){[self cancel];return;}
    [self remember];step--;[self render];
}
-(void)skip:(id)sender {[self end:YES camera:NO];}
-(void)camera:(id)sender {if(step==3)[self end:YES camera:YES];}
-(void)cancel {[self end:NO camera:NO];}
-(void)windowWillClose:(NSNotification*)n {[self cancel];}
-(void)end:(BOOL)start camera:(BOOL)camera {
    if(finished)return;
    finished=YES;
    [self remember];
    GoalProfile *profile=start?[GoalProfile goal:goal first:first]:nil;
    goal=nil;first=nil;prompt=nil;
    [window orderOut:nil];
    for(NSView *v in [canvas.subviews copy])[v removeFromSuperview];
    window.delegate=nil;
    if(showing && NSApp.active)[NSApp hide:nil];
    NSInteger seconds=(NSInteger)(NSProcessInfo.processInfo.systemUptime-openedAt);
    GuideResult reply=complete;complete=nil;
    if(reply)reply(start,camera,start?@{@"prep":@(seconds),@"game":@(gameDone)}:nil,profile,start && useTitles);
}
-(void)prepareForSwitch {
    if(showing || finished || step!=0)return;
    switching=YES;
    [self render];
}
-(void)present {
    if(finished)return;
    showing=YES;
    if(NSApp.hidden)[NSApp unhideWithoutActivation];
    [NSApp activateIgnoringOtherApps:YES];
    [window makeKeyAndOrderFront:nil];
    if(entry)[window makeFirstResponder:entry];
}
+(void)test {
    __block int calls=0;
    Guide *early=[[Guide alloc] initWithMinutes:50 titles:NO completion:^(BOOL start,BOOL camera,NSDictionary *metrics,GoalProfile *profile,BOOL titles){
        NSCAssert(start && !camera && profile && !titles,@"early start carries the task");
        NSCAssert(assessActivity(profile,@"Safari",@"客户话术").match==Related,@"use first page");
        NSCAssert(metrics.count==2 && ![metrics.description containsString:@"话术"],@"no goal in analytics");
        calls++;
    }];
    [early prepareForSwitch];
    NSCAssert(early->step==0 && !early->entry.stringValue.length,@"switch starts with a blank goal");
    early->entry.stringValue=@"修改话术";
    [early skip:nil];NSCAssert(calls==1,@"early callback");
    calls=0;
    Guide *g=[[Guide alloc] initWithMinutes:50 titles:NO completion:^(BOOL start,BOOL camera,NSDictionary *data,GoalProfile *profile,BOOL titles){
        NSCAssert(start && !camera && profile && !titles && data.count==2 && [data[@"game"] boolValue],@"guide result");
        calls++;
    }];
    g->entry.stringValue=@"PRIVATE_GOAL";[g next:nil];g->entry.stringValue=@"PRIVATE_ACTION";
    [g next:nil];[g tap:(NSButton*)[g->canvas viewWithTag:9]];
    NSCAssert(g->expected==1 && !g->gameDone,@"wrong tap");
    for(int k=1;k<=9;k++)[g tap:(NSButton*)[g->canvas viewWithTag:k]];
    [g next:nil];
    NSCAssert(g->step==3 && g->gameDone && calls==0,@"no auto-start");
    [g back:nil];[g next:nil];[g next:nil];[g cancel];
    NSCAssert(calls==1&&!g->goal&&!g->first&&!g->entry,@"one start; drafts cleared");
    g=[[Guide alloc] initWithMinutes:50 titles:NO completion:^(BOOL start,BOOL cam,NSDictionary *data,GoalProfile *profile,BOOL titles){
        NSCAssert(!start && !cam && !data && !profile && !titles,@"cancel");calls++;
    }];
    [g cancel];
    g=[[Guide alloc] initWithMinutes:50 titles:NO completion:^(BOOL start,BOOL cam,NSDictionary *data,GoalProfile *profile,BOOL titles){
        NSCAssert(start && !cam && !profile && !titles && ![data[@"game"] boolValue],@"early start");calls++;
    }];
    [g skip:nil];NSCAssert(calls==3,@"callbacks");
    g=[[Guide alloc] initWithMinutes:15 titles:YES completion:^(BOOL start,BOOL cam,NSDictionary *data,GoalProfile *profile,BOOL titles){
        NSCAssert(start && cam && titles && ![data[@"game"] boolValue],@"explicit camera choice");calls++;
    }];
    [g camera:nil];NSCAssert(calls==3,@"no camera shortcut");
    [g next:nil];[g next:nil];[g next:nil];[g camera:nil];
    NSCAssert(calls==4,@"final step routes camera without opening it in tests");
    puts("PASS  guide, one round, wrong tap, skip, cancel, clear drafts");
}
@end
