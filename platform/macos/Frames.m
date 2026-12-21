#import "Window.h"
#import <Accelerate/Accelerate.h>

@implementation PBFeed {
    CVPixelBufferRef _latest;
    CVPixelBufferRef _retry;
    NSMutableData *_comparison;
    CGSize _comparisonSize;
    NSRange _change;
    NSUInteger _patches;
    uint64_t _bytes;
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
    _pointSize = self.inputFrame.size;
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
    if (!self.movedToDisplay) _inputFrame = self.target.source.frame;
    SCContentFilter *filter = [[SCContentFilter alloc] initWithDesktopIndependentWindow:self.target.source];
    _stream = [[SCStream alloc] initWithFilter:filter configuration:[self configuration] delegate:self];
    _pixels = _outputSize;
    _queue = dispatch_queue_create("local.puffinbay.frames",
        dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0));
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
    // A shareable-content query started before a resize can finish after it.
    if (_resizeBusy || CACurrentMediaTime() - _resizedAt < .3) return;
    [self applyFrame:self.target.source.frame];
}

- (void)applyFrame:(CGRect)frame {
    self.inputFrame = frame;
    if (CGSizeEqualToSize(frame.size, self.pointSize) || !self.stream) return;
    __weak PBFeed *weak = self;
    [self.stream updateConfiguration:[self configuration] completionHandler:^(NSError *error) {
        if (error) dispatch_async(dispatch_get_main_queue(), ^{ weak.failure = error.localizedDescription; });
    }];
}

// Some window streams mark the entire surface dirty even for a blinking
// caret. Compare rows on the serial capture queue, outside the UI lock.
// The reference is private memory, never a borrowed WindowServer surface.
- (NSRange)changedRows:(CVPixelBufferRef)image {
    size_t w = CVPixelBufferGetWidth(image), h = CVPixelBufferGetHeight(image);
    size_t stride = CVPixelBufferGetBytesPerRow(image), row = w * 4;
    NSRange all = NSMakeRange(0,h);
    if (CVPixelBufferLockBaseAddress(image,kCVPixelBufferLock_ReadOnly) != kCVReturnSuccess) {
        _comparison = nil;
        return all;
    }
    const uint8_t *src = CVPixelBufferGetBaseAddress(image);
    CGSize size = CGSizeMake(w,h);
    size_t first = 0, end = h;
    if (!_comparison || !CGSizeEqualToSize(size,_comparisonSize)) {
        _comparison = [NSMutableData dataWithLength:row*h];
        _comparisonSize = size;
    } else {
        const uint8_t *prior = _comparison.bytes;
        while (first < h && !memcmp(prior+row*first,src+stride*first,row)) first++;
        while (end > first && !memcmp(prior+row*(end-1),src+stride*(end-1),row)) end--;
    }
    uint8_t *dst = _comparison.mutableBytes;
    if (stride == row) memcpy(dst+row*first,src+stride*first,row*(end-first));
    else for (size_t y=first;y<end;++y) memcpy(dst+row*y,src+stride*y,row);
    CVPixelBufferUnlockBaseAddress(image,kCVPixelBufferLock_ReadOnly);
    return NSMakeRange(first,end-first);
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
    CFTimeInterval now = CACurrentMediaTime();
    NSRange change = [self changedRows:image];
    if (!change.length) return;
    @synchronized(self) {
        if (_latest) CVPixelBufferRelease(_latest);
        _latest = CVPixelBufferRetain(image);
        _received++;
        _produced = now;
        _change = change;
    }
}

- (CVPixelBufferRef)takeFrame:(int64_t *)info since:(int64_t)previous {
    @synchronized(self) {
        _queries++;
        CVPixelBufferRef image = _latest;
        // A rejected GPU patch is immediately retried with previous=0.
        if (!image && !previous && _retry) {
            image = _retry;
            _retry = NULL;
        }
        if (_retry) { CVPixelBufferRelease(_retry); _retry = NULL; }
        if (!image) return NULL;
        _latest = NULL;
        info[0] = CVPixelBufferGetWidth(image);
        info[1] = CVPixelBufferGetHeight(image);
        info[2] = _received;
        info[3] = (CACurrentMediaTime() - _produced) * 1e6;
        info[4] = 0;
        info[5] = info[1];
        // A skipped frame, reconnect, or size change always needs a full copy.
        if (previous > 0 && (uint64_t)previous == _received-1 && _change.length < (size_t)info[1]*3/4) {
            info[4] = _change.location;
            info[5] = _change.length;
            _retry = CVPixelBufferRetain(image);
            _patches++;
        }
        _bytes += info[0]*info[5]*4;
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
            @"format":@(_format),@"queries":@(_queries),@"delivered":@(_delivered),
            @"patches":@(_patches),@"bytes":@(_bytes)};
    }
    [d addEntriesFromDictionary:@{@"id":slot, @"width":@((int)_pixels.width), @"height":@((int)_pixels.height),
        @"state":state, @"frames":@(_delivered), @"resizable":@(_resizable),
        @"path":@"ScreenCaptureKit", @"inside":@(self.movedToDisplay),
        @"app_display":@(self.appDisplay.identifier),
        @"on_app_display":@(self.movedToDisplay && CGRectContainsRect(self.appDisplay.bounds,self.target.source.frame))}];
    // feeds.bind_window treats the presence of "error" as a failed bind.
    if (self.failure) d[@"error"] = self.failure;
    return d;
}

- (void)stop {
    [self releaseInput];
    [self.stream stopCaptureWithCompletionHandler:nil];
    self.stream = nil;
    [self returnToMac];
}

- (void)dealloc {
    if (_latest) CVPixelBufferRelease(_latest);
    if (_retry) CVPixelBufferRelease(_retry);
}
@end

void *pb_acquire(void *session, int64_t slot, int64_t *info, int64_t previous) {
    PBFeed *feed = ((__bridge PBSession *)session).feeds[@(slot)];
    if (!feed || feed.paused || feed.closed || feed.failure) return NULL;
    return [feed takeFrame:info since:previous];
}

bool pb_copy(void *frame, uint8_t *out, size_t len, size_t y, size_t rows) {
    CVPixelBufferRef image = frame;
    size_t w = CVPixelBufferGetWidth(image), h = CVPixelBufferGetHeight(image);
    bool ok = false;
    if (y < h && rows && rows <= h-y && w*rows*4 == len &&
        CVPixelBufferLockBaseAddress(image, kCVPixelBufferLock_ReadOnly) == kCVReturnSuccess) {
        size_t stride = CVPixelBufferGetBytesPerRow(image);
        vImage_Buffer src = {(uint8_t *)CVPixelBufferGetBaseAddress(image) + y*stride, rows, w, stride};
        vImage_Buffer dst = {out, rows, w, w * 4};
        const uint8_t rgba[] = {2, 1, 0, 3};
        ok = vImagePermuteChannels_ARGB8888(&src, &dst, rgba, kvImageNoFlags) == kvImageNoError;
        CVPixelBufferUnlockBaseAddress(image, kCVPixelBufferLock_ReadOnly);
    }
    CVPixelBufferRelease(image);
    return ok;
}
