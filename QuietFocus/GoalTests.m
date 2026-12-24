#import "Goal.h"
#include <assert.h>

int main(void) {
    @autoreleasepool {
        GoalProfile *goal=[GoalProfile goal:@"研究抖音投放" first:@"分析 NorthernWind 的案例"];
        Activity research=assessActivity(goal,@"Safari",@"素材 - 抖音");
        assert(research.match==Related && research.topic==Other);
        puts("PASS  research on the named platform");

        assert(assessActivity(goal,@"Safari",@"NORTHERNWIND 2026").match==Related);
        GoalProfile *writing=[GoalProfile goal:@"修改客户话术" first:@"打开文档，找到一条资料"];
        assert(assessActivity(writing,@"Safari",@"沟通话术 - 知乎").match==Related);
        assert(assessActivity(writing,@"Word",@"文档").match==Unclear);
        assert(assessActivity(writing,@"Safari",@"").match==Unclear);
        assert(assessActivity(writing,@"ChatGPT",@"如何研究抖音投放").match==Unclear);
        assert(![GoalProfile goal:@"  " first:@"写下第一句"]);
        assert(![GoalProfile goal:@"做一些工作" first:@"打开文档"]);
        assert(assessActivity(nil,@"抖音",@"").match==Unclear);
        puts("PASS  first action, Chinese keywords, empty goal and generic titles");

        assert(assessActivity(writing,@"抖音",@"").match==OffGoal);
        assert(assessActivity(writing,@"Safari",@"第 17 章 - 番茄小说").match==OffGoal);
        assert(assessActivity(writing,@"Safari",@"客户话术 - 抖音").match==Related);
        assert(assessActivity(writing,@"Safari",@"竞品分析 - 抖音").match==Unclear);
        assert(assessActivity(writing,@"Safari",@"购物车 - 淘宝网").match==OffGoal);
        assert(assessActivity(writing,@"Safari",@"淘宝网").match==Unclear);
        assert(assessActivity([GoalProfile goal:@"写报告" first:@""],@"TikTok",@"").match==OffGoal);
        assert(assessActivity([GoalProfile goal:@"短视频营销" first:@""],@"TikTok",@"").match==Related);
        assert(assessActivity([GoalProfile goal:@"小说创作" first:@""],@"Safari",@"第3章 - 起点中文网").topic==Other);
        assert(assessActivity([GoalProfile goal:@"编写采购清单" first:@""],@"Safari",@"购物车 - 淘宝网").match!=OffGoal);
        assert(assessActivity([GoalProfile goal:@"prepare slides" first:@""],@"Keynote",@"pitch deck").match==Related);
        puts("PASS  clear distractions, work references, aliases, and related research");

        GoalProfile *alpha=[GoalProfile goal:@"修改项目 A 的方案" first:@"看项目 C 的预算"];
        assert(assessActivity(alpha,@"Word",@"项目 B 方案").match==OffGoal);
        assert(assessActivity(alpha,@"Word",@"项目 C 预算").match==Related);
        assert(assessActivity(alpha,@"Word",@"项目 B 参考案例").match==Unclear);
        assert(assessActivity(alpha,@"Word",@"项目 B 与项目 A 对比").match!=OffGoal);
        assert(assessActivity(alpha,@"Word",@"项目管理").match==Unclear);
        GoalProfile *atlas=[GoalProfile goal:@"Project Atlas" first:@""];
        assert(assessActivity(atlas,@"Code",@"Project Apollo - Code").match==OffGoal);
        assert(assessActivity(atlas,@"Code",@"Atlas - Code").match==Related);
        assert(assessActivity(atlas,@"Code",@"Apollo - Code").match==Unclear);
        GoalProfile *star=[GoalProfile goal:@"完成北极星项目提案" first:@""];
        assert(assessActivity(star,@"Pages",@"青山项目提案").match==OffGoal);
        assert(assessActivity(star,@"Pages",@"北极星项目提案").match==Related);
        puts("PASS  explicit projects, multiple allowed names and uncertain comparisons");

        Alignment a={0};
        for(int t=0;t<119;t++)assert(!observeGoal(&a,OffGoal,YES,t%5==0,1));
        assert(observeGoal(&a,OffGoal,YES,YES,1));
        for(int t=0;t<600;t++)assert(!observeGoal(&a,OffGoal,YES,YES,1));
        assert(a.reminders==1 && a.offGoal==720);
        puts("PASS  two minutes of sustained unrelated activity, one reminder");

        a=(Alignment){0};
        for(int t=0;t<300;t++)assert(!observeGoal(&a,OffGoal,YES,t==0,1));
        assert(a.offGoal<=30 && a.unclear>=270);
        for(int t=0;t<150;t++)assert(!observeGoal(&a,OffGoal,NO,YES,1));
        for(int t=0;t<150;t++)assert(!observeGoal(&a,Unclear,YES,YES,1));
        assert(!observeGoal(&a,OffGoal,YES,YES,1));
        assert(a.reminders==0);
        puts("PASS  inactivity, missing seat, no evidence and one click stay quiet");

        for(int good=23;good<=25;good++){
            a=(Alignment){0};
            for(int t=0;t<119;t++)assert(!observeGoal(&a,t<good?Related:OffGoal,YES,YES,1));
            assert(observeGoal(&a,OffGoal,YES,YES,1)==(good<=24));
        }
        a=(Alignment){0};
        for(int t=0;t<119;t++)assert(!observeGoal(&a,OffGoal,YES,YES,1));
        assert(!observeGoal(&a,Related,YES,YES,1));
        for(int t=0;t<19;t++)assert(!observeGoal(&a,OffGoal,YES,YES,1));
        assert(observeGoal(&a,OffGoal,YES,YES,1));
        puts("PASS  80% rolling threshold, currently off task and stable for 20 seconds");

        for(int t=0;t<29;t++)assert(!observeGoal(&a,Related,YES,YES,1));
        for(int t=0;t<400;t++)assert(!observeGoal(&a,OffGoal,YES,YES,1));
        for(int t=0;t<30;t++)assert(!observeGoal(&a,Related,YES,YES,1));
        for(int t=0;t<95;t++)assert(!observeGoal(&a,OffGoal,YES,YES,1));
        assert(observeGoal(&a,OffGoal,YES,YES,1));
        for(int t=0;t<30;t++)assert(!observeGoal(&a,Related,YES,YES,1));
        for(int t=0;t<269;t++)assert(!observeGoal(&a,OffGoal,YES,YES,1));
        assert(observeGoal(&a,OffGoal,YES,YES,1));
        assert(a.reminders==3);
        a=(Alignment){0};
        for(int t=0;t<119;t++)assert(!observeGoal(&a,OffGoal,YES,YES,1));
        assert(!observeGoal(&a,OffGoal,YES,YES,3));
        for(int t=0;t<119;t++)assert(!observeGoal(&a,OffGoal,YES,YES,1));
        assert(!observeGoal(&a,OffGoal,NO,YES,1));
        assert(!observeGoal(&a,OffGoal,YES,YES,1));
        puts("PASS  30-second recovery, five-minute cooldown, clock gaps, absence and session reset");

        GoalProfile *natural=[GoalProfile goal:@"完成项目 A 的方案" first:@"打开飞书文档"];
        assert(assessActivity(natural,@"飞书",@"项目 B 方案 - 飞书文档").match==OffGoal);
        assert(assessActivity(natural,@"飞书",@"项目 A 方案 - 飞书文档").match==Related);
        assert(assessActivity(natural,@"Safari",@"项目 B 文档参考").match!=OffGoal);
        assert(assessActivity(natural,@"Safari",@"项目 B - 搜索结果").match!=OffGoal);
        assert(assessActivity(natural,@"Safari",@"未命名 - 飞书文档").match==Unclear);
        puts("PASS  natural project phrasing and document editor suffixes");

        GoalProfile *avoid=[GoalProfile goal:@"写客户方案，不要刷抖音" first:@"先别看小说，先写话术"];
        assert(assessActivity(avoid,@"抖音",@"").match==OffGoal);
        assert(assessActivity(avoid,@"Safari",@"章节 - 番茄小说").match==OffGoal);
        assert(assessActivity(avoid,@"Safari",@"客户沟通话术").match==Related);
        assert(assessActivity(avoid,@"Safari",@"抖音 - 记录美好生活").match==OffGoal);
        assert(assessActivity(avoid,@"Safari",@"Shorts - YouTube").match==OffGoal);
        assert(assessActivity(avoid,@"Safari",@"抖音 - 竞品研究").match==Unclear);
        assert(assessActivity([GoalProfile goal:@"研究短视频" first:@""],@"Safari",@"Shorts - YouTube").match==Related);
        puts("PASS  common explicit exclusions and platform home pages");
    }
}
