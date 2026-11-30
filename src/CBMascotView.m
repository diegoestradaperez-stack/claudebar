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

/// Clawd is a 9x3 grid of character cells; each cell is two-by-two quadrants.
/// The sprite is drawn as filled rectangles on that quadrant grid rather than
/// as text — rendering block glyphs at this size distorts them badly.
///
/// Cells are twice as tall as they are wide, matching a terminal character
/// cell. Square cells make Clawd look squat and stretched; this is what gives
/// him the proportions he has in the CLI.
static const CGFloat kCBCellW = 4.0;
static const CGFloat kCBCellH = 8.0;
static const CGFloat kCBCols = 9.0;
static const CGFloat kCBRows = 3.0;
/// The CLI bounces by a whole text row; half a cell keeps the hop inside the
/// Touch Bar's 30pt height.
static const CGFloat kCBBounce = 4.0;

static NSColor *CBClawdBody(void) {
    return [NSColor colorWithSRGBRed:0.851 green:0.467 blue:0.341 alpha:1.0];
}

/// Fills the holes in the eye band, so the eyes read as solid dark squares the
/// way `backgroundColor:"clawd_background"` does in the terminal.
static NSColor *CBClawdEye(void) {
    return [NSColor colorWithSRGBRed:0.05 green:0.05 blue:0.06 alpha:1.0];
}

#pragma mark - Quadrant decoding

// Block-element glyphs are just combinations of four quadrants. Decoding them
// to a bitmask lets the sprite be drawn as crisp rectangles at any size.
typedef NS_OPTIONS(NSUInteger, CBQuadrant) {
    CBQuadNone = 0,
    CBQuadTL   = 1 << 0,
    CBQuadTR   = 1 << 1,
    CBQuadBL   = 1 << 2,
    CBQuadBR   = 1 << 3,
    CBQuadAll  = CBQuadTL | CBQuadTR | CBQuadBL | CBQuadBR,
};

