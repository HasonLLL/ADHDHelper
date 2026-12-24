#import "Camera.h"
@implementation Detector
-(BOOL)start {
    AVCaptureDevice *device=[AVCaptureDevice defaultDeviceWithDeviceType:AVCaptureDeviceTypeBuiltInWideAngleCamera mediaType:AVMediaTypeVideo position:AVCaptureDevicePositionUnspecified];
    if(!device)return NO;
    AVCaptureDeviceInput *input=[AVCaptureDeviceInput deviceInputWithDevice:device error:NULL];
    AVCaptureSession *s=[AVCaptureSession new];
    if(!input||![s canAddInput:input])return NO;
    [s addInput:input];
    if([s canSetSessionPreset:AVCaptureSessionPreset640x480])s.sessionPreset=AVCaptureSessionPreset640x480;
    AVCaptureVideoDataOutput *out=[AVCaptureVideoDataOutput new];
    out.alwaysDiscardsLateVideoFrames=YES;
    if(![s canAddOutput:out])return NO;
    [out setSampleBufferDelegate:self queue:dispatch_queue_create("local.quietfocus.vision",DISPATCH_QUEUE_SERIAL)];
    [s addOutput:out];self.session=s;
    [s startRunning];return s.running;
}
-(void)stop {
    [self.session stopRunning];
    self.session=nil;
}
-(BOOL)takeHitWithSeat:(Seat *)seat {
    @synchronized(self) {
        BOOL current=self.completed>0 && NSProcessInfo.processInfo.systemUptime-self.completed<1.8;
        *seat=current?self.seat:UnknownSeat;
        BOOL result=current && self.match;
        self.match=NO;
        return result;
    }
}
-(BOOL)recent {
    @synchronized(self) {
        return self.session.running && self.completed>0 && NSProcessInfo.processInfo.systemUptime-self.completed<10;
    }
}
-(void)captureOutput:(AVCaptureOutput*)out didOutputSampleBuffer:(CMSampleBufferRef)buf fromConnection:(AVCaptureConnection*)connection {
    @autoreleasepool {
        double t=NSProcessInfo.processInfo.systemUptime;
        if(t-self.last<.88)return;
        self.last=t;
        VNClassifyImageRequest *objects=[VNClassifyImageRequest new];
        VNDetectHumanHandPoseRequest *hands=[VNDetectHumanHandPoseRequest new];
        hands.maximumHandCount=2;
        VNImageRequestHandler *vision=[[VNImageRequestHandler alloc] initWithCVPixelBuffer:CMSampleBufferGetImageBuffer(buf) options:@{}];
        NSMutableArray *requests=[@[objects,hands] mutableCopy];
        VNDetectFaceRectanglesRequest *faces=nil;
        VNDetectHumanRectanglesRequest *bodies=nil;
        if(self.measureSeat) {
            faces=[VNDetectFaceRectanglesRequest new];
            bodies=[VNDetectHumanRectanglesRequest new];
            [requests addObjectsFromArray:@[faces,bodies]];
        }
        if(![vision performRequests:requests error:NULL])return;
        BOOL phone=NO,hand=NO;
        for(VNClassificationObservation *item in objects.results) {
            if(item.confidence<.45)continue;
            NSString *name=[item.identifier.lowercaseString stringByReplacingOccurrencesOfString:@"_" withString:@""];
            if([@[@"phone",@"cellphone",@"cellularphone",@"smartphone",@"mobilephone",@"iphone",@"cellulartelephone"] containsObject:name])phone=YES;
        }
        for(VNHumanHandPoseObservation *h in hands.results) {
            VNRecognizedPoint *thumb=[h recognizedPointForJointName:VNHumanHandPoseObservationJointNameThumbTip error:NULL];
            VNRecognizedPoint *index=[h recognizedPointForJointName:VNHumanHandPoseObservationJointNameIndexTip error:NULL];
            if(thumb.confidence>.4 && index.confidence>.4)hand=YES;
        }
        Seat seat=UnknownSeat;
        if(self.measureSeat) {
            if(!faces.results.count && !bodies.results.count && !hands.results.count)seat=Empty;
            for(VNFaceObservation *face in faces.results)
                if(face.confidence>.6 && face.boundingBox.size.width>.08)seat=Present;
            for(VNDetectedObjectObservation *body in bodies.results)
                if(body.confidence>.65 && body.boundingBox.size.height>.3)seat=Present;
        }
        @synchronized(self) {self.completed=t;self.match=phone&&hand;self.seat=seat;}
    }
}
@end
