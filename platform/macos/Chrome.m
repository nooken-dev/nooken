#import "Window.h"
#import <spawn.h>
#import <sys/wait.h>
#import <crt_externs.h>

// Chrome discards ordinary mouse motion over an inactive renderer. Use a
// private DevTools pipe for hover in the game-owned browser only. Typing,
// clicks, wheel, drags, and every existing Mac window stay on the Mac path.
typedef void (^Reply)(NSDictionary *);

@implementation PBChrome {
    NSFileHandle *_writer;
    NSFileHandle *_reader;
    dispatch_queue_t _output;
    NSMutableData *_buffer;
    NSMutableDictionary<NSNumber *, Reply> *_callbacks;
    NSMutableDictionary<NSString *, NSString *> *_pages;
    NSUInteger _serial;
    NSString *_session;
    CGRect _bounds;
    CGPoint _point;
    int _mods;
    CGFloat _width, _height;
    BOOL _inside, _sending, _pending;
    NSTimer *_timer;
    BOOL _scanning;
    NSDictionary *_test;
}

+ (NSURL *)profileDirectory {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *root = [fm URLForDirectory:NSApplicationSupportDirectory inDomain:NSUserDomainMask
                   appropriateForURL:nil create:YES error:nil];
    NSURL *directory = [root URLByAppendingPathComponent:@"Nooken Chrome" isDirectory:YES];
    NSURL *previous = [root URLByAppendingPathComponent:@"Landside Chrome" isDirectory:YES];
    if (![fm fileExistsAtPath:directory.path] && [fm fileExistsAtPath:previous.path]) {
        directory = previous;
    }
    if (!directory || ![fm createDirectoryAtURL:directory withIntermediateDirectories:YES
            attributes:@{NSFilePosixPermissions:@0700} error:nil]) return nil;
    NSNumber *link = nil;
    if (![directory getResourceValue:&link forKey:NSURLIsSymbolicLinkKey error:nil] || link.boolValue) return nil;
    return directory;
}

- (BOOL)start:(NSURL *)app page:(NSURL *)page {
    NSBundle *bundle = [NSBundle bundleWithURL:app];
    if (_pid || ![bundle.bundleIdentifier isEqual:@"com.google.Chrome"] || !bundle.executableURL) return NO;
    NSArray *args = NSProcessInfo.processInfo.arguments;
    _testing = [args containsObject:@"--verify-mac-window"] && [args containsObject:@"--youtube-hover"];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *directory = nil;
    if (_testing) {
        NSString *name = [@"puffin-chrome-check-" stringByAppendingString:NSUUID.UUID.UUIDString];
        directory = [fm.temporaryDirectory URLByAppendingPathComponent:name isDirectory:YES];
        NSLog(@"Chrome test directory %@",directory.path);
        if (![fm createDirectoryAtURL:directory withIntermediateDirectories:NO
                attributes:@{NSFilePosixPermissions:@0700} error:nil]) return NO;
    } else directory = [PBChrome profileDirectory];
    if (!directory) return NO;
    NSString *profile = [@"--user-data-dir=" stringByAppendingString:directory.path];
    const char *arguments[] = {bundle.executablePath.fileSystemRepresentation, profile.fileSystemRepresentation,
        "--remote-debugging-pipe","--no-first-run","--no-default-browser-check",
        "--no-startup-window", _testing ? "--mute-audio" : NULL, NULL};

    // The child receives only its standard streams and the two pipe ends.
    NSPipe *commands = [NSPipe pipe], *replies = [NSPipe pipe];
    int input = fcntl(commands.fileHandleForReading.fileDescriptor,F_DUPFD_CLOEXEC,5);
    int output = fcntl(replies.fileHandleForWriting.fileDescriptor,F_DUPFD_CLOEXEC,5);
    int fd = commands.fileHandleForWriting.fileDescriptor;
    if (input < 0 || output < 0 || fcntl(fd,F_SETNOSIGPIPE,1) != 0) {
        if (input >= 0) close(input);
        if (output >= 0) close(output);
        return NO;
    }
    posix_spawn_file_actions_t actions;
    posix_spawnattr_t attr;
    posix_spawn_file_actions_init(&actions);
    posix_spawnattr_init(&attr);
    int error = posix_spawnattr_setflags(&attr,POSIX_SPAWN_CLOEXEC_DEFAULT);
    for (int i=0; !error && i<3; ++i)
        error = posix_spawn_file_actions_addopen(&actions,i,"/dev/null",O_RDWR,0);
    if (!error) error = posix_spawn_file_actions_adddup2(&actions,input,3);
    if (!error) error = posix_spawn_file_actions_adddup2(&actions,output,4);
    pid_t pid = 0;
    if (!error) error = posix_spawn(&pid,arguments[0],&actions,&attr,(char *const *)arguments,*_NSGetEnviron());
    posix_spawn_file_actions_destroy(&actions);
    posix_spawnattr_destroy(&attr);
    close(input);
    close(output);
    if (error) return NO;
    _pid = pid;
    _writer = commands.fileHandleForWriting;
    _reader = replies.fileHandleForReading;
    [commands.fileHandleForReading closeFile];
    [replies.fileHandleForWriting closeFile];
    _output = dispatch_queue_create("local.puffinbay.chrome",DISPATCH_QUEUE_SERIAL);
    _buffer = [NSMutableData data];
    _callbacks = [NSMutableDictionary dictionary];
    _pages = [NSMutableDictionary dictionary];
    __weak PBChrome *weak = self;
    _reader.readabilityHandler = ^(NSFileHandle *f) {
        NSData *data = f.availableData;
        if (!data.length) f.readabilityHandler = nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (data.length) [weak receive:data];
            else [weak stop];
        });
    };
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
        while (waitpid(pid,NULL,0) < 0 && errno == EINTR) {}
        dispatch_async(dispatch_get_main_queue(), ^{ [weak stop]; });
    });
    _timer = [NSTimer scheduledTimerWithTimeInterval:_testing ? .12 : .30 repeats:YES
        block:^(NSTimer *timer){ (void)timer; [weak scan]; }];
    [self openWindow:page];
    return YES;
}

