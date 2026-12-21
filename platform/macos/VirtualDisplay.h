#import <Cocoa/Cocoa.h>

// Session-local extended display. The last window leaving releases it.
@interface PBVirtualDisplay : NSObject
@property(nonatomic, readonly) CGDirectDisplayID identifier;
@property(nonatomic, readonly) CGRect bounds;
@property(nonatomic, readonly) CGRect workArea;
+ (instancetype)create;
- (BOOL)ready;
@end
