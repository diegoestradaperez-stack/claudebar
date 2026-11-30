// The animated Claude Code mascot that sits at the left of the Touch Bar.
//
// The character reacts to what the session is doing: it pulls out a laptop and
// types while a tool is running, looks up and thinks between turns, closes the
// laptop when idle, and dozes when no session is live.
#import <AppKit/AppKit.h>
#import "CBModels.h"

NS_ASSUME_NONNULL_BEGIN

@interface CBMascotView : NSView

/// Drives the pose. Setting it starts or stops the animation as needed.
@property (nonatomic) CBActivityState state;

/// Stops the timer when the bar is collapsed, so a hidden mascot costs nothing.
- (void)setAnimating:(BOOL)animating;

/// Steps the animation by one frame. Normally driven by an internal timer;
/// exposed so the preview harness can render frames deterministically.
- (void)advanceFrame;

@end

NS_ASSUME_NONNULL_END