- (void)send:(NSString *)method args:(NSDictionary *)params session:(NSString *)session reply:(Reply)reply {
    if (!_writer) return;
    NSNumber *key = @(++_serial);
    NSMutableDictionary *msg = [@{@"id":key,@"method":method,@"params":params} mutableCopy];
    if (session) msg[@"sessionId"] = session;
    NSMutableData *bytes = [[NSJSONSerialization dataWithJSONObject:msg options:0 error:nil] mutableCopy];
    if (!bytes) return;
    [bytes appendBytes:"" length:1];
    if (reply) _callbacks[key] = [reply copy];
    NSFileHandle *out = _writer;
    dispatch_async(_output, ^{ [out writeData:bytes error:nil]; });
}

- (void)receive:(NSData *)data {
    if (!_writer) return;
    [_buffer appendData:data];
    if (_buffer.length > 4194304) { [self stop]; return; }
    size_t start = 0;
    const char *bytes = _buffer.bytes;
    while (start < _buffer.length) {
        const char *end = memchr(bytes+start,0,_buffer.length-start);
        if (!end) break;
        NSData *part = [NSData dataWithBytes:bytes+start length:end-(bytes+start)];
        start = end-bytes+1;
        NSDictionary *msg = [NSJSONSerialization JSONObjectWithData:part options:0 error:nil];
        NSNumber *key = msg[@"id"];
        if (!key) continue;
        Reply callback = _callbacks[key];
        [_callbacks removeObjectForKey:key];
        if (callback) callback(msg[@"result"]);
    }
    if (start) [_buffer replaceBytesInRange:NSMakeRange(0,start) withBytes:NULL length:0];
}

- (void)openWindow:(NSURL *)page {
    [self send:@"Target.createTarget" args:@{@"url":page.absoluteString ?: @"chrome://newtab/",
        @"newWindow":@YES,@"background":@YES,@"width":@990,@"height":@690,@"left":@112,@"top":@74} session:nil reply:nil];
}

- (void)scan {
    if (_scanning || !_writer || (!_inside && !_testing)) return;
    _scanning = YES;
    __weak PBChrome *weak = self;
    [self send:@"Target.getTargets" args:@{@"filter":@[@{@"type":@"page"}]} session:nil reply:^(NSDictionary *reply) {
        PBChrome *s = weak;
        if (!s) return;
        s->_scanning = NO;
        NSMutableSet *alive = [NSMutableSet set];
        for (NSDictionary *item in reply[@"targetInfos"]) {
            NSString *key = item[@"targetId"];
            if (!key || ![item[@"type"] isEqual:@"page"]) continue;
            [alive addObject:key];
            NSString *session = s->_pages[key];
            if (session.length) {
                [s measure:key session:session];
            } else if (!session) {
                s->_pages[key] = @"";
                [s send:@"Target.attachToTarget" args:@{@"targetId":key,@"flatten":@YES}
                   session:nil reply:^(NSDictionary *result) {
                    PBChrome *current = weak;
                    if (!current) return;
                    NSString *sid = result[@"sessionId"];
                    if (!sid) { [current->_pages removeObjectForKey:key]; return; }
                    current->_pages[key] = sid;
                    [current measure:key session:sid];
                }];
            }
        }
        for (NSString *key in s->_pages.allKeys) {
            if ([alive containsObject:key]) continue;
            if ([s->_session isEqual:s->_pages[key]]) s->_session = nil;
            [s->_pages removeObjectForKey:key];
        }
    }];
}

