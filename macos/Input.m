#import "Window.h"
#import <dlfcn.h>

// Match a public AX window by process, bounds and (when needed) title.
// Never use a private WindowServer API or guess between overlapping windows.
static id attribute(AXUIElementRef item, CFStringRef name) {
    CFTypeRef result = NULL;
    if (AXUIElementCopyAttributeValue(item, name, &result) != kAXErrorSuccess) return nil;
    return CFBridgingRelease(result);
}

static BOOL geometry(AXUIElementRef element, CGRect *frame) {
    id pos = attribute(element, kAXPositionAttribute);
    id size = attribute(element, kAXSizeAttribute);
    return pos && size && AXValueGetValue((__bridge AXValueRef)pos, kAXValueCGPointType, &frame->origin) &&
           AXValueGetValue((__bridge AXValueRef)size, kAXValueCGSizeType, &frame->size);
}

@implementation PBWindow (Accessibility)
- (AXUIElementRef)copyElement {
    return [self copyElementForFrame:self.source.frame];
}
- (AXUIElementRef)copyElementForFrame:(CGRect)expected {
    if (!self.valid || !AXIsProcessTrusted()) return NULL;
    AXUIElementRef app = AXUIElementCreateApplication(self.app.processIdentifier);
    AXUIElementSetMessagingTimeout(app, .12);
    NSArray *windows = attribute(app, kAXWindowsAttribute);
    CFRelease(app);
    NSMutableArray *same = [NSMutableArray array], *named = [NSMutableArray array];
    for (id window in windows) {
        AXUIElementRef candidate = (__bridge AXUIElementRef)window;
        CGRect f = CGRectZero;
        if (!geometry(candidate, &f)) continue;
        if (fabs(f.origin.x-expected.origin.x) > 3 || fabs(f.origin.y-expected.origin.y) > 3 ||
            fabs(f.size.width-expected.size.width) > 3 || fabs(f.size.height-expected.size.height) > 3) continue;
        [same addObject:window];
        if (self.source.title.length && [attribute(candidate, kAXTitleAttribute) isEqual:self.source.title])
            [named addObject:window];
    }
    id match = same.count == 1 ? same.firstObject : named.count == 1 ? named.firstObject : nil;
    return match ? (AXUIElementRef)CFRetain((__bridge CFTypeRef)match) : NULL;
}
@end

// The shared viewport reports Windows virtual-key numbers. Values are the
// corresponding macOS virtual keys for non-text shortcuts and navigation.
static int virtualKey(int key) {
    static const int alpha[] = {0,11,8,2,14,3,5,4,34,38,40,37,46,45,31,35,12,15,1,17,32,9,13,7,16,6};
    static const int digits[] = {29,18,19,20,21,23,22,26,28,25};
    static const int numpad[] = {82,83,84,85,86,87,88,89,91,92};
    static const int function[] = {122,120,99,118,96,97,98,100,101,109,103,111,105,107,113,106,64,79,80,90};
    if (key >= 'A' && key <= 'Z') return alpha[key-'A'];
    if (key >= '0' && key <= '9') return digits[key-'0'];
    if (key >= 96 && key <= 105) return numpad[key-96];
    if (key >= 112 && key <= 131) return function[key-112];
    switch (key) {
        case 8:return 51; case 9:return 48; case 13:return 36; case 16:return 56;
        case 17:return 59; case 18:return 58; case 20:return 57; case 27:return 53;
        case 32:return 49; case 33:return 116; case 34:return 121; case 35:return 119;
        case 36:return 115; case 37:return 123; case 38:return 126; case 39:return 124;
        case 40:return 125; case 45:return 114; case 46:return 117; case 91:return 55;
        case 106:return 67; case 107:return 69; case 109:return 78; case 110:return 65;
        case 111:return 75; case 186:return 41; case 187:return 24; case 188:return 43;
        case 189:return 27; case 190:return 47; case 191:return 44; case 192:return 50;
        case 219:return 33; case 220:return 42; case 221:return 30; case 222:return 39;
        default:return -1;
    }
}

static bool deliver(PBFeed *feed, CGEventRef event, CGEventFlags flags) {
    if (!event) return false;
    BOOL ok = feed.target.valid && !feed.closed;
    if (ok) {
        CGEventSetFlags(event, flags);
        CGEventPostToPid(feed.target.app.processIdentifier, event);
    }
    CFRelease(event);
    return ok;
}

