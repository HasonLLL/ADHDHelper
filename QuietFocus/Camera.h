#import <AVFoundation/AVFoundation.h>
#import <Vision/Vision.h>
#include "Focus.h"
@interface Detector : NSObject <AVCaptureVideoDataOutputSampleBufferDelegate>
@property(nonatomic,strong) AVCaptureSession *session;
@property(nonatomic) double last;
@property(nonatomic) double completed;
@property(nonatomic) BOOL match;
@property(nonatomic) Seat seat;
@property(nonatomic) BOOL measureSeat;
-(BOOL)start;
-(void)stop;
-(BOOL)takeHitWithSeat:(Seat *)seat;
-(BOOL)recent;
@end