static CBQuadrant CBQuadrantsForGlyph(unichar c) {
    switch (c) {
        case ' ':      return CBQuadNone;
        case 0x2588:   return CBQuadAll;                            // █
        case 0x258C:   return CBQuadTL | CBQuadBL;                  // ▌ left half
        case 0x2590:   return CBQuadTR | CBQuadBR;                  // ▐ right half
        case 0x2598:   return CBQuadTL;                             // ▘
        case 0x259D:   return CBQuadTR;                             // ▝
        case 0x2596:   return CBQuadBL;                             // ▖
        case 0x2597:   return CBQuadBR;                             // ▗
        case 0x259B:   return CBQuadTL | CBQuadTR | CBQuadBL;       // ▛ (hole: BR)
        case 0x259C:   return CBQuadTL | CBQuadTR | CBQuadBR;       // ▜ (hole: BL)
        case 0x2599:   return CBQuadTL | CBQuadBL | CBQuadBR;       // ▙ (hole: TR)
        case 0x259F:   return CBQuadTR | CBQuadBL | CBQuadBR;       // ▟ (hole: TL)
        default:       return CBQuadNone;
    }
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

/// Draws one row of the sprite as quadrant rectangles.
///
/// `holeColor` fills the quadrants a glyph leaves empty — used for the eye
/// band, where the gaps in ▛ / ▜ / ▙ / ▟ are Clawd's eyes.
static void CBDrawSpriteRow(NSString *row, NSPoint origin,
                            NSColor *body, NSColor *holeColor) {
    CGFloat qw = kCBCellW / 2.0;
    CGFloat qh = kCBCellH / 2.0;
    for (NSUInteger i = 0; i < row.length; i++) {
        CBQuadrant quads = CBQuadrantsForGlyph([row characterAtIndex:i]);
        CGFloat x = origin.x + (i * kCBCellW);
        CGFloat y = origin.y;

        // Flipped view: top row of quadrants first.
        NSRect tl = NSMakeRect(x,      y,      qw, qh);
        NSRect tr = NSMakeRect(x + qw, y,      qw, qh);
        NSRect bl = NSMakeRect(x,      y + qh, qw, qh);
        NSRect br = NSMakeRect(x + qw, y + qh, qw, qh);

        if (holeColor) {
            [holeColor set];
            if (!(quads & CBQuadTL)) NSRectFill(tl);
            if (!(quads & CBQuadTR)) NSRectFill(tr);
            if (!(quads & CBQuadBL)) NSRectFill(bl);
            if (!(quads & CBQuadBR)) NSRectFill(br);
        }

        [body set];
        if (quads & CBQuadTL) NSRectFill(tl);
        if (quads & CBQuadTR) NSRectFill(tr);
        if (quads & CBQuadBL) NSRectFill(bl);
        if (quads & CBQuadBR) NSRectFill(br);
    }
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
    NSColor *eye = [CBClawdEye() colorWithAlphaComponent:alpha];

    CBClawdPose pose = CBPoseFor(frame.pose);

    // Centre the sprite, leaving room for the poof marks either side.
    CGFloat spriteW = kCBCellW * kCBCols;
    CGFloat originX = round((kCBDesignWidth - spriteW) / 2.0);
    CGFloat originY = round((kCBDesignHeight - kCBCellH * kCBRows - kCBBounce) / 2.0)
                    + (frame.offset * kCBBounce);

    // Row 1 — head. Only the eye band gets its holes filled: those gaps are
    // the eyes, and the corner glyph chosen by the pose moves them around the
    // cell to steer Clawd's gaze.
    CBDrawSpriteRow(pose.r1L, NSMakePoint(originX, originY), body, nil);
    CBDrawSpriteRow(pose.r1E,
                    NSMakePoint(originX + kCBCellW * pose.r1L.length, originY),
                    body, eye);
    CBDrawSpriteRow(pose.r1R,
                    NSMakePoint(originX + kCBCellW * (pose.r1L.length + pose.r1E.length),
                                originY),
                    body, nil);

    // Row 2 — body, with the arm nubs on either side.
    NSString *row2 = [NSString stringWithFormat:@"%@%@%@", pose.r2L, kCBBodyCore, pose.r2R];
    CBDrawSpriteRow(row2, NSMakePoint(originX, originY + kCBCellH), body, nil);

    // Row 3 — the four legs, inset by two cells like the CLI's "  ▘▘ ▝▝  ".
    CBDrawSpriteRow(kCBFeet,
                    NSMakePoint(originX + kCBCellW * 2.0, originY + kCBCellH * 2.0),
                    body, nil);

    // Poof marks puff out to either side on the way up.
    if (frame.poof != CBPoofNone) {
        NSString *mark = (frame.poof == CBPoofDot) ? @"·" : @"~";
        NSDictionary *poofAttrs = @{
            NSFontAttributeName: [NSFont systemFontOfSize:8 weight:NSFontWeightBold],
            NSForegroundColorAttributeName: [NSColor.tertiaryLabelColor
                                             colorWithAlphaComponent:0.9],
        };
        CGFloat markY = originY + kCBCellH * 0.6;
        [mark drawAtPoint:NSMakePoint(originX - kCBCellW * 2.4, markY)
           withAttributes:poofAttrs];
        [mark drawAtPoint:NSMakePoint(originX + spriteW + kCBCellW * 0.6, markY)
           withAttributes:poofAttrs];
    }

    // A sleeping Clawd gets the usual "z"s.
    if (asleep) {
        NSDictionary *zAttrs = @{
            NSFontAttributeName: [NSFont systemFontOfSize:6 weight:NSFontWeightBold],
            NSForegroundColorAttributeName: [NSColor.tertiaryLabelColor
                                             colorWithAlphaComponent:0.9],
        };
        [@"z" drawAtPoint:NSMakePoint(originX + spriteW + 1.0, originY + kCBCellH * 0.1)
           withAttributes:zAttrs];
        [@"z" drawAtPoint:NSMakePoint(originX + spriteW + 5.0, originY - kCBCellH * 0.4)
           withAttributes:zAttrs];
    }

    [NSGraphicsContext restoreGraphicsState];
}

@end
