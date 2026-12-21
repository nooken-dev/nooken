#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>

// AppKit normally consumes a click on a background web view just to activate
// the app. A click sent to this process by Puffin Bay never activates it.
static BOOL fromGame(NSEvent *event) {
    CGEventRef cg = event.CGEvent;
    if (NSApp.active || !cg) return NO;
    pid_t pid = (pid_t)CGEventGetIntegerValueField(cg, kCGEventSourceUnixProcessID);
    if (pid <= 0 || pid == getpid()) return NO;
    NSRunningApplication *sender = [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
    return sender.active && [sender.bundleIdentifier isEqual:@"local.puffinbay.macpreview"];
}

@interface BrowserView : WKWebView
@end
@implementation BrowserView
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    return fromGame(event) || [super acceptsFirstMouse:event];
}
@end

@interface Browser : NSObject <NSApplicationDelegate, WKNavigationDelegate>
@end
@implementation Browser {
    NSWindow *_window;
    WKWebView *_web;
    NSButton *_back, *_forward;
    NSTextField *_site;
    NSString *_home;
}

- (NSButton *)button:(NSString *)name symbol:(NSString *)symbol action:(SEL)action {
    NSImage *image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:name];
    NSButton *button = [NSButton buttonWithImage:image target:self action:action];
    button.toolTip = name;
    button.bezelStyle = NSBezelStyleToolbar;
    [button.widthAnchor constraintEqualToConstant:32].active = YES;
    return button;
}

- (void)applicationDidFinishLaunching:(NSNotification *)note {
    NSBundle *bundle = NSBundle.mainBundle;
    _home = [NSString stringWithContentsOfURL:[bundle URLForResource:@"Home" withExtension:@"html"]
        encoding:NSUTF8StringEncoding error:nil];
    if (!_home) { [NSApp terminate:nil]; return; }
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,840,540)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable |
                  NSWindowStyleMaskMiniaturizable backing:NSBackingStoreBuffered defer:NO];
    _window.releasedWhenClosed = NO;
    _window.contentMinSize = NSMakeSize(380,280);
    _window.title = [bundle objectForInfoDictionaryKey:@"CFBundleName"];
    [_window center];
    NSView *content = _window.contentView;
    _back = [self button:@"Back" symbol:@"chevron.left" action:@selector(back:)];
    _forward = [self button:@"Forward" symbol:@"chevron.right" action:@selector(forward:)];
    _site = [NSTextField labelWithString:@""];
    _site.font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
    _site.lineBreakMode = NSLineBreakByTruncatingTail;
    _site.alignment = NSTextAlignmentCenter;
    [_site setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    [_site setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *bar = [NSStackView stackViewWithViews:@[_back, _forward,
        [self button:@"Reload" symbol:@"arrow.clockwise" action:@selector(reload:)], _site,
        [self button:@"Search or enter a web address" symbol:@"plus" action:@selector(home:)]]];
    bar.spacing = 4;
    bar.distribution = NSStackViewDistributionFill;
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:bar];
    WKWebViewConfiguration *config = [WKWebViewConfiguration new];
    config.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
    _web = [[BrowserView alloc] initWithFrame:NSZeroRect configuration:config];
    _web.translatesAutoresizingMaskIntoConstraints = NO;
    _web.navigationDelegate = self;
    [content addSubview:_web];
    [NSLayoutConstraint activateConstraints:@[
        [bar.topAnchor constraintEqualToAnchor:content.topAnchor],
        [bar.heightAnchor constraintEqualToConstant:40],
        [bar.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:8],
        [bar.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-8],
        [_web.topAnchor constraintEqualToAnchor:bar.bottomAnchor],
        [_web.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
        [_web.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [_web.trailingAnchor constraintEqualToAnchor:content.trailingAnchor]
    ]];
    for (NSString *key in @[@"title",@"URL",@"canGoBack",@"canGoForward"])
        [_web addObserver:self forKeyPath:key options:NSKeyValueObservingOptionNew context:NULL];
    [self home:nil];
    [_window makeFirstResponder:_web];
    [_window makeKeyAndOrderFront:nil];
}

- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object change:(NSDictionary *)change context:(void *)ctx {
    _window.title = _web.title.length ? _web.title : [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleName"];
    NSURL *url = _web.URL;
    _site.stringValue = url.host.length ? [NSString stringWithFormat:@"%@://%@",url.scheme,url.host] : @"Puffin Browser";
    _back.enabled = _web.canGoBack;
    _forward.enabled = _web.canGoForward;
}

- (void)home:(id)sender { [_web loadHTMLString:_home baseURL:nil]; [_window makeFirstResponder:_web]; }
- (void)back:(id)sender { [_web goBack]; }
- (void)forward:(id)sender { [_web goForward]; }
- (void)reload:(id)sender { if (_web.URL.host.length) [_web reload]; else [self home:sender]; }

- (void)webView:(WKWebView *)view decidePolicyForNavigationAction:(WKNavigationAction *)action
        decisionHandler:(void (^)(WKNavigationActionPolicy))reply {
    NSURL *url = action.request.URL;
    BOOL web = [@[@"https",@"http"] containsObject:url.scheme.lowercaseString] && url.host.length && !url.user && !url.password;
    BOOL blank = [url.absoluteString isEqual:@"about:blank"];
    if (web && !action.targetFrame) {
        reply(WKNavigationActionPolicyCancel);
        if (action.navigationType == WKNavigationTypeLinkActivated) [view loadRequest:action.request];
        return;
    }
    reply((web || blank) ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app { return YES; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        __attribute__((objc_precise_lifetime)) Browser *browser = [Browser new];
        NSApp.delegate = browser;
        [NSApp run];
    }
    return 0;
}
