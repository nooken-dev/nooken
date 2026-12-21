#import "Window.h"

// No screen capture is involved here. Granting Accessibility adds individual
// window selection and placement. Launching and switching apps work without it.
@interface PBDesktopItem : NSObject
@property(nonatomic, strong) NSRunningApplication *app;
@property(nonatomic, strong) id window;
@property(nonatomic, copy) NSString *token;
@property(nonatomic, copy) NSString *title;
@property(nonatomic) BOOL minimized;
@end
@implementation PBDesktopItem
@end

static id readAX(AXUIElementRef object, CFStringRef key) {
    CFTypeRef value = NULL;
    if (!object || AXUIElementCopyAttributeValue(object, key, &value) != kAXErrorSuccess) return nil;
    return CFBridgingRelease(value);
}

static AXUIElementRef appAX(pid_t pid) CF_RETURNS_RETAINED;
static AXUIElementRef appAX(pid_t pid) {
    AXUIElementRef app = AXUIElementCreateApplication(pid);
    if (app) AXUIElementSetMessagingTimeout(app,.12);
    return app;
}

// These queries can wait on another application's main thread. Keep them
// strictly off the render thread, including when an app is unresponsive.
static NSArray *readWindows(NSArray<NSRunningApplication *> *apps) {
    NSMutableArray *result = [NSMutableArray array];
    for (NSRunningApplication *app in apps) {
        if (app.terminated) continue;
        AXUIElementRef owner = appAX(app.processIdentifier);
        if (!owner) continue;
        NSArray *windows = readAX(owner,kAXWindowsAttribute);
        CFRelease(owner);
        for (id object in windows) {
            AXUIElementRef window = (__bridge AXUIElementRef)object;
            if (![readAX(window,kAXRoleAttribute) isEqual:(__bridge NSString *)kAXWindowRole]) continue;
            PBDesktopItem *item = [PBDesktopItem new];
            item.window = object;
            item.app = app;
            item.title = readAX(window,kAXTitleAttribute);
            item.minimized = [readAX(window,kAXMinimizedAttribute) boolValue];
            [result addObject:item];
        }
    }
    return result;
}

static BOOL placeWindow(AXUIElementRef window, NSInteger placement, CGRect area) {
    if (!placement) return YES;
    if (!window || CGRectIsEmpty(area) || [readAX(window,CFSTR("AXFullScreen")) boolValue]) return NO;
    CGRect target = CGRectInset(area,8,8);
    if (placement == 1 || placement == 3) {
        target.size.width = floor((target.size.width - 8)/2);
        if (placement == 3) target.origin.x = CGRectGetMaxX(area)-8-target.size.width;
    } else if (placement == 2) {
        target = CGRectInset(area,round(area.size.width*.12),round(area.size.height*.08));
    }
    AXValueRef size = AXValueCreate(kAXValueCGSizeType,&target.size);
    AXError resized = AXUIElementSetAttributeValue(window,kAXSizeAttribute,size);
    CFRelease(size);
    // A client may enforce its own minimum or fixed size.
    CGSize actual = target.size;
    id value = readAX(window,kAXSizeAttribute);
    if (value) AXValueGetValue((__bridge AXValueRef)value,kAXValueCGSizeType,&actual);
    if (placement == 3) target.origin.x = MAX(area.origin.x,CGRectGetMaxX(area)-8-actual.width);
    if (placement == 2) {
        target.origin.x = MAX(area.origin.x,round(CGRectGetMidX(area)-actual.width*.5));
        target.origin.y = MAX(area.origin.y,round(CGRectGetMidY(area)-actual.height*.5));
    }
    AXValueRef origin = AXValueCreate(kAXValueCGPointType,&target.origin);
    AXError moved = AXUIElementSetAttributeValue(window,kAXPositionAttribute,origin);
    CFRelease(origin);
    return moved == kAXErrorSuccess && (resized == kAXErrorSuccess || placement == 2);
}

@implementation PBMacDesktop {
    __weak NSWindow *_window;
    NSStatusItem *_button;
    BOOL _requested;
    BOOL _stopped;
    BOOL _scanning;
    BOOL _firstView;
    BOOL _inPanel;
    BOOL _presenting;
    NSApplicationPresentationOptions _savedPresentation;
    NSArray<PBDesktopItem *> *_items;
    NSArray<PBDesktopItem *> *_windows;
    NSRunningApplication *_chrome;
    NSString *_warning;
    NSUInteger _generation;
    dispatch_queue_t _queue;
}

- (instancetype)init {
    if ((self = [super init])) {
        _queue = dispatch_queue_create("local.puffinbay.native-windows",DISPATCH_QUEUE_SERIAL);
        _firstView = YES;
        _button = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
        _button.button.image = [NSImage imageWithSystemSymbolName:@"sun.horizon.fill" accessibilityDescription:@"Puffin Bay"];
        _button.button.toolTip = @"Puffin Bay · Mac apps";
        _button.button.target = self;
        _button.button.action = @selector(showPicker:);
    }
    return self;
}