// Process-targeted events do not pass through WindowServer hit testing.
// AppKit needs a second point, measured downwards from the window's top
// left. Quartz otherwise delivers (-1, -1) even with a correct screen point.
// This SPI is optional. Never fall back to a system-wide event or cursor warp.
typedef void (*SetWindowLocation)(CGEventRef, CGPoint);
static SetWindowLocation windowLocationSetter(void) {
    static SetWindowLocation setter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        setter = (SetWindowLocation)dlsym(RTLD_DEFAULT, "CGEventSetWindowLocation");
    });
    return setter;
}

static bool postPointer(PBFeed *f, CGEventRef event, CGPoint p, CGEventFlags flags) {
    if (!event) return false;
    SetWindowLocation setLocation = windowLocationSetter();
    if (!setLocation || !f.target.valid) {
        CFRelease(event);
        return false;
    }
    CGEventSetIntegerValueField(event, kCGMouseEventWindowUnderMousePointer, f.target.source.windowID);
    CGEventSetIntegerValueField(event, kCGMouseEventWindowUnderMousePointerThatCanHandleThisEvent, f.target.source.windowID);
    CGPoint origin = f.inputFrame.origin;
    setLocation(event, CGPointMake(p.x - origin.x, p.y - origin.y));
    f.lastPoint = p;
    return deliver(f, event, flags);
}

static bool scroll(PBFeed *f, CGPoint p, int dx, int dy, CGEventFlags flags) {
    // Godot's pan direction is the inverse of AppKit's scrolling deltas.
    // Submit both axes at once, including the momentum events from Godot.
    if ((!dx && !dy) || dx == INT_MIN || dy == INT_MIN) return false;
    CGEventRef event = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitPixel, 2, -dy, -dx);
    if (!event) return false;
    CGEventSetLocation(event, p);
    // Wheel events have no NSEvent constructor taking a window.
    const CGEventField windowNumber = (CGEventField)51;
    CGEventSetIntegerValueField(event, windowNumber, f.target.source.windowID);
    return postPointer(f, event, p, flags);
}

static bool mouse(PBFeed *f, int code, CGPoint p, int mask) {
    if (!windowLocationSetter() || !f.target.valid) return false;
    if (!code && !f.held) {
        f.hovering = YES;
        PBChrome *browser = f.target.chrome;
        if (browser.pid) {
            CGPoint origin = f.inputFrame.origin;
            int modifiers = (mask&4 ? 8 : 0) | (mask&8 ? 2 : 0);
            [browser move:CGPointMake(p.x-origin.x,p.y-origin.y) frame:f.inputFrame modifiers:modifiers];
            f.lastPoint = p;
            return true;
        }
    }
    CGEventRef event;
    CGEventFlags flags = (mask&4 ? kCGEventFlagMaskShift : 0) | (mask&8 ? kCGEventFlagMaskControl : 0);
    if (code >= 4 && code <= 7) {
        return scroll(f, p, code == 6 ? -32 : code == 7 ? 32 : 0,
                      code == 4 ? -32 : code == 5 ? 32 : 0, flags);
    } else {
        int button = abs(code) % 10;
        if (button > 3) return false;
        int held = f.held;
        if (!button) button = held & 1 ? 1 : held & 2 ? 2 : held & 4 ? 3 : 0;
        CGEventType type = kCGEventMouseMoved;
        if (button == 1) type = code > 0 ? kCGEventLeftMouseDown : code < 0 ? kCGEventLeftMouseUp : kCGEventLeftMouseDragged;
        if (button == 2) type = code > 0 ? kCGEventRightMouseDown : code < 0 ? kCGEventRightMouseUp : kCGEventRightMouseDragged;
        if (button == 3) type = code > 0 ? kCGEventOtherMouseDown : code < 0 ? kCGEventOtherMouseUp : kCGEventOtherMouseDragged;
        // A Quartz event posted directly to a process has no AppKit window
        // number. Supply the selected WindowServer number at creation time.
        // The foreign window isn't in NSApp.windows, so set the global
        // Quartz point explicitly after bridging the AppKit event.
        NSPoint location = NSMakePoint(p.x, NSMaxY(NSScreen.screens.firstObject.frame) - p.y);
        NSEvent *mouse = [NSEvent mouseEventWithType:(NSEventType)type location:location
            modifierFlags:(NSEventModifierFlags)flags timestamp:NSProcessInfo.processInfo.systemUptime
            windowNumber:f.target.source.windowID context:nil eventNumber:0
            clickCount:code >= 11 ? 2 : code ? 1 : 0 pressure:code > 0 || held ? 1 : 0];
        if (!mouse.CGEvent) return false;
        event = CGEventCreateCopy(mouse.CGEvent);
        if (!event) return false;
        CGEventSetLocation(event,p);
        CGEventSetIntegerValueField(event,kCGMouseEventButtonNumber,button ? button-1 : 0);
        if (code) {
            CGEventSetIntegerValueField(event, kCGMouseEventClickState, code >= 11 ? 2 : 1);
            if (code > 0) f.held |= 1 << (button-1);
            else f.held &= ~(1 << (button-1));
        }
    }
    return postPointer(f, event, p, flags);
}

