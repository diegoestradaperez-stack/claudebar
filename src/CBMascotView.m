#import "CBMascotView.h"

// Clawd — the mascot Claude Code shows at session start — rendered on the
// Touch Bar.
//
// The sprite table, frame interval and animation sequences below mirror the
// ones in the Claude Code CLI so the character moves the way it does in the
// terminal. Clawd is three rows of Unicode block glyphs: a head row whose
// corner glyphs change to steer the gaze, a solid body row, and a pair of
// feet. Hopping raises the arms and puffs "·" / "~" marks out to either side.

static const CGFloat kCBDesignWidth = 54.0;
static const CGFloat kCBDesignHeight = 30.0;

/// Matches the CLI's 60 ms per frame.
static const NSTimeInterval kCBFrameInterval = 0.060;

static const CGFloat kCBGlyphSize = 7.0;
static const CGFloat kCBRowHeight = 8.0;
/// The CLI bounces by a whole text row. A full row would overflow the 30pt
/// Touch Bar, so the hop here is half a row — same beat, scaled to fit.
static const CGFloat kCBBounce = 4.0;

static NSColor *CBClawdBody(void) {
    return [NSColor colorWithSRGBRed:0.851 green:0.467 blue:0.341 alpha:1.0];
}

#pragma mark - Pose table

typedef struct {
    __unsafe_unretained NSString *r1L;  // head row, left of the eyes
    __unsafe_unretained NSString *r1E;  // head row, the eye band
    __unsafe_unretained NSString *r1R;  // head row, right of the eyes
    __unsafe_unretained NSString *r2L;  // body row, left
    __unsafe_unretained NSString *r2R;  // body row, right
} CBClawdPose;

typedef NS_ENUM(NSInteger, CBClawdPoseID) {
    CBPoseDefault = 0,
    CBPoseLookLeft,
    CBPoseLookRight,
    CBPoseArmsUp,
};

static CBClawdPose CBPoseFor(CBClawdPoseID pose) {
    switch (pose) {
        case CBPoseLookLeft:  return (CBClawdPose){@" ▐", @"▟███▟", @"▌", @"▝▜", @"▛▘"};
        case CBPoseLookRight: return (CBClawdPose){@" ▐", @"▙███▙", @"▌", @"▝▜", @"▛▘"};
        case CBPoseArmsUp:    return (CBClawdPose){@"▗▟", @"▛███▜", @"▙▖", @" ▜", @"▛ "};
        case CBPoseDefault:
        default:              return (CBClawdPose){@" ▐", @"▛███▜", @"▌", @"▝▜", @"▛▘"};
    }
}

/// The body row's centre is a constant block run in every pose.
static NSString *const kCBBodyCore = @"█████";
/// The feet row never changes.
static NSString *const kCBFeet = @"▘▘ ▝▝";

#pragma mark - Animation sequences

typedef NS_ENUM(NSInteger, CBPoofMark) {
    CBPoofNone = 0,
    CBPoofDot,   // ·
    CBPoofWave,  // ~
};

typedef struct {
    CBClawdPoseID pose;
    CGFloat offset;    // 0 or 1 row of bounce
    CBPoofMark poof;
} CBClawdFrame;

// The CLI's hop: two puff frames, arms up for three, settle, then repeat.
static const CBClawdFrame kCBHopSequence[] = {
    {CBPoseDefault, 1, CBPoofDot},  {CBPoseDefault, 1, CBPoofWave},
    {CBPoseArmsUp,  0, CBPoofNone}, {CBPoseArmsUp,  0, CBPoofNone},
    {CBPoseArmsUp,  0, CBPoofNone}, {CBPoseDefault, 0, CBPoofNone},
    {CBPoseDefault, 1, CBPoofDot},  {CBPoseDefault, 1, CBPoofWave},
    {CBPoseArmsUp,  0, CBPoofNone}, {CBPoseArmsUp,  0, CBPoofNone},
    {CBPoseArmsUp,  0, CBPoofNone}, {CBPoseDefault, 0, CBPoofNone},
};

// The CLI's glance: look right, look left, settle.
static const CBClawdFrame kCBLookSequence[] = {
    {CBPoseLookRight, 0, CBPoofNone}, {CBPoseLookRight, 0, CBPoofNone},
    {CBPoseLookRight, 0, CBPoofNone}, {CBPoseLookRight, 0, CBPoofNone},
    {CBPoseLookRight, 0, CBPoofNone},
    {CBPoseLookLeft,  0, CBPoofNone}, {CBPoseLookLeft,  0, CBPoofNone},
    {CBPoseLookLeft,  0, CBPoofNone}, {CBPoseLookLeft,  0, CBPoofNone},
    {CBPoseLookLeft,  0, CBPoofNone},
    {CBPoseDefault,   0, CBPoofNone},
};