- (void)showPicker:(id)sender {
    _requested = YES;
    if (_window.miniaturized) [_window deminiaturize:nil];
    [NSApp activate];
    _window.level = NSNormalWindowLevel;
    [_window makeKeyAndOrderFront:nil];
}

// A display-sized window still sits under the menu bar and Dock. Request
// presentation only while the game is foreground, leaving Cmd-Tab enabled.
- (void)presentGame:(BOOL)enabled {
    if (enabled == _presenting) return;
    if (enabled) {
        _savedPresentation = NSApp.presentationOptions;
        NSApp.presentationOptions = NSApplicationPresentationHideMenuBar | NSApplicationPresentationHideDock;
    } else {
        NSApp.presentationOptions = _savedPresentation;
    }
    _presenting = enabled;
}

// The borderless island shares the current Space with regular windows.
// Let the player see the island on first launch. After the first handoff
// the island stays underneath apps, even when the player clicks the ground.
// A picker or in-game panel temporarily comes forward while the game is key.
- (NSDictionary *)sync:(NSInteger)mode {
    if (!_window) _window = NSApp.mainWindow ?: NSApp.keyWindow;
    if (!NSApp.active) _firstView = NO;
    [self presentGame:mode >= 0 && NSApp.active && _window && !_window.miniaturized];
    NSWindowLevel level = mode < 0 || (NSApp.active && (mode > 0 || _requested || _firstView))
        ? NSNormalWindowLevel : NSNormalWindowLevel-1;
    if (_window && _window.level != level) _window.level = level;
    BOOL panel = NSApp.active && mode > 0 && !_window.miniaturized;
    if (panel && !_inPanel) [_window orderFront:nil];
    _inPanel = panel;
    BOOL picker = _requested;
    _requested = NO;
    NSString *message = _warning;
    _warning = nil;
    return @{@"picker":@(picker),@"message":message ?: @""};
}

// Read the actual level without changing it or consuming a pending click.
- (NSDictionary *)diagnostic:(BOOL)openPicker {
    if (openPicker) [_button.button performClick:nil];
    NSRunningApplication *front = NSWorkspace.sharedWorkspace.frontmostApplication;
    NSApplicationPresentationOptions flags = NSApp.currentSystemPresentationOptions;
    return @{@"dock_hidden":@((flags & NSApplicationPresentationHideDock) != 0),
             @"menu_hidden":@((flags & NSApplicationPresentationHideMenuBar) != 0),
             @"level":@(_window.level),@"ready":@(_window != nil),@"menu":@(_button.button != nil),
        @"front":front.bundleIdentifier ?: @"",@"front_pid":@(front.processIdentifier)};
}

- (void)shutdown {
    [self presentGame:NO];
    _stopped = YES;
    _generation++;
    if (_button) [NSStatusBar.systemStatusBar removeStatusItem:_button];
    _button = nil;
    if (_window.level == NSNormalWindowLevel-1) _window.level = NSNormalWindowLevel;
    _window = nil;
}

- (NSDictionary *)list {
    BOOL trusted = AXIsProcessTrusted();
    NSMutableArray *running = [NSMutableArray array];
    for (NSRunningApplication *app in NSWorkspace.sharedWorkspace.runningApplications) {
        if (app.activationPolicy == NSApplicationActivationPolicyRegular && app.processIdentifier != getpid()
                && !app.terminated && app.finishedLaunching) [running addObject:app];
    }
    if (!trusted) _windows = nil;
    if (trusted && !_scanning) {
        _scanning = YES;
        dispatch_async(_queue, ^{
            NSArray *windows = readWindows(running);
            dispatch_async(dispatch_get_main_queue(), ^{
                self->_scanning = NO;
                if (!self->_stopped) self->_windows = windows;
            });
        });
    }
    NSMutableArray *rows = [NSMutableArray array], *items = [NSMutableArray array];
    for (NSRunningApplication *app in running) {
        NSUInteger count = items.count;
        for (PBDesktopItem *item in _windows) if ([item.app isEqual:app]) [items addObject:item];
        if (count == items.count) {
            PBDesktopItem *item = [PBDesktopItem new];
            item.app = app;
            [items addObject:item];
        }
    }
    for (PBDesktopItem *item in items) {
        for (PBDesktopItem *old in _items) {
            if ([old.app isEqual:item.app] && (old.window == item.window || [old.window isEqual:item.window])) {
                item.token = old.token;
                break;
            }
        }
        if (!item.token) item.token = NSUUID.UUID.UUIDString;
        NSString *name = [item.app isEqual:_chrome] ? @"Chrome · Puffin Bay" : item.app.localizedName ?: @"Mac app";
        [rows addObject:@{@"token":item.token,@"title":item.title.length ? item.title : name,
            @"exe":name,@"appName":item.app.bundleURL.lastPathComponent.stringByDeletingPathExtension ?: name,
            @"bundle":item.app.bundleIdentifier ?: @"",@"pid":@(item.app.processIdentifier),
            @"window":@(item.window != nil),@"minimized":@(item.minimized),@"native":@YES}];
    }
    _items = items;
    [rows sortUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"title" ascending:YES
        selector:@selector(localizedStandardCompare:)]]];
    return @{@"windows":rows,@"control":@(trusted)};
}

