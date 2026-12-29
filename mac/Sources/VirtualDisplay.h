#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

/// A software monitor. Uses CGVirtualDisplay, which Apple ships but does not document,
/// so every call is looked up at runtime and failure is reported as nil.
@interface VirtualDisplay : NSObject
@property(readonly) CGDirectDisplayID displayID;
- (nullable instancetype)initWithName:(nonnull NSString *)name serial:(uint32_t)serial
                                width:(uint32_t)width height:(uint32_t)height
                                  fps:(double)fps retina:(BOOL)retina;
@end
