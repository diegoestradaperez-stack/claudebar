// Renders the mascot in every state and animation frame to a single PNG, so
// the artwork can be reviewed without waiting for a live session to happen to
// be in each state.
//
//   clang -fobjc-arc -framework AppKit src/CBModels.m src/CBMascotView.m \
//       tools/mascot_preview.m -o build/mascot-preview
//   ./build/mascot-preview build/mascot-sheet.png
#import <AppKit/AppKit.h>
#import "../src/CBMascotView.h"

static const CGFloat kCell = 54.0;
static const CGFloat kCellH = 30.0;
static const CGFloat kScale = 4.0;
static const NSInteger kFrames = 12;

int main(int argc, const char *argv[]) { @autoreleasepool {
    NSString *out = argc > 1 ? @(argv[1]) : @"mascot-sheet.png";

    NSArray *states = @[@(CBActivityStateTool), @(CBActivityStateThinking),
                        @(CBActivityStateIdle), @(CBActivityStateUnknown)];
    NSArray *labels = @[@"TOOL (typing)", @"THINKING", @"IDLE", @"NO SESSION"];

    CGFloat labelW = 150;
    NSSize sheet = NSMakeSize(labelW + kCell * kScale * kFrames,
                              kCellH * kScale * states.count);

    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
        initWithBitmapDataPlanes:NULL
                      pixelsWide:(NSInteger)sheet.width
                      pixelsHigh:(NSInteger)sheet.height
                   bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
                  colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];

    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:
        [NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];

    // Touch Bar background.
    [[NSColor blackColor] setFill];
    NSRectFill(NSMakeRect(0, 0, sheet.width, sheet.height));

    for (NSUInteger s = 0; s < states.count; s++) {
        CBActivityState state = (CBActivityState)[states[s] integerValue];
        CGFloat rowY = sheet.height - (s + 1) * kCellH * kScale;

        [labels[s] drawAtPoint:NSMakePoint(8, rowY + kCellH * kScale / 2 - 7)
                withAttributes:@{
            NSFontAttributeName: [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold],
            NSForegroundColorAttributeName: NSColor.whiteColor,
        }];

        for (NSInteger f = 0; f < kFrames; f++) {
            CBMascotView *view =
                [[CBMascotView alloc] initWithFrame:NSMakeRect(0, 0, kCell, kCellH)];
            // Drive frames deterministically instead of waiting on the timer.
            [view setAnimating:NO];
            view.state = state;
            for (NSInteger i = 0; i < f; i++) {
                [view performSelector:@selector(advanceFrame)];
            }

            NSRect cell = NSMakeRect(labelW + f * kCell * kScale, rowY,
                                     kCell * kScale, kCellH * kScale);
            // Faint separator so frames are distinguishable.
            [[NSColor colorWithWhite:1.0 alpha:0.08] setStroke];
            [NSBezierPath strokeRect:cell];

            NSBitmapImageRep *cellRep =
                [view bitmapImageRepForCachingDisplayInRect:view.bounds];
            [view cacheDisplayInRect:view.bounds toBitmapImageRep:cellRep];
            [NSGraphicsContext currentContext].imageInterpolation =
                NSImageInterpolationNone;
            [cellRep drawInRect:cell fromRect:view.bounds
                      operation:NSCompositingOperationSourceOver fraction:1.0
                 respectFlipped:YES hints:nil];
        }
    }

    [NSGraphicsContext restoreGraphicsState];
    [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}]
        writeToFile:out atomically:YES];
    printf("wrote %s (%.0fx%.0f)\n", out.UTF8String, sheet.width, sheet.height);
    return 0;
}}
