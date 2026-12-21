#import "Window.h"

static NSDictionary<NSString *,NSString *> *shortcuts(void) {
    static NSDictionary *items;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        items = @{@"textedit":@"com.apple.TextEdit", @"calculator":@"com.apple.calculator",
            @"finder":@"com.apple.finder", @"code":@"com.microsoft.VSCode", @"safari":@"com.apple.Safari",
            @"chrome":@"com.google.Chrome",
            @"claude_chat":@"com.anthropic.claudefordesktop",
            @"terminal":@"com.apple.Terminal", @"notes":@"com.apple.Notes",
            @"edge":@"com.microsoft.edgemac", @"wechat":@"com.tencent.xinWeChat"};
    });
    return items;
}

@implementation PBWindow
- (NSDictionary *)descriptionForPicker {
    NSString *name = self.chrome ? @"Chrome · Puffin Bay" :
        (self.app.localizedName ?: self.source.owningApplication.applicationName ?: @"Mac app");
    NSString *kind = [shortcuts() allKeysForObject:self.app.bundleIdentifier ?: @""].firstObject ?: @"";
    if ([kind isEqual:@"chrome"] && !self.chrome) kind = @"mac_chrome";
    return @{@"title":self.source.title.length ? self.source.title : name,
             @"exe":name, @"token":self.token, @"pid":@(self.app.processIdentifier),
             @"bundle":self.app.bundleIdentifier ?: @"",
             @"kind":kind,
             @"width":@((int)self.source.frame.size.width), @"height":@((int)self.source.frame.size.height)};
}
- (BOOL)valid {
    return self.app && !self.app.terminated &&
           self.app.processIdentifier == self.source.owningApplication.processID &&
           self.app.processIdentifier != getpid();
}
@end

static NSDictionary *problem(NSString *message) {
    return @{@"error":message ?: @"Could not connect to this window."};
}

// Only an explicit request in the picker may ask for permission.
static void openPrivacy(BOOL screen) {
    NSString *section = screen ? @"Privacy_ScreenCapture" : @"Privacy_Accessibility";
    NSString *url = [@"x-apple.systempreferences:com.apple.preference.security?" stringByAppendingString:section];
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:url]];
}

static void requestControl(void) {
    if (!AXIsProcessTrusted())
        AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)@{(__bridge NSString *)kAXTrustedCheckOptionPrompt:@YES});
}

static void requestScreen(void) {
    [SCShareableContent getShareableContentExcludingDesktopWindows:YES onScreenWindowsOnly:YES
        completionHandler:^(SCShareableContent *content, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (error || !content) openPrivacy(YES);
            });
        }];
}

static void introduceVirtualApps(void) {
    NSUserDefaults *settings = NSUserDefaults.standardUserDefaults;
    if ([settings boolForKey:@"PBVirtualDisplayExplained"]) return;
    [settings setBool:YES forKey:@"PBVirtualDisplayExplained"];
    if (CGPreflightScreenCaptureAccess() && AXIsProcessTrusted()) return;
    NSAlert *alert = [NSAlert new];
    alert.messageText = @"Open Mac apps inside Puffin Bay?";
    alert.informativeText = @"Puffin Bay moves selected windows to a temporary virtual display. Accessibility moves and controls them. Screen & System Audio Recording lets the game show them. No audio is captured. You can also choose Mac desktop in F8 without granting access.";
    [alert addButtonWithTitle:@"Request Access"];
    [alert addButtonWithTitle:@"Later"];
    if ([alert runModal] != NSAlertFirstButtonReturn) return;
    if (!CGPreflightScreenCaptureAccess()) requestScreen();
    if (!AXIsProcessTrusted()) requestControl();
}

@implementation PBSession {
    NSMutableDictionary<NSNumber *,PBWindow *> *_windows;
    NSMutableDictionary<NSString *,NSURL *> *_apps;
    NSArray *_catalog;
    BOOL _refreshing;
    BOOL _stopped;
    CFTimeInterval _lastScan;
    NSString *_error;
    NSString *_launchID;
    NSRunningApplication *_opening;
    NSSet *_previous;
    CFTimeInterval _deadline;
    NSString *_launchError;
    __weak NSWindow *_gameWindow;
    __weak NSWindow *_compositeWindow;
    BOOL _restoredLaunch;
    PBChrome *_chrome;
    BOOL _openingChrome;
    BOOL _openingClaude;
    PBMacDesktop *_desktop;
    __weak PBVirtualDisplay *_appDisplay;
    PBVirtualDisplay *_preparingDisplay;
}

