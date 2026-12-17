#import "VirtualDisplay.h"

// Private CoreGraphics classes have no public SDK header. Look them up
// dynamically so an incompatible OS can still run the native desktop.
@protocol PBDescriptor <NSObject>
@property(nonatomic,strong) dispatch_queue_t queue;
@property(nonatomic,strong) NSString *name;
@property(nonatomic) unsigned vendorID, productID, serialNum, serialNumber;
@property(nonatomic) unsigned maxPixelsWide, maxPixelsHigh;
@property(nonatomic) CGSize sizeInMillimeters;
@property(nonatomic) CGPoint whitePoint, redPrimary, greenPrimary, bluePrimary;
@end
@protocol PBMode <NSObject>
- (instancetype)initWithWidth:(unsigned)w height:(unsigned)h refreshRate:(double)rate;
@end
@protocol PBSettings <NSObject>
@property(nonatomic) unsigned hiDPI;
@property(nonatomic,copy) NSArray *modes;
@end
@protocol PBDisplay <NSObject>
- (instancetype)initWithDescriptor:(id)descriptor;
- (BOOL)applySettings:(id)settings;
@property(nonatomic,readonly) unsigned displayID;
@end

@implementation PBVirtualDisplay {
    id<PBDisplay> _display;
    BOOL _positioned;
    CGRect _lastFrame;
    CFTimeInterval _unchanged;
}

+ (instancetype)create {
    if (!NSThread.isMainThread) return nil;
    @try {
        id<PBDescriptor> spec = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
        id<PBSettings> settings = [NSClassFromString(@"CGVirtualDisplaySettings") new];
        Class modeClass = NSClassFromString(@"CGVirtualDisplayMode");
        Class displayClass = NSClassFromString(@"CGVirtualDisplay");
        if (!spec || !settings || !modeClass || !displayClass) return nil;
        unsigned width = 1440, height = 960;
        spec.queue = dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE,0);
        spec.name = @"Puffin Bay Apps";
        spec.vendorID = 0x5055;
        spec.productID = 0x4241;
        spec.serialNum = spec.serialNumber = 0x50424631;
        spec.maxPixelsWide = width*2;
        spec.maxPixelsHigh = height*2;
        spec.sizeInMillimeters = CGSizeMake(340,227);
        spec.redPrimary = CGPointMake(.64,.33);
        spec.greenPrimary = CGPointMake(.30,.60);
        spec.bluePrimary = CGPointMake(.15,.06);
        spec.whitePoint = CGPointMake(.3127,.329);
        id mode = [(id<PBMode>)[modeClass alloc] initWithWidth:width height:height refreshRate:60.];
        if (!mode) return nil;
        settings.hiDPI = 1;
        settings.modes = @[mode];
        CGDirectDisplayID main = CGMainDisplayID();
        PBVirtualDisplay *host = [self new];
        host->_display = [(id<PBDisplay>)[displayClass alloc] initWithDescriptor:spec];
        if (![host->_display applySettings:settings]) return nil;
        host->_identifier = host->_display.displayID;
        if (!host.identifier || host.identifier == main || CGMainDisplayID() != main) return nil;
        return host;
    } @catch (NSException *exception) {
        NSLog(@"Puffin Bay could not create the app display (%@)",exception.name);
        return nil;
    }
}

// The compositor can acknowledge applySettings before the new screen
// appears in the app's display list. Let AppKit process reconfiguration
// events between polls, then wait for both coordinate systems to agree.
- (CGRect)bounds {
    if (!_identifier || _identifier == CGMainDisplayID()) return CGRectZero;
    CGDirectDisplayID ids[32];
    uint32_t count = 0;
    if (CGGetActiveDisplayList(32,ids,&count) != kCGErrorSuccess) return CGRectZero;
    for (unsigned i=0;i<count;i++) {
        if (ids[i] != _identifier) continue;
        CGRect frame = CGDisplayBounds(_identifier);
        if (!CGRectIntersectsRect(frame,CGDisplayBounds(CGMainDisplayID()))) return frame;
    }
    return CGRectZero;
}

- (CGRect)workArea {
    CGRect frame = self.bounds;
    if (CGRectIsEmpty(frame)) return CGRectZero;
    for (NSScreen *screen in NSScreen.screens) {
        if ([screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue] != _identifier) continue;
        CGRect visible = screen.visibleFrame;
        visible.origin.y = NSMaxY(NSScreen.screens.firstObject.frame)-NSMaxY(visible);
        if (CGRectContainsRect(frame,visible)) return CGRectInset(visible,8,8);
    }
    return CGRectZero;
}

- (BOOL)ready {
    CGRect frame = self.workArea;
    if (CGRectIsEmpty(frame)) return NO;
    if (!_positioned) {
        _positioned = YES;
        // With a single host screen, connect the temporary screen at its
        // corner to avoid losing the pointer across an entire edge.
        CGRect laptop = CGDisplayBounds(CGMainDisplayID());
        if (NSScreen.screens.count == 2 && CGRectGetMinY(self.bounds) < CGRectGetMaxY(laptop)-2) {
            CGDisplayConfigRef config = NULL;
            if (CGBeginDisplayConfiguration(&config) == kCGErrorSuccess) {
                if (CGConfigureDisplayOrigin(config,self.identifier,
                        (int)CGRectGetMaxX(laptop),(int)CGRectGetMaxY(laptop)-2) == kCGErrorSuccess)
                    CGCompleteDisplayConfiguration(config,kCGConfigureForSession);
                else CGCancelDisplayConfiguration(config);
            }
        }
    }
    if (!CGRectEqualToRect(_lastFrame,frame)) {
        _lastFrame = frame;
        _unchanged = CACurrentMediaTime();
    }
    return CACurrentMediaTime()-_unchanged > .16;
}
@end