static BOOL moveWindow(AXUIElementRef window, CGPoint point) {
    AXValueRef value = AXValueCreate(kAXValueCGPointType,&point);
    AXError result = AXUIElementSetAttributeValue(window,kAXPositionAttribute,value);
    CFRelease(value);
    return result == kAXErrorSuccess;
}

@implementation PBFeed (Input)
// Match the original SCWindow *before* changing display configuration.
// Keep the exact AX element, since its title and bounds can change and a
// second window of this application may have the same title.
- (NSString *)moveToDisplay:(PBVirtualDisplay *)display {
    if (!AXIsProcessTrusted()) return @"Choose Allow control to put windows inside the game.";
    id item = CFBridgingRelease([self.target copyElement]);
    if (!item) return @"Cannot identify this window. Bring it forward on the Mac and retry.";
    AXUIElementRef window = (__bridge AXUIElementRef)item;
    AXUIElementSetMessagingTimeout(window,.35);
    CGRect frame = CGRectZero;
    Boolean movable = false;
    if (!geometry(window,&frame) || CGRectIsEmpty(frame) ||
        AXUIElementIsAttributeSettable(window,kAXPositionAttribute,&movable) != kAXErrorSuccess ||
        !movable || [attribute(window,CFSTR("AXFullScreen")) boolValue])
        return @"Use a movable Mac window outside its own full-screen Space.";
    CGRect area = display.workArea;
    if (!display || CGRectIsEmpty(area)) return @"Virtual display unavailable. Choose Mac desktop instead.";
    CGRect initial = frame;
    if (CGRectIntersectsRect(frame,display.bounds)) {
        // A new window opened by an app already on our display has no
        // previous laptop position. Give it a reachable return position.
        CGRect main = CGDisplayBounds(CGMainDisplayID());
        initial.origin = CGPointMake(main.origin.x+36,main.origin.y+52);
    }
    self.returnFrame = initial;
    self.appWindow = item;
    self.appDisplay = display;
    self.movedToDisplay = YES;
    CGSize fitted = CGSizeMake(MIN(area.size.width,frame.size.width),MIN(area.size.height,frame.size.height));
    if (!CGSizeEqualToSize(fitted,frame.size)) {
        AXValueRef value = AXValueCreate(kAXValueCGSizeType,&fitted);
        AXUIElementSetAttributeValue(window,kAXSizeAttribute,value);
        CFRelease(value);
    }
    // Keep the top-left corner fixed while the in-game bottom edge grows.
    moveWindow(window,area.origin);
    CGRect moved = CGRectZero;
    if (!geometry(window,&moved) || !CGRectContainsRect(display.bounds,moved)) {
        [self returnToMac];
        return @"This window did not move to the app display. Select another window or use Mac desktop.";
    }
    self.inputFrame = moved;
    self.resizedAt = CACurrentMediaTime();
    return nil;
}

- (void)returnToMac {
    if (!self.movedToDisplay) return;
    self.movedToDisplay = NO;
    AXUIElementRef window = (__bridge AXUIElementRef)self.appWindow;
    CGRect current = CGRectZero;
    if (self.target.valid && window && geometry(window,&current) &&
            (CGRectIsEmpty(self.appDisplay.bounds) || CGRectIntersectsRect(self.appDisplay.bounds,current))) {
        CGRect frame = self.returnFrame;
        if (!CGSizeEqualToSize(current.size,frame.size)) {
            AXValueRef size = AXValueCreate(kAXValueCGSizeType,&frame.size);
            AXUIElementSetAttributeValue(window,kAXSizeAttribute,size);
            CFRelease(size);
        }
        moveWindow(window,frame.origin);
    }
    self.appWindow = nil;
    self.appDisplay = nil;
}