- (instancetype)init {
    if ((self = [super init])) {
        _feeds = [NSMutableDictionary dictionary];
        _windows = [NSMutableDictionary dictionary];
        _apps = [NSMutableDictionary dictionary];
        _active = -1;
    }
    return self;
}

- (void)blur {
    [_feeds[@(_active)] releaseInput];
    _active = -1;
}

// An opaque window covering a Chrome window tells its renderer to stop
// producing frames, even while ScreenCaptureKit is streaming that window.
// Change only our own window, and only while it is displaying a stream.
- (void)updateCompositing {
    BOOL live = NO;
    for (PBFeed *feed in _feeds.allValues) {
        if (!feed.appDisplay && feed.stream && !feed.closed && !feed.failure && !feed.paused) { live = YES; break; }
    }
    if (!live) {
        if (fabs(_compositeWindow.alphaValue-.999) < .0001) _compositeWindow.alphaValue = 1.;
        _compositeWindow = nil;
        return;
    }
    NSWindow *window = _compositeWindow ?: NSApp.mainWindow ?: NSApp.keyWindow;
    if (window && window.alphaValue == 1.) {
        _compositeWindow = window;
        window.alphaValue = .999;
    }
}

- (PBFeed *)keyboardTarget:(int64_t)slot {
    PBFeed *f = _feeds[@(slot)];
    if (_active != slot || !NSApp.active || !f.target.valid || f.closed || f.paused || f.failure) return nil;
    return f;
}

- (void)shutdown {
    _stopped = YES;
    _preparingDisplay = nil;
    [_desktop shutdown];
    _desktop = nil;
    [self blur];
    for (PBFeed *f in _feeds.allValues) [f stop];
    [_feeds removeAllObjects];
    [_chrome stop];
    _chrome = nil;
    [self updateCompositing];
    [_windows removeAllObjects];
}

- (void)update:(SCShareableContent *)data {
    NSMutableDictionary *available = [NSMutableDictionary dictionary];
    for (SCWindow *w in data.windows) {
        SCRunningApplication *owner = w.owningApplication;
        if (!owner || owner.processID == getpid() || owner.processID <= 0 || w.windowLayer != 0 ||
            w.frame.size.width < 72 || w.frame.size.height < 50) continue;
        NSNumber *number = @(w.windowID);
        PBWindow *item = _windows[number];
        if (!item.valid || item.app.processIdentifier != owner.processID) {
            NSRunningApplication *app = [NSRunningApplication runningApplicationWithProcessIdentifier:owner.processID];
            if (!app || app.activationPolicy != NSApplicationActivationPolicyRegular) continue;
            item = [PBWindow new];
            item.app = app;
            item.token = NSUUID.UUID.UUIDString;
        }
        item.source = w;
        item.chrome = owner.processID == _chrome.pid ? _chrome : nil;
        available[number] = item;
    }
    _windows = available;
    for (NSNumber *key in _feeds) {
        PBFeed *f = _feeds[key];
        if (f.closed) continue;
        if (f.failure || (f.appDisplay && CGRectIsEmpty(f.appDisplay.bounds))) {
            if (!f.failure) f.failure = @"The app display disconnected. Reopen the app from F8.";
            if (_active == key.integerValue) [self blur];
            [f stop];
            continue;
        }
        if (!f.target.valid || _windows[@(f.target.source.windowID)] != f.target) {
            f.closed = YES;
            [f stop];
        } else {
            // A hidden Space or a fully covered window is not minimized.
            // The desktop-independent stream can continue in both cases.
            f.paused = NO;
            if (!f.target.source.isOnScreen) {
                AXUIElementRef element = [f.target copyElement];
                if (element) {
                    CFTypeRef minimized = NULL;
                    if (AXUIElementCopyAttributeValue(element,kAXMinimizedAttribute,&minimized) == kAXErrorSuccess) {
                        f.paused = CFEqual(minimized,kCFBooleanTrue);
                        CFRelease(minimized);
                    }
                    CFRelease(element);
                }
            }
            if (!f.paused) [f updateSize];
        }
        if ((f.paused || f.closed || f.failure) && _active == key.integerValue) [self blur];
    }
    [self updateCompositing];
}

