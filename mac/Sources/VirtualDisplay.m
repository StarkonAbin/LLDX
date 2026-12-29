#import "VirtualDisplay.h"

@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(uint32_t)w height:(uint32_t)h refreshRate:(double)r;
@end
@interface CGVirtualDisplaySettings : NSObject
@property(retain) NSArray *modes;
@property uint32_t hiDPI;
@end
@interface CGVirtualDisplayDescriptor : NSObject
@property(retain) dispatch_queue_t queue;
@property(retain) NSString *name;
@property uint32_t maxPixelsWide, maxPixelsHigh, productID, vendorID, serialNum;
@property CGSize sizeInMillimeters;
@end
@interface CGVirtualDisplay : NSObject
@property(readonly) CGDirectDisplayID displayID;
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)d;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)s;
@end

@implementation VirtualDisplay { CGVirtualDisplay *_display; }

- (instancetype)initWithName:(NSString *)name serial:(uint32_t)serial
                       width:(uint32_t)width height:(uint32_t)height
                         fps:(double)fps retina:(BOOL)retina {
    if (!(self = [super init])) return nil;
    Class D = NSClassFromString(@"CGVirtualDisplayDescriptor"), S = NSClassFromString(@"CGVirtualDisplaySettings"),
          M = NSClassFromString(@"CGVirtualDisplayMode"), V = NSClassFromString(@"CGVirtualDisplay");
    if (!D || !S || !M || !V) return nil;
    @try {
        CGVirtualDisplayDescriptor *d = [D new];
        d.queue = dispatch_get_main_queue();
        d.name = name;
        d.maxPixelsWide = width;
        d.maxPixelsHigh = height;
        // Physical size only affects how macOS picks defaults; assume about 110 dpi.
        d.sizeInMillimeters = CGSizeMake(width * 25.4 / 110, height * 25.4 / 110);
        d.vendorID = 0xCAB1;
        d.productID = 0x0001;
        d.serialNum = serial; // Stable per device, so macOS remembers the arrangement.
        _display = [[V alloc] initWithDescriptor:d];
        if (!_display) return nil;
        CGVirtualDisplaySettings *s = [S new];
        s.hiDPI = retina;
        uint32_t k = retina ? 2 : 1;
        s.modes = @[ [[M alloc] initWithWidth:width / k height:height / k refreshRate:fps] ];
        if (![_display applySettings:s] || !_display.displayID) return nil;
    } @catch (NSException *e) {
        NSLog(@"Virtual display failed: %@", e);
        return nil;
    }
    return self;
}
- (CGDirectDisplayID)displayID { return _display.displayID; }
@end
