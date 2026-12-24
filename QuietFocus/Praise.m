#import "Praise.h"
#import <QuartzCore/QuartzCore.h>

@implementation Praise {
    NSPanel *panel;
    NSTextField *message,*symbol;
    BOOL reminder;
    NSTimer *dismiss;
}
-(void)configure {
    NSWindowStyleMask style = NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel;
    panel=[[NSPanel alloc] initWithContentRect:NSMakeRect(0,0,336,54)
                                    styleMask:style backing:NSBackingStoreBuffered defer:NO];
    panel.opaque=NO;
    panel.backgroundColor=NSColor.clearColor;
    panel.level=NSFloatingWindowLevel;
    panel.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces |
        NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorIgnoresCycle;
    panel.ignoresMouseEvents=YES;
    panel.hidesOnDeactivate=NO;
    panel.hasShadow=YES;
    panel.contentView.wantsLayer=YES;
    panel.contentView.layer.cornerRadius=16;
    symbol=[NSTextField labelWithString:@"✓"];
    symbol.font=[NSFont systemFontOfSize:21 weight:NSFontWeightMedium];
    symbol.frame=NSMakeRect(20,14,28,27);
    [panel.contentView addSubview:symbol];
    message=[NSTextField labelWithString:@""];
    message.frame=NSMakeRect(50,15,280,23);
    message.textColor=NSColor.whiteColor;
    message.font=[NSFont systemFontOfSize:16 weight:NSFontWeightMedium];
    [panel.contentView addSubview:message];
}
-(void)show:(NSString *)text reminder:(BOOL)isReminder {
    if(!panel)[self configure];
    if(!NSScreen.mainScreen)return;
    [dismiss invalidate];
    NSRect frame=NSScreen.mainScreen.visibleFrame;
    [panel setFrameOrigin:NSMakePoint(NSMaxX(frame)-panel.frame.size.width-20,NSMaxY(frame)-72)];
    reminder=isReminder;
    NSColor *bg=reminder?[NSColor colorWithSRGBRed:.54 green:.24 blue:.055 alpha:.96]:
                         [NSColor colorWithSRGBRed:.09 green:.23 blue:.21 alpha:.96];
    panel.contentView.layer.backgroundColor=bg.CGColor;
    symbol.stringValue=reminder?@"↩":@"✓";
    symbol.textColor=reminder?[NSColor colorWithSRGBRed:1 green:.85 blue:.60 alpha:1]:
                              [NSColor colorWithSRGBRed:.70 green:.92 blue:.75 alpha:1];
    message.stringValue=text;
    [panel orderFrontRegardless];
    dismiss=[NSTimer timerWithTimeInterval:(reminder?2.0:1.5) repeats:NO block:^(NSTimer *t){[self hide];}];
    [NSRunLoop.mainRunLoop addTimer:dismiss forMode:NSRunLoopCommonModes];
}
-(void)showMinutes:(NSInteger)minutes {
    [self show:[NSString stringWithFormat:@"刚才投入了 %ld 分钟，做得好。",(long)minutes] reminder:NO];
}
-(void)showGoalReminderAfterMinutes:(NSInteger)minutes {
    NSString *text=minutes?[NSString stringWithFormat:@"已投入 %ld 分钟，很棒！回到目标？",(long)minutes]:
                           @"刚才定下的那件事，还在推进吗？";
    [self show:text reminder:YES];
}
-(BOOL)reminding {return reminder && self.visible;}
-(BOOL)visible {return panel.isVisible;}
-(void)hide {
    [dismiss invalidate];
    dismiss=nil;
    [panel orderOut:nil];
}
@end
