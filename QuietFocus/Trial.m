#import "Trial.h"

NSString *const GoalReminderEvent=@"目标提醒 · 可能偏离本轮任务";

NSDictionary *trialData(NSDictionary *guide, TrialTiming timing, BOOL measured,
                        NSInteger plannedMinutes, double actualSeconds, const Alignment *alignment) {
    // Whitelist the only fields allowed across the guide/history boundary.
    NSMutableDictionary *row=[@{
        @"guided":@(guide!=nil),
        @"prep":@(MAX(0,[guide[@"prep"] integerValue])),
        @"game":@([guide[@"game"] boolValue]),
        @"planned":@(plannedMinutes),
        @"duration":@(MAX(0,(NSInteger)actualSeconds))
    } mutableCopy];
    if(measured) {
        row[@"first"]=@(timing.firstInput<0?-1:(NSInteger)ceil(timing.firstInput));
        row[@"longest"]=@((NSInteger)timing.longest);
    }
    if(alignment)row[@"alignment"]=@{
        @"related":@(lround(alignment->related)),@"off":@(lround(alignment->offGoal)),
        @"unknown":@(lround(alignment->unclear)),@"reminders":@(alignment->reminders)
    };
    return row;
}

static NSString *elapsedText(NSInteger seconds) {
    if(seconds<60)return [NSString stringWithFormat:@"%ld 秒",(long)seconds];
    return [NSString stringWithFormat:@"%ld 分 %02ld 秒",(long)(seconds/60),(long)(seconds%60)];
}
NSArray<NSString *> *alignmentSummary(NSDictionary *stats) {
    if(!stats)return @[];
    return @[[NSString stringWithFormat:@"目标线索  ·  相关 %@，疑似偏离 %@",
              elapsedText([stats[@"related"] integerValue]),elapsedText([stats[@"off"] integerValue])],
             [NSString stringWithFormat:@"不确定 %@  ·  提醒 %@ 次",
              elapsedText([stats[@"unknown"] integerValue]),stats[@"reminders"]]];
}
static NSInteger median(NSArray *times) {
    NSArray *s=[times sortedArrayUsingSelector:@selector(compare:)];
    return ([s[(s.count-1)/2] integerValue]+[s[s.count/2] integerValue])/2;
}
NSArray<NSString *> *trialSummary(NSArray *history) {
    NSMutableArray *lines=[NSMutableArray new];
    NSMutableArray *lag[2]={ [NSMutableArray new],[NSMutableArray new] };
    NSMutableArray *prep=[NSMutableArray new];
    NSMutableArray *work[2]={ [NSMutableArray new],[NSMutableArray new] };
    int count[2]={0},eligible[2]={0},achieved[2]={0},fast[2]={0},games=0,unmeasured=0;
    int distracted=0,thinking=0,mistakes=0,rest=0;
    NSMutableDictionary *totals=[NSMutableDictionary new];
    for(NSDictionary *session in history) {
        NSDictionary *t=session[@"trial"];
        if(!t)continue;
        if(t[@"alignment"]){
            for(NSDictionary *event in session[@"events"]){
                if(![event[@"kind"] isEqual:GoalReminderEvent])continue;
                NSString *label=event[@"label"];
                if([label isEqual:@"确实分心"])distracted++;
                if([label isEqual:@"正在思考"]||[label isEqual:@"工作或研究"])thinking++;
                if([label isEqual:@"识别有误"])mistakes++;
                if([label isEqual:@"主动休息"])rest++;
            }
            for(NSString *key in @[@"related",@"off",@"unknown",@"reminders"])
                totals[key]=@([totals[key] integerValue]+[t[@"alignment"][key] integerValue]);
        }
        int g=[t[@"guided"] boolValue]?1:0;
        if(g){[prep addObject:t[@"prep"]];games+=[t[@"game"] boolValue];}
        if(!t[@"first"]){unmeasured++;continue;}
        count[g]++;
        NSInteger first=[t[@"first"] integerValue];
        if(first>=0){
            NSInteger total=first+[t[@"prep"] integerValue];
            [lag[g] addObject:@(total)];
            if(total<=300)fast[g]++;
        }
        if([t[@"planned"] integerValue]>=30) {
            eligible[g]++;
            [work[g] addObject:t[@"longest"]];
            achieved[g]+=[t[@"longest"] integerValue]>=1800;
        }
    }
    if(!count[0]&&!count[1]&&!unmeasured)
        return @[@"还没有试用记录。结束一轮后再来看看。"];
    if(totals.count)[lines addObjectsFromArray:alignmentSummary(totals)];
    if(distracted+thinking+mistakes+rest){
        [lines addObject:[NSString stringWithFormat:@"本人标注  ·  确实分心 %d 次，思考或工作 %d 次",distracted,thinking]];
        [lines addObject:[NSString stringWithFormat:@"  主动休息 %d 次，识别有误 %d 次",rest,mistakes]];
    }
    if(prep.count)[lines addObject:[NSString stringWithFormat:@"引导用时中位数 %@  ·  完成小游戏 %d 次",
                                  elapsedText(median(prep)),games]];
    for(int g=1;g>=0;g--){
        NSString *name=g?@"先引导":@"直接开始";
        if(!count[g]){[lines addObject:[name stringByAppendingString:@"  ·  暂无可比较记录"]];continue;}
        [lines addObject:[NSString stringWithFormat:@"%@  ·  %d 次，5 分钟内动手 %d 次",name,count[g],fast[g]]];
        if(lag[g].count)[lines addObject:[NSString stringWithFormat:@"  从准备到动手的中位数 %@（%lu 次）",
                                         elapsedText(median(lag[g])),(unsigned long)lag[g].count]];
        if(eligible[g]){
            [lines addObject:[NSString stringWithFormat:@"  单次最长投入的中位数 %@",elapsedText(median(work[g]))]];
            [lines addObject:[NSString stringWithFormat:@"  连续投入满 30 分钟  %d / %d 次",achieved[g],eligible[g]]];
        }
    }
    if(unmeasured)[lines addObject:[NSString stringWithFormat:@"关闭鼓励的 %d 次没有估算投入时间",unmeasured]];
    if(lag[0].count>=3 && lag[1].count>=3) {
        NSInteger diff=median(lag[1])-median(lag[0]);
        [lines addObject:diff==0?@"两种方式的动手时间中位数相同":
         [NSString stringWithFormat:@"这批记录中，先引导通常%@ %@ 动手",
          diff>0?@"晚":@"早",elapsedText(labs(diff))]];
    }else [lines addObject:@"两种方式各有 3 次动手记录后再比较"];
    [lines addObject:@"动手按工作应用首次操作估算，含引导时间"];
    [lines addObject:@"达标只比较计划至少 30 分钟的记录"];
    return lines;
}
void testTrials(void) {
    TrialTiming t={.firstInput=-1};
    trackTrial(&t,3,0,NO);trackTrial(&t,7,1,YES);trackTrial(&t,55,40,YES);
    trackTrial(&t,79,5,YES);
    NSCAssert(t.firstInput==7 && t.longest==40,@"first/longest");
    NSDictionary *guide=@{@"prep":@130,@"game":@YES,@"secret":@"NEVER_STORE"};
    NSDictionary *row=trialData(guide,t,YES,25,100,NULL);
    NSCAssert(row.count==7 && ![row.description containsString:@"NEVER_STORE"],@"allowlist");
    NSCAssert(!trialData(nil,t,NO,50,200,NULL)[@"first"],@"opt-out");
    NSArray *history=@[@{},@{@"trial":row},@{@"trial":trialData(nil,t,YES,50,100,NULL)}];
    NSString *summary=[trialSummary(history) componentsJoinedByString:@" "];
    NSCAssert([summary containsString:@"2 分 17 秒"]&&[summary containsString:@"7 秒"],@"end to end time");
    NSMutableArray *all=[NSMutableArray new];
    for(int i=0;i<3;i++)[all addObjectsFromArray:history];
    NSCAssert([[trialSummary(all) componentsJoinedByString:@" "] containsString:@"晚 2 分 10 秒"],@"comparison");
    t=(TrialTiming){.firstInput=-1};
    NSCAssert([trialData(nil,t,YES,50,50,NULL)[@"first"] intValue]==-1,@"missing input is not zero");
    Alignment a={.related=90,.offGoal=120,.unclear=480,.reminders=1};
    NSDictionary *matched=trialData(guide,t,NO,15,690,&a);
    NSString *totals=[trialSummary(@[@{@"trial":matched},@{@"trial":row}]) componentsJoinedByString:@" "];
    NSCAssert([totals containsString:@"相关 1 分 30 秒"] && [totals containsString:@"偏离 2 分"] &&
              [totals containsString:@"不确定 8 分"] && [totals containsString:@"提醒 1 次"],@"include unmeasured rounds");
    NSCAssert(!row[@"alignment"] && [matched[@"alignment"] count]==4,@"only aggregate matching data");
    NSArray *reviewed=@[@{@"kind":GoalReminderEvent,@"label":@"正在思考"},
                         @{@"kind":GoalReminderEvent,@"label":@"确实分心"},
                         @{@"kind":@"小说相关页面 ≥ 90 秒",@"label":@"确实分心"}];
    NSDictionary *another=trialData(guide,t,NO,15,690,&a);
    NSString *feedback=[trialSummary(@[@{@"trial":matched,@"events":@[reviewed[0]]},
                                      @{@"trial":another,@"events":@[reviewed[1],reviewed[2]]}]) componentsJoinedByString:@" "];
    NSCAssert([feedback containsString:@"确实分心 1 次"] && [feedback containsString:@"思考或工作 1 次"],
              @"only count explicit labels on goal reminders");
    puts("PASS  trial privacy, first action, longest stretch, prep cost, local comparison");
}
