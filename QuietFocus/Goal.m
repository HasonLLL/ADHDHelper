#import "Goal.h"

static enum Topic classify(NSString *name,NSString *title) {
    for(NSString *s in @[@"短视频",@"抖音",@"快手",@"YouTube Shorts",@"TikTok"])
        if([name isEqualToString:s]||[title hasSuffix:[@" - " stringByAppendingString:s]]||[title isEqual:s])return ShortVideo;
    for(NSString *s in @[@"七猫小说",@"番茄小说",@"番茄免费小说",@"起点中文网",@"笔趣阁",@"小说阅读网"])
        if([name isEqualToString:s]||[title hasSuffix:s]||[title hasSuffix:[s stringByAppendingString:@" - 首页"]])return Fiction;
    return Other;
}

static NSString *normalized(NSString *s) {
    return [[s precomposedStringWithCompatibilityMapping] lowercaseString];
}
static BOOL mentions(NSString *s,NSArray<NSString *> *words) {
    for(NSString *w in words)if([s containsString:w])return YES;
    return NO;
}
static NSSet *terms(NSString *s) {
    NSMutableSet *words=[NSMutableSet set];
    [s enumerateSubstringsInRange:NSMakeRange(0,s.length) options:NSStringEnumerationByWords
        usingBlock:^(NSString *word,NSRange r,NSRange whole,BOOL *stop) {
            if(word.length>=2)[words addObject:word];
        }];
    // Some Chinese product names are segmented into single characters.
    for(NSString *term in @[@"抖音",@"快手",@"短视频",@"话术"])
        if([s containsString:term])[words addObject:term];
    NSDictionary *aliases=@{
        @"short-video":@[@"抖音",@"快手",@"短视频",@"tiktok",@"douyin",@"shorts"],
        @"fiction":@[@"小说",@"起点中文网",@"笔趣阁",@"网文",@"fiction",@"novel"],
        @"shopping":@[@"采购",@"淘宝",@"购物",@"京东",@"下单",@"买东西",@"电商",@"购物车",@"shopping"],
        @"slides":@[@"幻灯片",@"演示文稿",@"ppt",@"keynote",@"powerpoint",@"slides",@"pitch deck"],
        @"spreadsheet":@[@"表格",@"excel",@"spreadsheet"],
        @"report":@[@"报告",@"汇报",@"report"],
        @"proposal":@[@"方案",@"提案",@"proposal"]
    };
    for(NSString *key in aliases)if(mentions(s,aliases[key]))[words addObject:key];
    static NSSet *common;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        common=[NSSet setWithArray:[@"开始 打开 修改 编写 写下 第一 一条 一些 这次 先做 找到 改好 一处 完成 做好 继续 进行 整理 了解 查找 准备 处理 工作 研究 分析 文档 新建 未命名 资料 文件 页面 草稿 初稿 项目 内容 任务 方案 报告 计划 设计 相关 我想 需要 the an for and to my in of on with safari chrome browser edge firefox 浏览器 飞书 飞书文档 腾讯文档 金山文档 浏览 标签页 write open new project review document draft research work task" componentsSeparatedByString:@" "]];
    });
    [words minusSet:common];
    return words;
}
// Only compare project names that carry an explicit project marker.
// A second editor, another file, or a missing keyword is not a conflict.
static NSSet *projects(NSString *text) {
    static NSRegularExpression *pattern;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        NSString *expression=@"(?:项目|\\bproject\\b)\\s*[:#]?\\s*([a-z0-9][a-z0-9_]{0,31})(?![a-z0-9_])"
            @"|(?:项目\\s*[:#]\\s*)([\\p{Han}]{2,8})(?!\\p{Han})"
            @"|(?:^|[\\s【\\[《「(])(?:完成|修改|推进|整理|跟进|撰写|编写|准备|更新|写|做)?([\\p{Han}]{2,6}|[a-z0-9_]{1,32})项目(?!\\s*[:#]?\\s*[a-z0-9])";
        pattern=[NSRegularExpression regularExpressionWithPattern:expression options:0 error:NULL];
    });
    NSMutableSet *ids=[NSMutableSet set];
    for(NSTextCheckingResult *m in [pattern matchesInString:text options:0 range:NSMakeRange(0,text.length)]){
        for(NSUInteger i=1;i<m.numberOfRanges;i++){
            NSRange r=[m rangeAtIndex:i];
            if(r.location==NSNotFound)continue;
            NSString *name=[text substringWithRange:r];
            if(![@[@"当前",@"这个",@"所有",@"我的",@"新建",@"其他",@"全部",@"管理",@"完成",@"修改",@"整理",
                   @"工作",@"plan",@"management",@"overview",@"settings",@"files",@"board",@"dashboard"] containsObject:name])
                [ids addObject:name];
        }
    }
    return ids;
}
@interface GoalProfile ()
@property(nonatomic,copy) NSSet *projects;
@property(nonatomic,copy) NSSet *keywords;
@end
// Omit common "don't watch ..." clauses from the positive goal vocabulary.
static NSString *taskText(NSString *text) {
    NSString *pattern=@"(?:不要|不去|别|避免|不再|禁止|不)(?:再|去)?(?:刷|看|玩|逛|打开)[^，。！？,;；\\n]*";
    return [text stringByReplacingOccurrencesOfString:pattern withString:@" " options:NSRegularExpressionSearch
        range:NSMakeRange(0,text.length)];
}
@implementation GoalProfile
+(instancetype)goal:(NSString *)goal first:(NSString *)first {
    goal=taskText(goal);first=taskText(first);
    if(![goal stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length)return nil;
    GoalProfile *p=[self new];
    NSString *context=normalized([NSString stringWithFormat:@"%@\n%@",goal,first]);
    p.keywords=terms(context);
    p.projects=projects(context);
    return p.keywords.count||p.projects.count?p:nil;
}
@end
Activity assessActivity(GoalProfile *goal, NSString *app, NSString *title) {
    enum Topic topic=classify(app,title);
    if(!goal)return (Activity){topic,Unclear};
    if([title isEqual:@"抖音 - 记录美好生活"] || [title isEqual:@"快手 - 拥抱每一种生活"] ||
       [title isEqual:@"Shorts - YouTube"])topic=ShortVideo;
    NSString *context=normalized([NSString stringWithFormat:@"%@ %@",app,title]);
    // A search or a work reference can be useful even on a leisure platform.
    BOOL supporting=mentions(context,@[@"搜索",@"研究",@"调研",@"教程",@"关键词",@"案例",@"竞品",@"分析",@"教学",
                          @"投放",@"后台",@"创作中心",@"帮助文档",@"参考",@"research",@"tutorial",@"search",@"对比",@"比较",@"compare"]);
    if(goal.projects.count) {
        NSSet *other=projects(normalized(title));
        if([goal.projects intersectsSet:other])return (Activity){Other,Related};
        if(other.count==1 && !supporting) {
            for(NSString *name in goal.projects)
                if(name.length>=2 && [context containsString:name])return (Activity){Other,Unclear};
            return (Activity){topic,OffGoal};
        }
    }
    if([goal.keywords intersectsSet:terms(context)])return (Activity){Other,Related};
    if(supporting)return (Activity){Other,Unclear};
    BOOL checkout=mentions(context,@[@"购物车",@"提交订单",@"确认订单"]) &&
                  mentions(context,@[@"淘宝",@"天猫",@"京东",@"拼多多"]);
    return (Activity){topic,topic!=Other||checkout?OffGoal:Unclear};
}

BOOL observeGoal(Alignment *a,GoalMatch match,BOOL available,BOOL input,double dt) {
    GoalWindow *w=&a->window;
    a->cooldown=MAX(0,a->cooldown-MAX(0,dt));
    if(!available || dt<=0 || dt>1.8){
        *w=(GoalWindow){0};
        a->unclear+=MAX(0,dt);
        return NO;
    }
    if(match!=w->lastInput)w->lastInput=Unclear;
    if(input){w->lastInput=match;w->idle=0;}
    else w->idle++;
    if(w->lastInput!=match || w->idle>=30)match=Unclear;
    if(match==Related)a->related+=dt;
    else if(match==OffGoal)a->offGoal+=dt;
    else a->unclear+=dt;

    // Unknown samples stay in the denominator, never in the off-goal count.
    w->hits-=w->recent[w->position];
    w->recent[w->position]=match==OffGoal;
    w->hits+=w->recent[w->position];
    w->position=(w->position+1)%120;
    if(w->count<120)w->count++;
    w->streak=match==OffGoal?w->streak+1:0;
    w->returned=match==Related?w->returned+1:0;
    if(w->returned>=30)a->notified=NO;
    if(w->count<120 || w->hits<96 || w->streak<20 || w->idle>=8 ||
       a->notified || a->cooldown>0)return NO;
    a->cooldown=300;
    a->notified=YES;
    a->reminders++;
    return YES;
}