- (void)refresh {
    if (_refreshing || _stopped || CACurrentMediaTime() - _lastScan < .3) return;
    _lastScan = CACurrentMediaTime();
    _refreshing = YES;
    __weak PBSession *weak = self;
    [SCShareableContent getShareableContentExcludingDesktopWindows:YES onScreenWindowsOnly:NO
        completionHandler:^(SCShareableContent *data, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                PBSession *s = weak;
                if (!s || s->_stopped) return;
                s->_refreshing = NO;
                s->_error = error.localizedDescription;
                if (data) [s update:data];
            });
        }];
}

- (void)loadCatalog {
    if (_catalog) return;
    NSArray *roots = @[@"/Applications", @"/System/Applications", @"/System/Applications/Utilities",
                       [NSHomeDirectory() stringByAppendingPathComponent:@"Applications"]];
    NSMutableArray *rows = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSString *root in roots) {
        NSArray *files = [NSFileManager.defaultManager contentsOfDirectoryAtURL:[NSURL fileURLWithPath:root]
            includingPropertiesForKeys:nil options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
        for (NSURL *url in files) {
            if (![url.pathExtension.lowercaseString isEqual:@"app"]) continue;
            NSString *identifier = [NSBundle bundleWithURL:url].bundleIdentifier;
            if (!identifier || [identifier isEqual:NSBundle.mainBundle.bundleIdentifier] || [seen containsObject:identifier]) continue;
            [seen addObject:identifier];
            NSString *token = NSUUID.UUID.UUIDString;
            _apps[token] = url;
            NSString *name = url.lastPathComponent.stringByDeletingPathExtension;
            [rows addObject:@{@"title":name,@"exe":@"Open on Mac",@"token":token,
                              @"bundle":identifier,@"launch":@YES}];
        }
    }
    _catalog = [rows sortedArrayUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"title"
        ascending:YES selector:@selector(localizedStandardCompare:)]]];
}

- (void)cancel {
    _launchID = nil;
    _launchError = nil;
    _opening = nil;
    _openingChrome = NO;
    _openingClaude = NO;
    _previous = nil;
    _gameWindow = nil;
    _restoredLaunch = NO;
}

- (void)restoreLaunchFocus {
    if (!_gameWindow || !_opening || _restoredLaunch) return;
    NSRunningApplication *front = NSWorkspace.sharedWorkspace.frontmostApplication;
    if ([front isEqual:_opening]) {
        // Some apps explicitly activate themselves despite activates=NO.
        // Restore the initiating game window once, only during this launch.
        _restoredLaunch = YES;
        [NSApp activate];
        [_gameWindow makeKeyAndOrderFront:nil];
    } else if (front && front.processIdentifier != getpid()) {
        // The player switched to a different application. Respect that.
        _gameWindow = nil;
    }
}

