#import "Window.h"
#import <Accelerate/Accelerate.h>

@implementation PBFeed {
    CVPixelBufferRef _latest;
    CFTimeInterval _produced;
    uint64_t _received;
    CGSize _outputSize;
    dispatch_queue_t _queue;
    NSUInteger _callbacks;
    NSInteger _frameStatus;
    OSType _format;
    NSUInteger _queries;
}

- (SCStreamConfiguration *)configuration {
    // Match the stream aspect to the source in points. Bound upload size on
    // Retina/4K displays. ScreenCaptureKit only sends changes to the texture.
    _pointSize = self.target.source.frame.size;
    CGFloat scale = MIN(2., MIN(1920. / MAX(1., _pointSize.width), 1280. / MAX(1., _pointSize.height)));
    _outputSize = CGSizeMake(MAX(2., round(_pointSize.width * scale)), MAX(2., round(_pointSize.height * scale)));
    SCStreamConfiguration *cfg = [SCStreamConfiguration new];
    cfg.width = _outputSize.width;
    cfg.height = _outputSize.height;
    cfg.scalesToFit = YES;
    cfg.ignoreShadowsSingleWindow = YES;
    cfg.showsCursor = NO;
    cfg.capturesAudio = NO;
    cfg.pixelFormat = kCVPixelFormatType_32BGRA;
    cfg.colorSpaceName = kCGColorSpaceSRGB;
    cfg.queueDepth = 3;
    cfg.minimumFrameInterval = CMTimeMake(1, 60);
    return cfg;
}

- (void)start {
    _keys = [NSMutableSet set];
    SCContentFilter *filter = [[SCContentFilter alloc] initWithDesktopIndependentWindow:self.target.source];
    _stream = [[SCStream alloc] initWithFilter:filter configuration:[self configuration] delegate:self];
    _pixels = _outputSize;
    _queue = dispatch_queue_create("local.puffinbay.frames", DISPATCH_QUEUE_SERIAL);
    NSError *error = nil;
    if (![_stream addStreamOutput:self type:SCStreamOutputTypeScreen sampleHandlerQueue:_queue error:&error]) {
        self.failure = error.localizedDescription ?: @"Cannot open this window stream.";
        return;
    }
    __weak PBFeed *weak = self;
    [_stream startCaptureWithCompletionHandler:^(NSError *error) {
        if (error) dispatch_async(dispatch_get_main_queue(), ^{ weak.failure = error.localizedDescription; });
    }];
}

- (void)updateSize {
    if (CGSizeEqualToSize(self.target.source.frame.size, self.pointSize) || !self.stream) return;
    __weak PBFeed *weak = self;
    [self.stream updateConfiguration:[self configuration] completionHandler:^(NSError *error) {
        if (error) dispatch_async(dispatch_get_main_queue(), ^{ weak.failure = error.localizedDescription; });
    }];
}

- (void)stream:(SCStream *)stream didStopWithError:(NSError *)error {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (stream == self.stream) self.failure = error.localizedDescription;
    });
}

- (void)stream:(SCStream *)stream didOutputSampleBuffer:(CMSampleBufferRef)sample ofType:(SCStreamOutputType)type {
    if (type != SCStreamOutputTypeScreen || !CMSampleBufferIsValid(sample)) return;
    NSArray *data = (__bridge NSArray *)CMSampleBufferGetSampleAttachmentsArray(sample, false);
    NSNumber *status = [data.firstObject objectForKey:SCStreamFrameInfoStatus];
    CVPixelBufferRef image = CMSampleBufferGetImageBuffer(sample);
    @synchronized(self) {
        _callbacks++;
        _frameStatus = status ? status.integerValue : -1;
        if (image) _format = CVPixelBufferGetPixelFormatType(image);
    }
    if (!status || status.integerValue != SCFrameStatusComplete) return;
    if (!image || CVPixelBufferGetPixelFormatType(image) != kCVPixelFormatType_32BGRA ||
        CVPixelBufferGetWidth(image) > 4096 || CVPixelBufferGetHeight(image) > 4096) return;
    @synchronized(self) {
        if (_latest) CVPixelBufferRelease(_latest);
        _latest = CVPixelBufferRetain(image);
        _received++;
        _produced = CACurrentMediaTime();
    }
}

- (CVPixelBufferRef)takeFrame:(int64_t *)info {
    @synchronized(self) {
        _queries++;
        CVPixelBufferRef image = _latest;
        if (!image) return NULL;
        _latest = NULL;
        info[0] = CVPixelBufferGetWidth(image);
        info[1] = CVPixelBufferGetHeight(image);
        info[2] = _received;
        info[3] = (CACurrentMediaTime() - _produced) * 1e6;
        _pixels = CGSizeMake(info[0], info[1]);
        _delivered++;
        return image;
    }
}

- (NSDictionary *)snapshot:(NSNumber *)slot {
    NSString *state = self.closed ? @"closed" : self.failure ? @"error" : self.paused ? @"minimized" :
                      self.delivered ? @"live" : @"starting";
    NSMutableDictionary *d = [self.target.descriptionForPicker mutableCopy];
    @synchronized(self) {
        d[@"capture"] = @{@"callbacks":@(_callbacks),@"received":@(_received),@"status":@(_frameStatus),
            @"format":@(_format),@"queries":@(_queries),@"delivered":@(_delivered)};
    }
    [d addEntriesFromDictionary:@{@"id":slot, @"width":@((int)_pixels.width), @"height":@((int)_pixels.height),
        @"state":state, @"frames":@(_delivered), @"resizable":@(_resizable),
        @"path":@"ScreenCaptureKit"}];
    // feeds.bind_window treats the presence of "error" as a failed bind.
    if (self.failure) d[@"error"] = self.failure;
    return d;
}

- (void)stop {
    [self releaseInput];
    [self.stream stopCaptureWithCompletionHandler:nil];
    self.stream = nil;
}

- (void)dealloc {
    if (_latest) CVPixelBufferRelease(_latest);
}
@end

void *pb_acquire(void *session, int64_t slot, int64_t *info) {
    PBFeed *feed = ((__bridge PBSession *)session).feeds[@(slot)];
    if (!feed || feed.paused || feed.closed || feed.failure) return NULL;
    return [feed takeFrame:info];
}

bool pb_copy(void *frame, uint8_t *out, size_t len) {
    CVPixelBufferRef image = frame;
    size_t w = CVPixelBufferGetWidth(image), h = CVPixelBufferGetHeight(image);
    bool ok = false;
    if (w * h * 4 == len && CVPixelBufferLockBaseAddress(image, kCVPixelBufferLock_ReadOnly) == kCVReturnSuccess) {
        vImage_Buffer src = {CVPixelBufferGetBaseAddress(image), h, w, CVPixelBufferGetBytesPerRow(image)};
        vImage_Buffer dst = {out, h, w, w * 4};
        const uint8_t rgba[] = {2, 1, 0, 3};
        ok = vImagePermuteChannels_ARGB8888(&src, &dst, rgba, kvImageNoFlags) == kvImageNoError;
        CVPixelBufferUnlockBaseAddress(image, kCVPixelBufferLock_ReadOnly);
    }
    CVPixelBufferRelease(image);
    return ok;
}
