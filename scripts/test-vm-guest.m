// Runs inside the test VM: reports Desktops and windows, moves an app's windows, adds displays and clicks.
//
//   vm-guest list                  each display with its Desktops, then every window and its Space
//   vm-guest assign PID SPACE      moves all of an app's windows to a Space, without Spacetile
//   vm-guest displays N            adds N virtual displays until killed
//   vm-guest click X Y             clicks a point on any display (needs permission: use `test-vm term`)
//   vm-guest move X Y              moves the pointer (the same)
//   vm-guest trust                 asks for that permission
#import <Cocoa/Cocoa.h>

extern int SLSMainConnectionID(void);
extern CFArrayRef SLSCopyManagedDisplaySpaces(int connection);
extern CFArrayRef SLSCopySpacesForWindows(int connection, int mask, CFArrayRef windows);
extern CGError SLSProcessAssignToSpace(int connection, pid_t pid, uint64_t space);

// CoreGraphics' private virtual displays. Virtualization attaches one display at most to a macOS VM
@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(uint32_t)width height:(uint32_t)height refreshRate:(double)rate;
@end
@interface CGVirtualDisplaySettings : NSObject
@property(nonatomic, strong) NSArray *modes;
@end
@interface CGVirtualDisplayDescriptor : NSObject
@property(nonatomic, strong) dispatch_queue_t queue;
@property(nonatomic, copy) NSString *name;
@property(nonatomic) uint32_t maxPixelsWide, maxPixelsHigh, productID, vendorID, serialNum;
@property(nonatomic) CGSize sizeInMillimeters;
@end
@interface CGVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings;
@end

static void list(void) {
    int connection = SLSMainConnectionID();
    for (NSDictionary *display in CFBridgingRelease(SLSCopyManagedDisplaySpaces(connection))) {
        NSString *spaces = [[display[@"Spaces"] valueForKeyPath:@"id64"] componentsJoinedByString:@" "];
        printf("display %s showing %s of %s\n", [display[@"Display Identifier"] UTF8String],
               [[display[@"Current Space"][@"id64"] description] UTF8String], spaces.UTF8String);
    }
    CGDirectDisplayID ids[8];
    uint32_t count = 0;
    CGGetActiveDisplayList(8, ids, &count);
    for (uint32_t i = 0; i < count; i++) {
        CGRect r = CGDisplayBounds(ids[i]);
        printf("screen %u at %.0f,%.0f %.0fx%.0f\n", ids[i], r.origin.x, r.origin.y, r.size.width, r.size.height);
    }
    for (NSDictionary *window in CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionAll | kCGWindowListExcludeDesktopElements, 0))) {
        if ([window[@"kCGWindowLayer"] intValue]) continue;
        NSArray *spaces = CFBridgingRelease(SLSCopySpacesForWindows(connection, 7, (__bridge CFArrayRef)@[window[@"kCGWindowNumber"]]));
        if (!spaces.count) continue;
        CGRect r;
        CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)window[@"kCGWindowBounds"], &r);
        printf("%d pid %d %s space %s at %.0f,%.0f %.0fx%.0f\n", [window[@"kCGWindowNumber"] intValue], [window[@"kCGWindowOwnerPID"] intValue],
               [window[@"kCGWindowOwnerName"] UTF8String], [spaces componentsJoinedByString:@","].UTF8String,
               r.origin.x, r.origin.y, r.size.width, r.size.height);
    }
}

static void addDisplays(int count) {
    NSMutableArray *kept = [NSMutableArray array];
    for (int i = 0; i < count; i++) {
        CGVirtualDisplayDescriptor *descriptor = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
        descriptor.queue = dispatch_get_main_queue();
        descriptor.name = [NSString stringWithFormat:@"Test Display %d", i + 2];
        descriptor.maxPixelsWide = 1440;
        descriptor.maxPixelsHigh = 900;
        descriptor.sizeInMillimeters = CGSizeMake(518, 324);
        // The same each time, so macOS remembers the display's Desktops and place
        descriptor.vendorID = 0x5354;
        descriptor.productID = 0x2700 + i;
        descriptor.serialNum = i + 1;
        CGVirtualDisplaySettings *settings = [NSClassFromString(@"CGVirtualDisplaySettings") new];
        settings.modes = @[[[NSClassFromString(@"CGVirtualDisplayMode") alloc] initWithWidth:1440 height:900 refreshRate:60]];
        CGVirtualDisplay *display = [[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:descriptor];
        if ([display applySettings:settings]) [kept addObject:display];
    }
    CFRunLoopRun();
    [kept removeAllObjects];
}

static void mouse(CGEventType type, CGPoint point) {
    CGEventRef event = CGEventCreateMouseEvent(NULL, type, point, kCGMouseButtonLeft);
    CGEventPost(kCGHIDEventTap, event);
    CFRelease(event);
    usleep(60000);
}

int main(int count, char **arguments) {
    @autoreleasepool {
        NSString *command = count > 1 ? @(arguments[1]) : @"list";
        if ([command isEqual:@"list"]) {
            list();
        } else if ([command isEqual:@"assign"] && count == 4) {
            SLSProcessAssignToSpace(SLSMainConnectionID(), atoi(arguments[2]), atoll(arguments[3]));
            usleep(300000);
            SLSProcessAssignToSpace(SLSMainConnectionID(), atoi(arguments[2]), 0);
        } else if ([command isEqual:@"displays"] && count == 3) {
            addDisplays(atoi(arguments[2]));
        } else if ([command isEqual:@"trust"]) {
            puts(AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)@{(__bridge id)kAXTrustedCheckOptionPrompt: @YES}) ? "allowed" : "not allowed yet");
        } else if (([command isEqual:@"click"] || [command isEqual:@"move"]) && count == 4) {
            CGPoint point = CGPointMake(atof(arguments[2]), atof(arguments[3]));
            mouse(kCGEventMouseMoved, point);
            if ([command isEqual:@"move"]) return 0;
            usleep(400000);
            mouse(kCGEventLeftMouseDown, point);
            mouse(kCGEventLeftMouseUp, point);
        } else {
            fputs("vm-guest list | assign PID SPACE | displays N | click X Y | move X Y | trust\n", stderr);
            return 2;
        }
    }
    return 0;
}