- (NSDictionary *)launch:(NSString *)choice native:(BOOL)native placement:(NSInteger)placement {
    if (!native && !CGPreflightScreenCaptureAccess())
        return problem(@"Choose Allow viewing to open a Mac window here.");
    if (!native && !AXIsProcessTrusted())
        return problem(@"Choose Allow control to send clicks and keystrokes.");
    NSURL *page = nil;
    BOOL claude = NO;
    if ([choice hasPrefix:@"{"]) {
        NSDictionary *request = [NSJSONSerialization JSONObjectWithData:[choice dataUsingEncoding:NSUTF8StringEncoding]
            options:0 error:nil];
        if (![request isKindOfClass:NSDictionary.class]) return problem(@"Unsupported request.");
        if ([request[@"kind"] isEqual:@"claude"] && [request[@"command"] isKindOfClass:NSString.class]) {
            // Created exclusively by the Rust bridge for this launch.
            page = [NSURL fileURLWithPath:request[@"command"]];
            choice = @"terminal";
            claude = YES;
        } else {
            if (![request[@"url"] isKindOfClass:NSString.class] ||
                ![@[@"chrome",@"edge",@"safari"] containsObject:request[@"kind"]]) return problem(@"Unsupported request.");
            choice = request[@"kind"];
            page = [NSURL URLWithString:request[@"url"]];
            if (!page.host.length || page.user || page.password ||
                ![@[@"http",@"https"] containsObject:page.scheme.lowercaseString]) return problem(@"Choose an HTTP or HTTPS address.");
        }
    }
    NSURL *url = _apps[choice];
    if ([choice isEqual:@"browser"]) choice = @"chrome";
    if (!url && shortcuts()[choice]) url = [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:shortcuts()[choice]];
    if (!url && [choice isEqual:@"claude_chat"]) {
        url = [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:shortcuts()[@"safari"]];
        page = [NSURL URLWithString:@"https://claude.ai/recents"];
    }
    if (!url && [choice isEqual:@"t3"]) {
        [self loadCatalog];
        for (NSDictionary *item in _catalog)
            if ([item[@"title"] isEqual:@"T3 Code"]) url = _apps[item[@"token"]];
    }
    if (native) {
        if (!url) return [_desktop select:choice placement:placement];
        return [_desktop open:url page:page placement:placement];
    }
    if (!url) return problem(@"This app is unavailable on this Mac.");
    [self cancel];
    NSString *bundle = [NSBundle bundleWithURL:url].bundleIdentifier;
    BOOL managed = [bundle isEqual:@"com.google.Chrome"];
    if (!page) {
        NSMutableArray *matches = [NSMutableArray array];
        for (PBWindow *w in _windows.allValues)
            if (w.valid && w.source.isOnScreen && [w.app.bundleIdentifier isEqual:bundle] &&
                (!managed || (w.chrome && w.app.processIdentifier == _chrome.pid)))
                [matches addObject:w.token];
        if (matches.count == 1) return @{@"token":matches.firstObject};
        if (matches.count > 1) return problem(@"Choose an open window from the list.");
    }
    _gameWindow = NSApp.keyWindow ?: NSApp.mainWindow;
    NSString *request = NSUUID.UUID.UUIDString;
    _launchID = request;
    _openingClaude = claude;
    _deadline = CACurrentMediaTime() + 15.;
    _previous = [NSSet setWithArray:_windows.allKeys];
    if (managed) {
        if (!_chrome.pid) {
            _chrome = [PBChrome new];
            if (![_chrome start:url page:page]) {
                [self cancel];
                return problem(@"Could not start the Puffin Bay Chrome profile.");
            }
        } else {
            [_chrome openWindow:page];
        }
        _openingChrome = YES;
        return @{@"started":@YES,@"pending":@YES};
    }
    NSWorkspaceOpenConfiguration *config = NSWorkspaceOpenConfiguration.configuration;
    config.activates = NO;
    __weak PBSession *weak = self;
    void (^completion)(NSRunningApplication *, NSError *) = ^(NSRunningApplication *app, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                PBSession *s = weak;
                if (!s || s->_stopped || ![request isEqual:s->_launchID]) return;
                s->_opening = app;
                s->_launchError = error.localizedDescription;
                [s restoreLaunchFocus];
            });
        };
    if (page) [NSWorkspace.sharedWorkspace openURLs:@[page] withApplicationAtURL:url configuration:config completionHandler:completion];
    else [NSWorkspace.sharedWorkspace openApplicationAtURL:url configuration:config completionHandler:completion];
    return @{@"started":@YES,@"pending":@YES};
}

- (NSDictionary *)poll {
    if (!_launchID) return @{@"pending":@NO};
    if (_openingChrome) {
        if (!_chrome.pid) {
            [self cancel];
            return problem(@"The game’s Chrome profile has closed.");
        }
        if (!_opening) _opening = [NSRunningApplication runningApplicationWithProcessIdentifier:_chrome.pid];
    }
    [self restoreLaunchFocus];
    [self refresh];
    NSMutableArray *fresh = [NSMutableArray array], *existing = [NSMutableArray array];
    for (NSNumber *n in _windows) {
        PBWindow *w = _windows[n];
        if (!w.valid || !w.source.isOnScreen || ![w.app isEqual:_opening]) continue;
        [( [_previous containsObject:n] ? existing : fresh ) addObject:w.token];
    }
    if (fresh.count == 1 || (!_openingChrome && !_openingClaude && !fresh.count && existing.count == 1 && _deadline - CACurrentMediaTime() < 14.)) {
        NSString *token = fresh.firstObject ?: existing.firstObject;
        [self cancel];
        return @{@"token":token,@"pending":@NO};
    }
    if (_launchError || fresh.count > 1 || (!_openingClaude && existing.count > 1 && _deadline - CACurrentMediaTime() < 14.) ||
        _deadline < CACurrentMediaTime()) {
        NSString *message = _launchError ?: @"Choose the app’s window in the list.";
        [self cancel];
        return problem(message);
    }
    return @{@"pending":@YES};
}