// No page content is needed for ordinary browsing. Use the visible tab's
// viewport dimensions to exclude browser controls and account for zoom.
- (void)measure:(NSString *)key session:(NSString *)session {
    NSString *expression = @"document.hidden ? null : [screenX,screenY,outerWidth,outerHeight,innerWidth,innerHeight]";
    __weak PBChrome *weak = self;
    [self send:@"Runtime.evaluate" args:@{@"expression":expression,@"returnByValue":@YES}
       session:session reply:^(NSDictionary *reply) {
        PBChrome *s = weak;
        if (!s || ![s->_pages[key] isEqual:session]) return;
        NSArray *rect = reply[@"result"][@"value"];
        if (!reply) [s->_pages removeObjectForKey:key];
        BOOL valid = [rect isKindOfClass:NSArray.class] && rect.count == 6;
        if (valid) for (id n in rect) if (![n isKindOfClass:NSNumber.class]) valid = NO;
        if (valid && !CGRectIsEmpty(s->_bounds)) {
            CGRect f = s->_bounds;
            valid = fabs([rect[0] doubleValue]-f.origin.x) <= 2 && fabs([rect[1] doubleValue]-f.origin.y) <= 2 &&
                    fabs([rect[2] doubleValue]-f.size.width) <= 2 && fabs([rect[3] doubleValue]-f.size.height) <= 2;
        }
        if (!valid) {
            if ([s->_session isEqual:session]) s->_session = nil;
            return;
        }
        BOOL changed = ![session isEqual:s->_session];
        s->_session = session;
        s->_width = [rect[4] doubleValue];
        s->_height = [rect[5] doubleValue];
        if (s->_testing) [s observeTest:session bounds:rect];
        if (changed && s->_inside) s->_pending = YES;
        [s flush];
    }];
}

- (void)flush {
    if (!_pending || _sending || !_session || !_writer || CGRectIsEmpty(_bounds)) return;
    _pending = NO;
    CGFloat scale = _width / _bounds.size.width;
    CGFloat x = _point.x * scale, y = _height - (_bounds.size.height-_point.y)*scale;
    if (!_inside || x < 0 || y < 0 || x >= _width || y >= _height) x = y = -1;
    _sending = YES;
    __weak PBChrome *weak = self;
    [self send:@"Input.dispatchMouseEvent" args:@{@"type":@"mouseMoved",@"x":@(x),@"y":@(y),
        @"button":@"none",@"buttons":@0,@"modifiers":@(_mods)}
       session:_session reply:^(NSDictionary *result) {
        PBChrome *s = weak;
        if (!s) return;
        (void)result;
        s->_sending = NO;
        [s flush];
    }];
}
- (void)move:(CGPoint)point frame:(CGRect)frame modifiers:(int)mods {
    if (!_pid || CGRectIsEmpty(frame)) return;
    if (!CGRectEqualToRect(_bounds,frame)) {
        [self leave];
        _bounds = frame;
        _session = nil;
    }
    _inside = YES;
    _point = point;
    _mods = mods;
    _pending = YES;
    if (!_session) [self scan];
    [self flush];
}

- (void)leave {
    if (!_inside) return;
    _inside = NO;
    _pending = NO;
    if (_session) [self send:@"Input.dispatchMouseEvent" args:@{@"type":@"mouseMoved",
        @"x":@-1,@"y":@-1,@"button":@"none",@"buttons":@0} session:_session reply:nil];
    _session = nil;
}

- (void)stop {
    if (!_pid) return;
    _pid = 0;
    [_timer invalidate];
    _reader.readabilityHandler = nil;
    _reader = nil;
    _writer = nil;
    [_callbacks removeAllObjects];
    [_pages removeAllObjects];
}

// The signed diagnostic uses a disposable profile and observes the public
// YouTube player. There is no general-purpose script interface to the game.
- (void)observeTest:(NSString *)session bounds:(NSArray *)rect {
    if (!_testing) return;
    NSString *js =
        @"(()=>{if(location.hostname!=='www.youtube.com')return null;"
        "const p=document.querySelector('#movie_player'),g=p?.querySelector('.ytp-settings-button'),"
        "v=p?.querySelector('video'),m=p?.querySelector('.ytp-settings-menu');if(!g||!v)return null;"
        "const r=g.getBoundingClientRect(),b=p.getBoundingClientRect();"
        "return {id:p.getVideoData?.()?.video_id||'',ad:p.classList.contains('ad-showing'),"
        "gear:[r.x+r.width/2,r.y+r.height/2],center:[b.x+b.width/2,b.y+b.height/2],"
        "menu:!!m&&m.checkVisibility()&&m.offsetHeight>0,over:g.matches(':hover'),"
        "playing:!v.paused,time:v.currentTime,scroll:scrollY,frames:v.getVideoPlaybackQuality().totalVideoFrames}})()";
    __weak PBChrome *weak = self;
    [self send:@"Runtime.evaluate" args:@{@"expression":js,@"returnByValue":@YES} session:session
       reply:^(NSDictionary *result) {
        PBChrome *s = weak;
        id value = result[@"result"][@"value"];
        if (!s || ![value isKindOfClass:NSDictionary.class]) return;
        NSMutableDictionary *probe = [value mutableCopy];
        probe[@"viewport"] = rect;
        s->_test = probe;
    }];
}

- (NSDictionary *)testState { return _testing ? (_test ?: @{}) : @{}; }
@end
