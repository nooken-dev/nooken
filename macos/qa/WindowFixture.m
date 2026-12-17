#import <Cocoa/Cocoa.h>

// Standalone, disposable client. The test observes the title and color via
// ScreenCaptureKit. Only the test windows are touched.
@interface Probe : NSView
@property(nonatomic) BOOL clicked;
@property(nonatomic) BOOL typed;
@property(nonatomic) BOOL wheeled;
@property(nonatomic) BOOL panned;
@property(nonatomic) BOOL hovered;
@end
@implementation Probe
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)update {
    self.window.title = [NSString stringWithFormat:@"Puffin Bay Window Check%@%@%@%@",
        self.clicked ? @" · Clicked" : @"", self.typed ? @" · Typed" : @"",
        self.wheeled ? @" · Wheel" : @"", self.panned ? @" · Pan" : @""];
    self.needsDisplay = YES;
}
- (void)mouseDown:(NSEvent *)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    self.clicked = NSPointInRect(p, NSInsetRect(self.bounds, self.bounds.size.width*.25, self.bounds.size.height*.25));
    if (self.clicked) fprintf(stderr, "Click dispatch %.2f ms\n",
        1000 * (NSProcessInfo.processInfo.systemUptime - event.timestamp));
    [self update];
}
- (void)mouseMoved:(NSEvent *)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    self.hovered = NSPointInRect(p, NSInsetRect(self.bounds, self.bounds.size.width*.25, self.bounds.size.height*.25));
    if (self.hovered && !self.clicked && !NSApp.active)
        fprintf(stderr,"Background hover before click\n");
    self.needsDisplay = YES;
}
- (void)keyDown:(NSEvent *)event {
    if ([event.charactersIgnoringModifiers.lowercaseString isEqual:@"p"]) {
        self.typed = YES;
        fprintf(stderr, "Key dispatch %.2f ms\n", 1000 * (NSProcessInfo.processInfo.systemUptime - event.timestamp));
    }
    [self update];
}
- (void)scrollWheel:(NSEvent *)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    BOOL inside = NSPointInRect(p, NSInsetRect(self.bounds, self.bounds.size.width*.25, self.bounds.size.height*.25));
    fprintf(stderr,"Scroll at %.1f %.1f delta %.2f %.2f precise %d inside %d\n",
        p.x, p.y, event.scrollingDeltaX, event.scrollingDeltaY, event.hasPreciseScrollingDeltas, inside);
    if (!inside) return;
    if (event.scrollingDeltaY < 0 && !event.scrollingDeltaX) self.wheeled = YES;
    if (event.hasPreciseScrollingDeltas && event.scrollingDeltaX == -13 && event.scrollingDeltaY == 27) self.panned = YES;
    [self update];
}
- (void)drawRect:(NSRect)rect {
    [[NSColor colorWithSRGBRed:.04 green:self.hovered ? .48 : .24 blue:.25 alpha:1.] setFill];
    NSRectFill(self.bounds);
    NSString *message = self.clicked && self.typed ? @"Click and key received" : @"Mac window check";
    NSDictionary *font = @{ NSFontAttributeName:[NSFont boldSystemFontOfSize:26],
                            NSForegroundColorAttributeName:NSColor.whiteColor };
    NSSize text = [message sizeWithAttributes:font];
    [message drawAtPoint:NSMakePoint(NSMidX(self.bounds)-text.width/2, NSMidY(self.bounds)-text.height/2)
          withAttributes:font];
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(60,140,460,270)
            styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable | NSWindowStyleMaskClosable
            backing:NSBackingStoreBuffered defer:NO];
        w.title = @"Puffin Bay Window Check";
        w.releasedWhenClosed = NO;
        Probe *view = [[Probe alloc] initWithFrame:w.contentView.bounds];
        w.contentView = view;
        w.acceptsMouseMovedEvents = YES;
        [view addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
            options:NSTrackingMouseMoved | NSTrackingActiveAlways | NSTrackingInVisibleRect owner:view userInfo:nil]];
        [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskMouseMoved handler:^NSEvent *(NSEvent *event) {
            if (event.window == w && event.locationInWindow.x < 0 && view.clicked)
                fprintf(stderr,"Pointer left selected window\n");
            return event;
        }];
        if ([NSProcessInfo.processInfo.arguments containsObject:@"--pair"]) {
            NSWindow *second = [[NSWindow alloc] initWithContentRect:NSMakeRect(570,140,340,238)
                styleMask:w.styleMask backing:NSBackingStoreBuffered defer:NO];
            second.title = @"Puffin Bay Companion Check";
            second.releasedWhenClosed = NO;
            [second orderFront:nil];
            NSRect original = second.frame;
            __block BOOL moved = NO;
            [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowDidMoveNotification
                object:second queue:nil usingBlock:^(NSNotification *note) {
                    NSWindow *win = note.object;
                    if (moved && NSEqualRects(win.frame,original)) {
                        fprintf(stderr,"Companion returned to original frame\n");
                        moved = NO;
                    }
                    if ([win.screen.localizedName containsString:@"Puffin Bay"]) moved = YES;
                }];
        }
        [w makeFirstResponder:view];
        [w makeKeyAndOrderFront:nil];
        [NSApp activate];
        dispatch_async(dispatch_get_main_queue(), ^{ fprintf(stderr,"Window ready\n"); });
        [NSTimer scheduledTimerWithTimeInterval:120. repeats:NO block:^(NSTimer *timer){ [NSApp terminate:nil]; }];
        [NSApp run];
    }
    return 0;
}