- (BOOL)selectWindow {
    // A resized texture can arrive before the next shareable-window list.
    // Use the geometry reported by AX for this exact stream during that gap.
    AXUIElementRef element = self.appWindow ?
        (AXUIElementRef)CFRetain((__bridge CFTypeRef)self.appWindow) : [self.target copyElementForFrame:self.inputFrame];
    if (!element) return NO;
    Boolean allowed = false;
    AXUIElementIsAttributeSettable(element, kAXSizeAttribute, &allowed);
    self.resizable = allowed;
    if (![attribute(element, kAXMainAttribute) boolValue])
        AXUIElementSetAttributeValue(element, kAXMainAttribute, kCFBooleanTrue);
    // Background applications may report a focused window without a main
    // window. Only accept the exact window matched above in either case.
    BOOL selected = [attribute(element, kAXMainAttribute) boolValue];
    if (!selected) {
        AXUIElementRef app = AXUIElementCreateApplication(self.target.app.processIdentifier);
        AXUIElementSetMessagingTimeout(app,.12);
        id focused = attribute(app,kAXFocusedWindowAttribute);
        selected = focused && CFEqual(element,(__bridge CFTypeRef)focused);
        CFRelease(app);
    }
    if (selected && allowed) {
        AXUIElementSetMessagingTimeout(element,.12);
        self.resizeElement = (__bridge id)element;
    }
    CFRelease(element);
    return selected;
}

- (void)leavePointer {
    if (!self.hovering || self.held) return;
    self.hovering = NO;
    if (self.target.chrome) { [self.target.chrome leave]; return; }
    if (!self.target.valid || self.closed || !NSApp.active) return;
    // AppKit runs the destination window's tracking logic using this local
    // coordinate. Never warp the actual pointer or send a button transition.
    CGPoint outside = CGPointMake(self.inputFrame.origin.x-2, self.inputFrame.origin.y-2);
    mouse(self, 0, outside, 0);
    self.hovering = NO;
}

- (void)releaseInput {
    for (NSNumber *key in self.keys)
        deliver(self, CGEventCreateKeyboardEvent(NULL, key.unsignedShortValue, false), 0);
    [self.keys removeAllObjects];
    for (int i=0; i<3; ++i) if (self.held & (1 << i)) mouse(self, -1-i, self.lastPoint, 0);
    self.held = 0;
    [self leavePointer];
}

- (void)flushResize {
    if (self.resizeBusy || CGSizeEqualToSize(self.pendingSize,CGSizeZero) || !self.stream) return;
    CGSize size = self.pendingSize;
    self.pendingSize = CGSizeZero;
    self.resizeBusy = YES;
    id element = self.resizeElement;
    __weak PBFeed *weak = self;
    // An AX setter waits for the other app to handle it. Keep one request
    // in flight per window and skip superseded drag positions.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        AXUIElementRef window = (__bridge AXUIElementRef)element;
        CGSize requested = size;
        AXValueRef value = AXValueCreate(kAXValueCGSizeType, &requested);
        AXError result = AXUIElementSetAttributeValue(window,kAXSizeAttribute,value);
        CFRelease(value);
        CGRect frame = CGRectZero;
        BOOL ok = result == kAXErrorSuccess && geometry(window,&frame) && !CGRectIsEmpty(frame);
        dispatch_async(dispatch_get_main_queue(), ^{
            PBFeed *feed = weak;
            if (!feed || !feed.stream || feed.closed) return;
            feed.resizeBusy = NO;
            if (ok) {
                feed.resizedAt = CACurrentMediaTime();
                [feed applyFrame:frame];
            } else if (result == kAXErrorInvalidUIElement) {
                feed.resizeElement = nil;
                feed.resizable = NO;
                feed.pendingSize = CGSizeZero;
            }
            [feed flushResize];
        });
    });
}