- (void)handoff {
    _firstView = NO;
    _generation++;
    _warning = nil;
    // Drop below the target before asking macOS to activate it.
    _window.level = NSNormalWindowLevel-1;
}

- (void)arrange:(NSRunningApplication *)app window:(id)selected placement:(NSInteger)placement
          retry:(NSInteger)tries request:(NSUInteger)request {
    if (_stopped || request != _generation || app.terminated || (!selected && !placement)) return;
    NSScreen *screen = _window.screen ?: NSScreen.mainScreen;
    CGRect area = screen.visibleFrame;
    area.origin.y = NSMaxY(NSScreen.screens.firstObject.frame)-NSMaxY(area);
    dispatch_async(_queue, ^{
        id target = selected;
        if (!target && app.active) {
            AXUIElementRef owner = appAX(app.processIdentifier);
            target = readAX(owner,kAXFocusedWindowAttribute);
            if (owner) CFRelease(owner);
        }
        AXUIElementRef window = (__bridge AXUIElementRef)target;
        pid_t pid = 0;
        BOOL valid = window && AXUIElementGetPid(window,&pid) == kAXErrorSuccess &&
            pid == app.processIdentifier && !app.terminated;
        BOOL placed = NO;
        if (valid) {
            if ([readAX(window,kAXMinimizedAttribute) boolValue])
                AXUIElementSetAttributeValue(window,kAXMinimizedAttribute,kCFBooleanFalse);
            if (selected) {
                AXUIElementSetAttributeValue(window,kAXMainAttribute,kCFBooleanTrue);
                AXUIElementPerformAction(window,kAXRaiseAction);
            }
            placed = placeWindow(window,placement,area);
        }
        if (placed) return;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,150*NSEC_PER_MSEC),dispatch_get_main_queue(), ^{
            if (self->_stopped || request != self->_generation) return;
            if (!selected && !target && tries > 0) {
                [self arrange:app window:nil placement:placement retry:tries-1 request:request];
            } else {
                self->_warning = valid ? @"This window limits resizing." : @"Choose an open window to arrange it.";
            }
        });
    });
}

- (NSDictionary *)activate:(NSRunningApplication *)app window:(id)window placement:(NSInteger)placement {
    if (!app || app.terminated) return @{@"error":@"This app has closed."};
    [self handoff];
    if (app.hidden) [app unhide];
    [NSApp yieldActivationToApplication:app];
    if (![app activateWithOptions:0]) return @{@"error":@"macOS could not switch to this app."};
    [self arrange:app window:window placement:placement retry:8 request:_generation];
    return @{@"started":@YES};
}

- (NSDictionary *)select:(NSString *)token placement:(NSInteger)placement {
    for (PBDesktopItem *item in _items) {
        if ([item.token isEqual:token]) return [self activate:item.app window:item.window placement:placement];
    }
    return @{@"error":@"Refresh Mac apps and choose an available window."};
}

- (NSDictionary *)open:(NSURL *)url page:(NSURL *)page placement:(NSInteger)placement {
    NSWorkspaceOpenConfiguration *config = NSWorkspaceOpenConfiguration.configuration;
    config.activates = YES;
    NSString *bundle = [NSBundle bundleWithURL:url].bundleIdentifier;
    BOOL chrome = [bundle isEqual:@"com.google.Chrome"];
    if (chrome) {
        if (!page && _chrome && !_chrome.terminated)
            return [self activate:_chrome window:nil placement:placement];
        // Keep the player's existing Puffin Bay profile, without any
        // automation connection or a second copy of the browser in Godot.
        NSURL *directory = [PBChrome profileDirectory];
        if (!directory) return @{@"error":@"The Puffin Bay Chrome profile is unavailable."};
        config.createsNewApplicationInstance = YES;
        NSMutableArray *args = [@[[@"--user-data-dir=" stringByAppendingString:directory.path],
                                   @"--no-first-run",@"--no-default-browser-check"] mutableCopy];
        if (page) [args addObject:page.absoluteString];
        config.arguments = args;
    }
    [self handoff];
    NSUInteger request = _generation;
    void (^completion)(NSRunningApplication *, NSError *) = ^(NSRunningApplication *app, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_stopped || request != self->_generation) return;
            if (error || !app) {
                self->_warning = error.localizedDescription ?: @"The app did not open.";
                return;
            }
            if (chrome && (!self->_chrome || self->_chrome.terminated)) self->_chrome = app;
            [self arrange:(chrome ? self->_chrome : app) window:nil placement:placement retry:18 request:request];
        });
    };
    if (page && !chrome)
        [NSWorkspace.sharedWorkspace openURLs:@[page] withApplicationAtURL:url configuration:config completionHandler:completion];
    else [NSWorkspace.sharedWorkspace openApplicationAtURL:url configuration:config completionHandler:completion];
    return @{@"started":@YES};
}
@end