- (NSDictionary *)command:(NSString *)action slot:(NSNumber *)slot argument:(NSString *)arg {
    if ([action isEqual:@"clipboard_files"]) {
        // Finder also supplies plain filenames and thumbnails. Only an
        // explicit paste should read its original file URLs.
        NSArray *urls = [NSPasteboard.generalPasteboard readObjectsForClasses:@[NSURL.class]
            options:@{NSPasteboardURLReadingFileURLsOnlyKey:@YES}];
        NSMutableArray *paths = [NSMutableArray array];
        for (NSURL *url in urls) {
            if (url.isFileURL && url.path.isAbsolutePath) [paths addObject:url.path];
            if (paths.count > 64) break;
        }
        return @{@"paths":paths};
    }
    if ([action isEqual:@"shutdown"]) { [self shutdown]; return @{}; }
    if ([action isEqual:@"virtual_intro"]) {
        dispatch_async(dispatch_get_main_queue(), ^{ introduceVirtualApps(); });
        return @{};
    }
    if ([action isEqual:@"native_sync"]) {
        if (!_desktop) _desktop = [PBMacDesktop new];
        return [_desktop sync:slot.integerValue];
    }
    if ([action isEqual:@"native_check"] && _desktop &&
        [NSProcessInfo.processInfo.arguments containsObject:@"--verify-mac-window"]) {
        NSMutableDictionary *status = [[_desktop diagnostic:[arg isEqual:@"picker"]] mutableCopy];
        status[@"streams"] = @(_feeds.count);
        return status;
    }
    if ([action isEqual:@"native_list"] && _desktop) {
        [self loadCatalog];
        NSDictionary *list = [_desktop list];
        return @{@"windows":[list[@"windows"] arrayByAddingObjectsFromArray:_catalog],
                 @"control":list[@"control"]};
    }
    if ([action isEqual:@"native_open"] && _desktop) {
        if (slot.integerValue < 0 || slot.integerValue > 4) return problem(@"Unknown window placement.");
        return [self launch:arg native:YES placement:slot.integerValue];
    }
    if ([action isEqual:@"blur"]) { [self blur]; return @{}; }
    if ([action isEqual:@"cancel_launch"]) { [self cancel]; return @{}; }
    if ([action isEqual:@"launch_status"]) return [self poll];
    if ([action isEqual:@"metrics"] || [action isEqual:@"end_metrics"]) return @{};
    if ([action isEqual:@"prepare_display"]) {
        if (![_appDisplay ready]) {
            if (!_appDisplay) {
                _preparingDisplay = [PBVirtualDisplay create];
                _appDisplay = _preparingDisplay;
                if (!_appDisplay) return problem(@"Cannot create an app display on this version of macOS.");
            }
            return @{@"pending":@YES};
        }
        return @{@"pending":@NO};
    }
    if ([action isEqual:@"cancel_display"]) {
        _preparingDisplay = nil;
        return @{};
    }
    if ([action isEqual:@"virtual_display"] && [NSProcessInfo.processInfo.arguments containsObject:@"--verify-mac-window"]) {
        CGDirectDisplayID ids[32];
        uint32_t count = 0;
        CGGetActiveDisplayList(32,ids,&count);
        return @{@"screens":@(count),@"main":@(CGMainDisplayID()),@"extra":@(_appDisplay.identifier)};
    }
    if ([action isEqual:@"permissions"]) {
        if ([arg isEqual:@"screen"]) dispatch_async(dispatch_get_main_queue(), ^{ requestScreen(); });
        if ([arg isEqual:@"control"]) dispatch_async(dispatch_get_main_queue(), ^{ requestControl(); openPrivacy(NO); });
        return @{@"screen":@(CGPreflightScreenCaptureAccess()), @"control":@(AXIsProcessTrusted() != 0)};
    }
    if ([action isEqual:@"info"]) {
        if (_feeds.count) [self refresh];
        NSMutableArray *monitors = [NSMutableArray array];
        for (NSNumber *key in _feeds) [monitors addObject:[_feeds[key] snapshot:key]];
        return @{@"active":@(_active), @"monitors":monitors};
    }
    if ([action isEqual:@"list"]) {
        [self loadCatalog];
        if (!CGPreflightScreenCaptureAccess()) return @{@"windows":_catalog,@"error":@"Allow viewing to show Mac windows here."};
        [self refresh];
        if (_error) return problem(_error);
        NSMutableArray *list = [NSMutableArray array];
        for (PBWindow *w in _windows.allValues)
            if (w.valid && w.source.isOnScreen) [list addObject:w.descriptionForPicker];
        [list sortUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"token" ascending:YES]]];
        [list addObjectsFromArray:_catalog];
        return @{@"windows":list};
    }
    if ([action isEqual:@"launch"]) {
        return [self launch:arg native:NO placement:0];
    }
    if (slot.integerValue < 0 || slot.integerValue >= 10) return problem(@"Unknown screen.");
    PBFeed *feed = _feeds[slot];
    if ([action isEqual:@"leave_pointer"]) {
        if (_active == slot.integerValue) [feed leavePointer];
        return @{};
    }
    if ([action isEqual:@"youtube_hover"] && _chrome.testing && feed.target.chrome == _chrome)
        return [_chrome testState];
    if ([action isEqual:@"release"]) {
        if (_active == slot.integerValue) [self blur];
        [feed stop];
        [_feeds removeObjectForKey:slot];
        [self updateCompositing];
        return @{};
    }
    if ([action isEqual:@"bind"]) {
        if (!CGPreflightScreenCaptureAccess()) return problem(@"Allow screen access first.");
        PBWindow *selected = nil;
        for (PBWindow *w in _windows.allValues) if ([w.token isEqual:arg]) selected = w;
        if (!selected.valid || !selected.source.isOnScreen) return problem(@"Refresh and choose a visible window.");
        for (PBFeed *other in _feeds.allValues)
            if (other != feed && other.target == selected) return problem(@"Already connected to another screen.");
        if (feed.target == selected && feed.stream && !feed.closed && !feed.failure)
            return [feed snapshot:slot];
        PBFeed *replacement = [PBFeed new];
        replacement.target = selected;
        NSString *failure = [replacement moveToDisplay:_appDisplay];
        if (failure) return problem(failure);
        _preparingDisplay = nil;
        if (_active == slot.integerValue) [self blur];
        [replacement start];
        if (replacement.failure) {
            [replacement stop];
            return problem(replacement.failure);
        }
        [feed stop];
        _feeds[slot] = replacement;
        [self updateCompositing];
        return [replacement snapshot:slot];
    }
    if (!feed.target.valid || feed.closed) return problem(@"That window has closed.");
    if ([action isEqual:@"desktop"]) {
        [self blur];
        AXUIElementRef ax = feed.appWindow ? (AXUIElementRef)CFRetain((__bridge CFTypeRef)feed.appWindow)
                                           : [feed.target copyElement];
        [feed stop];
        [_feeds removeObjectForKey:slot];
        [self updateCompositing];
        [NSApp yieldActivationToApplication:feed.target.app];
        [feed.target.app activateWithOptions:0];
        if (ax) { AXUIElementPerformAction(ax,kAXRaiseAction); CFRelease(ax); }
        return @{};
    }
    if (!AXIsProcessTrusted()) return problem(@"Enable Accessibility in the Mac window picker to control apps.");
    if ([action isEqual:@"focus"]) {
        [self blur];
        if (![feed selectWindow]) return problem(@"Select this window on your Mac first.");
        _active = slot.integerValue;
        return @{@"active":slot};
    }
    if ([action isEqual:@"resize"]) {
        int width = 0, height = 0;
        if (sscanf(arg.UTF8String, "%dx%d", &width, &height) != 2 || width < 1 || height < 1 ||
            width > 8192 || height > 8192 || ![feed resizeTo:CGSizeMake(width,height)])
            return problem(@"This Mac window cannot be resized.");
        return @{@"width":@(width),@"height":@(height)};
    }
    return problem(@"Unknown Mac window command.");
}
@end

void *pb_create(void) { return (__bridge_retained void *)[PBSession new]; }
void pb_destroy(void *session) {
    PBSession *owner = (__bridge_transfer PBSession *)session;
    [owner shutdown];
}
char *pb_command(void *session, const char *cmd, int64_t slot, const char *arg) {
    @autoreleasepool {
        if (!NSThread.isMainThread) return NULL;
        NSDictionary *result = [(__bridge PBSession *)session command:@(cmd) slot:@(slot) argument:@(arg)];
        NSData *json = [NSJSONSerialization dataWithJSONObject:result options:0 error:nil];
        if (!json) return NULL;
        return strndup(json.bytes, json.length);
    }
}
void pb_free(char *value) { free(value); }