- (BOOL)resizeTo:(CGSize)pixels {
    if (!self.resizeElement || !self.resizable || !self.stream) return NO;
    // Window dimensions are in points, even while the last Retina frame
    // has a different size or has hit the stream's upload limit.
    self.pendingSize = CGSizeMake(MAX(100.,round(pixels.width*.5)),MAX(80.,round(pixels.height*.5)));
    if (self.appDisplay) {
        CGRect area = self.appDisplay.workArea;
        if (CGRectIsEmpty(area)) return NO;
        self.pendingSize = CGSizeMake(MIN(self.pendingSize.width,area.size.width),
                                      MIN(self.pendingSize.height,area.size.height));
    }
    [self flushResize];
    return YES;
}
@end

static CGPoint pointerLocation(PBFeed *f, int x, int y) {
    CGRect bounds = f.inputFrame;
    return CGPointMake(bounds.origin.x + (MIN(f.pixels.width-1, MAX(0,x))+.5) * bounds.size.width/f.pixels.width,
                       bounds.origin.y + (MIN(f.pixels.height-1, MAX(0,y))+.5) * bounds.size.height/f.pixels.height);
}

bool pb_pointer(void *session, int64_t slot, int code, int x, int y, int buttons) {
    PBFeed *f = [(__bridge PBSession *)session keyboardTarget:slot];
    if (!f || !f.delivered || !f.pixels.width || !f.pixels.height) return false;
    return mouse(f, code, pointerLocation(f,x,y), buttons);
}

bool pb_scroll(void *session, int64_t slot, int x, int y, int dx, int dy, int mods) {
    PBFeed *f = [(__bridge PBSession *)session keyboardTarget:slot];
    if (!f || !f.delivered || !f.pixels.width || !f.pixels.height) return false;
    CGEventFlags flags = (mods&1 ? kCGEventFlagMaskShift : 0) | (mods&2 ? kCGEventFlagMaskControl : 0) |
                         (mods&4 ? kCGEventFlagMaskAlternate : 0) | (mods&8 ? kCGEventFlagMaskCommand : 0);
    return scroll(f, pointerLocation(f,x,y), dx, dy, flags);
}

static bool keyEvent(PBFeed *f, int key, bool down, int mods, bool echo, const UniChar *text, int count) {
    if (!f || (key < 0 && !count)) return false;
    CGKeyCode vk = MAX(0, key);
    CGEventRef event = CGEventCreateKeyboardEvent(NULL, vk, down);
    if (!event) return false;
    CGEventFlags flags = (mods&1 ? kCGEventFlagMaskShift : 0) | (mods&2 ? kCGEventFlagMaskControl : 0) |
                         (mods&4 ? kCGEventFlagMaskAlternate : 0) | (mods&8 ? kCGEventFlagMaskCommand : 0);
    if (echo) CGEventSetIntegerValueField(event, kCGKeyboardEventAutorepeat, 1);
    if (count && !(mods & (2|8))) CGEventKeyboardSetUnicodeString(event, count, text);
    if (down) [f.keys addObject:@(vk)];
    else [f.keys removeObject:@(vk)];
    return deliver(f, event, flags);
}

bool pb_key(void *session, int64_t slot, int key, int unicode, bool down, int mods, bool echo) {
    PBFeed *f = [(__bridge PBSession *)session keyboardTarget:slot];
    UniChar text[2];
    int count = 0;
    if (unicode >= 32 && unicode <= 0x10ffff && !(unicode >= 0xd800 && unicode <= 0xdfff)) {
        if (unicode <= 0xffff) text[count++] = unicode;
        else {
            text[count++] = 0xd800 + ((unicode-0x10000) >> 10);
            text[count++] = 0xdc00 + (unicode & 1023);
        }
    }
    return keyEvent(f, virtualKey(key), down, mods, echo, text, count);
}

bool pb_text(void *session, int64_t slot, const char *value) {
    PBFeed *f = [(__bridge PBSession *)session keyboardTarget:slot];
    NSString *s = @(value);
    if (!f || !s.length || s.length > 4096) return false;
    for (NSUInteger i=0; i<s.length;) {
        UniChar chars[2] = {[s characterAtIndex:i++], 0};
        int n = 1;
        if (CFStringIsSurrogateHighCharacter(chars[0]) && i<s.length) chars[n++] = [s characterAtIndex:i++];
        if (!keyEvent(f, 0, true, 0, false, chars, n) || !keyEvent(f, 0, false, 0, false, chars, n)) return false;
    }
    return true;
}
