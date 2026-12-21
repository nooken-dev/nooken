// Measure just this process's own window. No screen or input grants needed.
#import "../../platform/macos/Window.h"
extern bool pb_copy(void *, uint8_t *, size_t, size_t, size_t);

@interface Patch : NSView
@property BOOL bright;
@end
@implementation Patch
- (void)drawRect:(NSRect)dirty {
    [(self.bright ? NSColor.whiteColor : NSColor.blackColor) setFill];
    NSRectFill(dirty);
}
@end

static PBFeed *feed;
static NSWindow *window;
static int samples;
static CFTimeInterval changed;
static bool pending;
static int64_t prior;
static double ms(void) { return CACurrentMediaTime() * 1000; }

int main(int argc, char **argv) {
    @autoreleasepool {
        BOOL full = argc > 1 && !strcmp(argv[1], "--full");
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        window = [[NSWindow alloc] initWithContentRect:NSMakeRect(30,90,840,540)
            styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        window.title = @"Puffin Bay capture timing";
        Patch *view = [[Patch alloc] initWithFrame:window.contentView.bounds];
        window.contentView = view;
        [window orderFront:nil];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC/3),dispatch_get_main_queue(),^{
            [SCShareableContent getCurrentProcessShareableContentWithCompletionHandler:^(SCShareableContent *data,NSError *err) {
                dispatch_async(dispatch_get_main_queue(),^{
                    for (SCWindow *w in data.windows) if (w.windowID == window.windowNumber) {
                        feed = [PBFeed new];
                        feed.target = [PBWindow new];
                        feed.target.source = w;
                        feed.target.app = NSRunningApplication.currentApplication;
                        [feed start];
                        break;
                    }
                });
            }];
        });
        [NSTimer scheduledTimerWithTimeInterval:.091 repeats:YES block:^(NSTimer *t) {
            if (!feed.delivered || pending) return;
            changed = ms();
            pending = true;
            view.bright = !view.bright;
            [view setNeedsDisplayInRect:NSMakeRect(350,190,140,135)];
        }];
        [NSTimer scheduledTimerWithTimeInterval:1./60 repeats:YES block:^(NSTimer *t) {
            int64_t info[6] = {0};
            CVPixelBufferRef frame = [feed takeFrame:info since:full ? 0 : prior];
            if (!frame) return;
            prior = info[2];
            size_t n = info[0]*info[5]*4;
            double start = ms();
            uint8_t *bytes = calloc(n,1);
            bool ok = pb_copy(frame,bytes,n,info[4],info[5]);
            double end = ms();
            int64_t row = info[1]/2 - info[4];
            if (ok && pending && row >= 0 && row < info[5] && (bytes[(row*info[0]+info[0]/2)*4]>128) == view.bright) {
                printf("%d %lld %lld %.3f %.3f %.3f %zu\n",++samples,info[0],info[1],
                    end-changed, info[3]*.001, end-start,n);
                pending = false;
            }
            free(bytes);
            if (samples == 48) { [feed stop]; exit(0); }
        }];
        [NSTimer scheduledTimerWithTimeInterval:10 repeats:NO block:^(NSTimer *t) { [feed stop]; exit(1); }];
        [NSApp run];
        [feed stop];
    }
    return samples == 48 ? 0 : 1;
}
