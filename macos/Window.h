#import <Cocoa/Cocoa.h>
#import "VirtualDisplay.h"
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#import <ApplicationServices/ApplicationServices.h>

// The desktop uses real AppKit windows. Only the separate screen picker
// creates PBFeeds or delivers synthetic input.
@interface PBMacDesktop : NSObject
- (NSDictionary *)sync:(NSInteger)mode;
- (NSDictionary *)diagnostic:(BOOL)openPicker;
- (NSDictionary *)list;
- (NSDictionary *)select:(NSString *)token placement:(NSInteger)placement;
- (NSDictionary *)open:(NSURL *)url page:(NSURL *)page placement:(NSInteger)placement;
- (void)shutdown;
@end

// Only the Chrome process launched by this instance of the game owns
// these pipes. A regular Chrome window still uses the normal Mac path.
@interface PBChrome : NSObject
+ (NSURL *)profileDirectory;
@property(nonatomic, readonly) pid_t pid;
@property(nonatomic, readonly) BOOL testing;
- (BOOL)start:(NSURL *)app page:(NSURL *)page;
- (void)openWindow:(NSURL *)page;
- (void)move:(CGPoint)point frame:(CGRect)frame modifiers:(int)mods;
- (void)leave;
- (void)stop;
- (NSDictionary *)testState;
@end

// PBWindow instances are issued only from the shareable window list. A new
// process or a reused window number gets a new, session-local token.
@interface PBWindow : NSObject
@property(nonatomic, strong) SCWindow *source;
@property(nonatomic, strong) NSRunningApplication *app;
@property(nonatomic, weak) PBChrome *chrome;
@property(nonatomic, copy) NSString *token;
@property(nonatomic, readonly) NSDictionary *descriptionForPicker;
@property(nonatomic, readonly) BOOL valid;
@end

@interface PBWindow (Accessibility)
- (AXUIElementRef)copyElement CF_RETURNS_RETAINED;
- (AXUIElementRef)copyElementForFrame:(CGRect)expected CF_RETURNS_RETAINED;
@end

@interface PBFeed : NSObject <SCStreamOutput, SCStreamDelegate>
@property(nonatomic, strong) PBWindow *target;
@property(nonatomic, strong) PBVirtualDisplay *appDisplay;
@property(nonatomic, strong) id appWindow;
@property(nonatomic) CGRect returnFrame;
@property(nonatomic) BOOL movedToDisplay;
@property(nonatomic, strong) SCStream *stream;
@property(nonatomic, copy) NSString *failure;
@property(nonatomic) CGSize pointSize;
@property(nonatomic) CGSize pixels;
@property(nonatomic) uint64_t delivered;
@property(nonatomic) BOOL resizable;
@property(nonatomic) BOOL paused;
@property(nonatomic) BOOL closed;
@property(nonatomic, strong) NSMutableSet<NSNumber *> *keys;
@property(nonatomic) int held;
@property(nonatomic) CGPoint lastPoint;
@property(nonatomic) BOOL hovering;
@property(nonatomic) CGRect inputFrame;
@property(nonatomic, strong) id resizeElement;
@property(nonatomic) CGSize pendingSize;
@property(nonatomic) BOOL resizeBusy;
@property(nonatomic) CFTimeInterval resizedAt;
- (void)start;
- (void)updateSize;
- (void)stop;
- (void)applyFrame:(CGRect)frame;
- (CVPixelBufferRef)takeFrame:(int64_t *)info since:(int64_t)previous CF_RETURNS_RETAINED;
- (NSDictionary *)snapshot:(NSNumber *)slot;
@end

@interface PBFeed (Input)
- (NSString *)moveToDisplay:(PBVirtualDisplay *)display;
- (void)returnToMac;
- (BOOL)selectWindow;
- (void)releaseInput;
- (void)leavePointer;
- (BOOL)resizeTo:(CGSize)pixels;
@end

@interface PBSession : NSObject
@property(nonatomic, strong) NSMutableDictionary<NSNumber *,PBFeed *> *feeds;
@property(nonatomic) int64_t active;
- (PBFeed *)keyboardTarget:(int64_t)slot;
- (void)blur;
@end