// The CLI's autoplay idle: mostly still, with an occasional glance around.
static const CBClawdFrame kCBIdleSequence[] = {
    {CBPoseDefault, 0, CBPoofNone}, {CBPoseDefault, 0, CBPoofNone},
    {CBPoseDefault, 0, CBPoofNone}, {CBPoseDefault, 0, CBPoofNone},
    {CBPoseDefault, 0, CBPoofNone}, {CBPoseDefault, 0, CBPoofNone},
    {CBPoseDefault, 0, CBPoofNone}, {CBPoseDefault, 0, CBPoofNone},
    {CBPoseDefault, 0, CBPoofNone}, {CBPoseDefault, 0, CBPoofNone},
    {CBPoseDefault, 0, CBPoofNone}, {CBPoseDefault, 0, CBPoofNone},
    {CBPoseLookRight, 0, CBPoofNone}, {CBPoseLookRight, 0, CBPoofNone},
    {CBPoseLookRight, 0, CBPoofNone}, {CBPoseLookRight, 0, CBPoofNone},
    {CBPoseLookRight, 0, CBPoofNone},
    {CBPoseLookLeft, 0, CBPoofNone}, {CBPoseLookLeft, 0, CBPoofNone},
    {CBPoseLookLeft, 0, CBPoofNone}, {CBPoseLookLeft, 0, CBPoofNone},
    {CBPoseLookLeft, 0, CBPoofNone},
};

@implementation CBMascotView {
    NSTimer *_timer;
    NSInteger _frame;
    BOOL _wantsAnimation;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    if ((self = [super initWithFrame:frameRect])) {
        _state = CBActivityStateUnknown;
        _wantsAnimation = YES;
    }
    return self;
}

- (void)dealloc { [_timer invalidate]; }

/// Text lays out more naturally top-down for a row-based sprite.
- (BOOL)isFlipped { return YES; }

#pragma mark - State

- (void)setState:(CBActivityState)state {
    if (_state == state) return;
    _state = state;
    _frame = 0;
    [self updateTimer];
    self.needsDisplay = YES;
}

- (void)setAnimating:(BOOL)animating {
    _wantsAnimation = animating;
    [self updateTimer];
}

/// Returns the sequence for the current state, and its length.
- (const CBClawdFrame *)sequenceForState:(CBActivityState)state count:(NSInteger *)outCount {
    switch (state) {
        case CBActivityStateTool:
            *outCount = sizeof(kCBHopSequence) / sizeof(CBClawdFrame);
            return kCBHopSequence;
        case CBActivityStateThinking:
            *outCount = sizeof(kCBLookSequence) / sizeof(CBClawdFrame);
            return kCBLookSequence;
        case CBActivityStateIdle:
            *outCount = sizeof(kCBIdleSequence) / sizeof(CBClawdFrame);
            return kCBIdleSequence;
        case CBActivityStateUnknown:
        default:
            *outCount = 0;
            return NULL;  // no session: Clawd holds still
    }
}

- (void)updateTimer {
    NSInteger count = 0;
    [self sequenceForState:_state count:&count];
    BOOL shouldRun = _wantsAnimation && count > 0;

    if (shouldRun && !_timer) {
        _timer = [NSTimer scheduledTimerWithTimeInterval:kCBFrameInterval
                                                  target:self
                                                selector:@selector(advanceFrame)
                                                userInfo:nil
                                                 repeats:YES];
        _timer.tolerance = kCBFrameInterval * 0.3;
    } else if (!shouldRun && _timer) {
        [_timer invalidate];
        _timer = nil;
    }
}

- (void)advanceFrame {
    _frame++;
    self.needsDisplay = YES;
}

#pragma mark - Drawing

+ (NSFont *)glyphFont {
    // Menlo carries the full Block Elements range; fall back if it's absent.
    NSFont *font = [NSFont fontWithName:@"Menlo" size:kCBGlyphSize];
    if (!font) {
        if (@available(macOS 10.15, *)) {
            font = [NSFont monospacedSystemFontOfSize:kCBGlyphSize
                                               weight:NSFontWeightRegular];
        } else {
            font = [NSFont userFixedPitchFontOfSize:kCBGlyphSize];
        }
    }
    return font;
}

- (void)drawRect:(NSRect)dirtyRect {
    [NSGraphicsContext saveGraphicsState];
    // Block glyphs are solid rectangles — antialiasing their edges is what
    // produced hairline seams between adjacent cells.
    [NSGraphicsContext currentContext].shouldAntialias = NO;

    NSRect bounds = self.bounds;
    CGFloat scale = MIN(bounds.size.width / kCBDesignWidth,
                        bounds.size.height / kCBDesignHeight);
    NSAffineTransform *transform = [NSAffineTransform transform];
    [transform translateXBy:(bounds.size.width - kCBDesignWidth * scale) / 2.0
                        yBy:(bounds.size.height - kCBDesignHeight * scale) / 2.0];
    [transform scaleBy:scale];
    [transform concat];

    // Resolve the current frame.
    NSInteger count = 0;
    const CBClawdFrame *sequence = [self sequenceForState:_state count:&count];
    CBClawdFrame frame = {CBPoseDefault, 0, CBPoofNone};
    if (sequence && count > 0) frame = sequence[_frame % count];

    BOOL asleep = (_state == CBActivityStateUnknown);
    CGFloat alpha = asleep ? 0.40 : 1.0;
    NSColor *body = [CBClawdBody() colorWithAlphaComponent:alpha];

    NSFont *font = [CBMascotView glyphFont];
    NSDictionary *bodyAttrs = @{
        NSFontAttributeName: font,
        NSForegroundColorAttributeName: body,
        NSKernAttributeName: @0,
    };

    CBClawdPose pose = CBPoseFor(frame.pose);
    CGFloat glyphW = [@"█" sizeWithAttributes:bodyAttrs].width;
    CGFloat rowH = kCBRowHeight;

    // Centre the 9-glyph sprite, leaving room for the poof marks either side.
    // Origins are rounded: block glyphs are solid rectangles, so a fractional
    // position leaves an antialiased hairline between neighbouring cells.
    CGFloat spriteW = glyphW * 9.0;
    CGFloat originX = round((kCBDesignWidth - spriteW) / 2.0);
    CGFloat originY = round((kCBDesignHeight - rowH * 3.0 - kCBBounce) / 2.0)
                    + (frame.offset * kCBBounce);

    // Row 1 — head. The eye band's corner glyphs steer the gaze.
    NSString *row1 = [NSString stringWithFormat:@"%@%@%@", pose.r1L, pose.r1E, pose.r1R];
    [row1 drawAtPoint:NSMakePoint(originX, originY) withAttributes:bodyAttrs];

    // Row 2 — body.
    NSString *row2 = [NSString stringWithFormat:@"%@%@%@", pose.r2L, kCBBodyCore, pose.r2R];
    [row2 drawAtPoint:NSMakePoint(originX, originY + rowH) withAttributes:bodyAttrs];

    // Row 3 — feet, inset by two cells like the CLI's "  ▘▘ ▝▝  ".
    [kCBFeet drawAtPoint:NSMakePoint(originX + glyphW * 2.0, originY + rowH * 2.0)
          withAttributes:bodyAttrs];

    // Poof marks puff out to either side on the way up.
    if (frame.poof != CBPoofNone) {
        NSString *mark = (frame.poof == CBPoofDot) ? @"·" : @"~";
        NSDictionary *poofAttrs = @{
            NSFontAttributeName: font,
            NSForegroundColorAttributeName: [NSColor.tertiaryLabelColor
                                             colorWithAlphaComponent:0.9],
        };
        CGFloat markY = originY + rowH;
        [mark drawAtPoint:NSMakePoint(originX - glyphW * 1.6, markY)
           withAttributes:poofAttrs];
        [mark drawAtPoint:NSMakePoint(originX + spriteW + glyphW * 0.6, markY)
           withAttributes:poofAttrs];
    }

    // A sleeping Clawd gets the usual "z"s.
    if (asleep) {
        NSDictionary *zAttrs = @{
            NSFontAttributeName: [NSFont systemFontOfSize:6 weight:NSFontWeightBold],
            NSForegroundColorAttributeName: [NSColor.tertiaryLabelColor
                                             colorWithAlphaComponent:0.9],
        };
        [@"z" drawAtPoint:NSMakePoint(originX + spriteW + 1.0, originY + rowH * 0.4)
           withAttributes:zAttrs];
        [@"z" drawAtPoint:NSMakePoint(originX + spriteW + 4.0, originY - rowH * 0.2)
           withAttributes:zAttrs];
    }

    [NSGraphicsContext restoreGraphicsState];
}

@end
