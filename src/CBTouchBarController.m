#import "CBTouchBarController.h"
#import "CBPrivateAPI.h"
#import "CBConfig.h"
#import "CBTyper.h"
#import "CBMascotView.h"

static NSTouchBarItemIdentifier const kCBControlStripID = @"com.claudebar.controlstrip";
static NSTouchBarItemIdentifier const kCBStatusID       = @"com.claudebar.status";
static NSTouchBarItemIdentifier const kCBTabsID         = @"com.claudebar.tabs";
static NSTouchBarItemIdentifier const kCBContentID      = @"com.claudebar.content";
static NSTouchBarItemIdentifier const kCBMascotID       = @"com.claudebar.mascot";

/// Which strip the content area is showing.
typedef NS_ENUM(NSInteger, CBTab) {
    CBTabCommands = 0,
    CBTabSkills,
    CBTabUsage,
};

/// Claude's brand coral.
static NSColor *CBClaudeCoral(void) {
    return [NSColor colorWithSRGBRed:0.851 green:0.467 blue:0.341 alpha:1.0];
}

/// Draws the Claude mascot — the tapered radial burst — at the given size.
/// Generated in code so the bundle stays asset-free.
static NSImage *CBClaudeMascotImage(CGFloat size) {
    NSImage *image = [NSImage imageWithSize:NSMakeSize(size, size)
                                    flipped:NO
                             drawingHandler:^BOOL(NSRect rect) {
        NSPoint center = NSMakePoint(NSMidX(rect), NSMidY(rect));
        CGFloat outer = size * 0.44;
        CGFloat inner = size * 0.05;
        CGFloat width = size * 0.10;
        NSInteger rays = 11;

        [CBClaudeCoral() set];
        for (NSInteger i = 0; i < rays; i++) {
            // Offset so a ray points straight up.
            CGFloat angle = (2.0 * M_PI * i) / rays + M_PI_2;
            // Alternating lengths give the logo its uneven, hand-drawn burst.
            CGFloat reach = outer * ((i % 2 == 0) ? 1.0 : 0.76);
            NSBezierPath *ray = [NSBezierPath bezierPath];
            ray.lineWidth = width;
            ray.lineCapStyle = NSLineCapStyleRound;
            [ray moveToPoint:NSMakePoint(center.x + cos(angle) * inner,
                                         center.y + sin(angle) * inner)];
            [ray lineToPoint:NSMakePoint(center.x + cos(angle) * reach,
                                         center.y + sin(angle) * reach)];
            [ray stroke];
        }
        return YES;
    }];
    image.template = NO;
    return image;
}

@implementation CBSnapshot
@end

@interface CBTouchBarController () <NSTouchBarDelegate, NSScrubberDataSource, NSScrubberDelegate, NSScrubberFlowLayoutDelegate>
@end

@implementation CBTouchBarController {
    NSCustomTouchBarItem *_controlStripItem;
    NSButton *_controlStripButton;
    NSTouchBar *_touchBar;

    CBMascotView *_mascot;
    NSTextField *_statusField;
    NSSegmentedControl *_tabs;
    NSView *_contentContainer;
    NSScrubber *_scrubber;
    NSView *_usagePanel;
    NSTextField *_contextValue;
    NSTextField *_todayValue;
    NSTextField *_limitsValue;

    NSArray<CBCommand *> *_visibleItems;
    CBSnapshot *_snapshot;
    CBTab _tab;
    BOOL _expanded;
}

#pragma mark - Lifecycle

- (instancetype)init {
    if ((self = [super init])) {
        _tab = CBTabCommands;
        // Lets a screenshot/verification run open straight onto a given tab.
        NSString *startTab = NSProcessInfo.processInfo.environment[@"CLAUDEBAR_START_TAB"];
        if ([startTab isEqualToString:@"skills"]) _tab = CBTabSkills;
        else if ([startTab isEqualToString:@"usage"]) _tab = CBTabUsage;
        _snapshot = [CBSnapshot new];
        _snapshot.activityText = @"Starting…";
        _snapshot.compactText = @"claude";
        _snapshot.contextText = @"—";
        _snapshot.todayText = @"—";
        _snapshot.windowText = @"—";
        _visibleItems = CBCommands.shared.slashCommands;
    }
    return self;
}

- (BOOL)available {
    Class itemClass = NSTouchBarItem.class;
    Class barClass = NSTouchBar.class;
    return [itemClass respondsToSelector:@selector(addSystemTrayItem:)]
        && ([barClass respondsToSelector:@selector(presentSystemModalTouchBar:placement:systemTrayItemIdentifier:)]
            || [barClass respondsToSelector:@selector(presentSystemModalTouchBar:systemTrayItemIdentifier:)]);
}

- (BOOL)expanded { return _expanded; }

#pragma mark - Control Strip

- (void)install {
    if (!self.available) return;

    _controlStripButton = [NSButton buttonWithImage:CBClaudeMascotImage(18)
                                             target:self
                                             action:@selector(controlStripTapped:)];
    _controlStripButton.bezelStyle = NSBezelStyleRounded;
    _controlStripButton.imagePosition = NSImageLeft;
    _controlStripButton.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];

    _controlStripItem = [[NSCustomTouchBarItem alloc] initWithIdentifier:kCBControlStripID];
    _controlStripItem.view = _controlStripButton;

    [NSTouchBarItem addSystemTrayItem:_controlStripItem];
    DFRElementSetControlStripPresenceForIdentifier(kCBControlStripID, YES);

    if (CBConfig.shared.autoExpand) {
        // Give the Control Strip a beat to register the item before taking
        // over the bar, otherwise the present call is dropped.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ [self present]; });
    }
}

- (void)uninstall {
    if (!_controlStripItem) return;
    [self dismiss];
    DFRElementSetControlStripPresenceForIdentifier(kCBControlStripID, NO);
    [NSTouchBarItem removeSystemTrayItem:_controlStripItem];
    _controlStripItem = nil;
}

- (void)controlStripTapped:(id)sender { [self toggle]; }

#pragma mark - Presentation

- (NSTouchBar *)touchBar {
    if (_touchBar) return _touchBar;
    _touchBar = [[NSTouchBar alloc] init];
    _touchBar.delegate = self;
    _touchBar.defaultItemIdentifiers = @[kCBStatusID, kCBTabsID, kCBContentID,
                                         NSTouchBarItemIdentifierFlexibleSpace,
                                         kCBMascotID];
    return _touchBar;
}

- (void)present {
    if (!self.available || _expanded) return;
    DFRSystemModalShowsCloseBoxWhenFrontMost(YES);

    NSTouchBar *bar = [self touchBar];
    if ([NSTouchBar respondsToSelector:@selector(presentSystemModalTouchBar:placement:systemTrayItemIdentifier:)]) {
        [NSTouchBar presentSystemModalTouchBar:bar
                                     placement:1
                      systemTrayItemIdentifier:kCBControlStripID];
    } else {
        [NSTouchBar presentSystemModalTouchBar:bar
                      systemTrayItemIdentifier:kCBControlStripID];
    }
    _expanded = YES;
    [self applySnapshot:_snapshot];
}

- (void)dismiss {
    if (!_expanded) return;
    [NSTouchBar minimizeSystemModalTouchBar:[self touchBar]];
    _expanded = NO;
    [_mascot setAnimating:NO];
}

- (void)toggle { _expanded ? [self dismiss] : [self present]; }

#pragma mark - Item construction

- (NSTouchBarItem *)touchBar:(NSTouchBar *)touchBar
       makeItemForIdentifier:(NSTouchBarItemIdentifier)identifier {
    if ([identifier isEqualToString:kCBStatusID])  return [self makeStatusItem:identifier];
    if ([identifier isEqualToString:kCBTabsID])    return [self makeTabsItem:identifier];
    if ([identifier isEqualToString:kCBContentID]) return [self makeContentItem:identifier];
    if ([identifier isEqualToString:kCBMascotID])  return [self makeMascotItem:identifier];
    return nil;
}

- (NSTouchBarItem *)makeStatusItem:(NSTouchBarItemIdentifier)identifier {
    // The mascot carries the state; the label carries the detail.
    _mascot = [[CBMascotView alloc] initWithFrame:NSMakeRect(0, 0, 54, 30)];
    _mascot.state = _snapshot.state;
    [_mascot.widthAnchor constraintEqualToConstant:54].active = YES;
    [_mascot.heightAnchor constraintEqualToConstant:30].active = YES;

    _statusField = [NSTextField labelWithString:_snapshot.activityText];
    _statusField.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    // Without both of these the label wraps onto a second line and the Touch
    // Bar clips it vertically.
    _statusField.usesSingleLineMode = YES;
    _statusField.maximumNumberOfLines = 1;
    _statusField.cell.wraps = NO;
    _statusField.cell.scrollable = NO;
    _statusField.lineBreakMode = NSLineBreakByTruncatingTail;
    [_statusField setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                           forOrientation:NSLayoutConstraintOrientationHorizontal];
    [_statusField.widthAnchor constraintEqualToConstant:146].active = YES;

    NSStackView *row = [NSStackView stackViewWithViews:@[_mascot, _statusField]];
    row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    row.spacing = 4;

    NSCustomTouchBarItem *item = [[NSCustomTouchBarItem alloc] initWithIdentifier:identifier];
    item.view = row;
    return item;
}

- (NSTouchBarItem *)makeTabsItem:(NSTouchBarItemIdentifier)identifier {
    _tabs = [NSSegmentedControl segmentedControlWithLabels:@[@"Cmds", @"Skills", @"Usage"]
                                              trackingMode:NSSegmentSwitchTrackingSelectOne
                                                    target:self
                                                    action:@selector(tabChanged:)];
    _tabs.selectedSegment = _tab;
    _tabs.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    [_tabs.widthAnchor constraintEqualToConstant:176].active = YES;

    NSCustomTouchBarItem *item = [[NSCustomTouchBarItem alloc] initWithIdentifier:identifier];
    item.view = _tabs;
    // Honour a non-default starting tab once the views exist.
    if (_tab != CBTabCommands) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self refreshContentForTab]; });
    }
    return item;
}

/// One text column of the usage panel: a small caption above a value.
/// The value field is the column's second arranged subview, which callers
/// retrieve with -usageValueFieldInColumn: (ARC forbids writing an ivar
/// through an out-parameter, so the field is handed back structurally).
- (NSStackView *)usageColumnWithCaption:(NSString *)caption width:(CGFloat)width {
    NSTextField *captionField = [NSTextField labelWithString:caption];
    captionField.font = [NSFont systemFontOfSize:9 weight:NSFontWeightSemibold];
    captionField.textColor = NSColor.tertiaryLabelColor;

    NSTextField *valueField = [NSTextField labelWithString:@"—"];
    valueField.font = [NSFont monospacedDigitSystemFontOfSize:12
                                                       weight:NSFontWeightRegular];
    valueField.lineBreakMode = NSLineBreakByTruncatingTail;

    NSStackView *column = [NSStackView stackViewWithViews:@[captionField, valueField]];
    column.orientation = NSUserInterfaceLayoutOrientationVertical;
    column.alignment = NSLayoutAttributeLeading;
    column.spacing = 0;
    [column.widthAnchor constraintEqualToConstant:width].active = YES;
    return column;
}

- (NSTextField *)usageValueFieldInColumn:(NSStackView *)column {
    return (NSTextField *)column.arrangedSubviews.lastObject;
}

- (NSTouchBarItem *)makeContentItem:(NSTouchBarItemIdentifier)identifier {
    // Commands / skills strip.
    _scrubber = [[NSScrubber alloc] initWithFrame:NSMakeRect(0, 0, 450, 30)];
    _scrubber.dataSource = self;
    _scrubber.delegate = self;
    _scrubber.mode = NSScrubberModeFree;        // free scrolling, not paged
    _scrubber.selectionBackgroundStyle = nil;   // taps fire; nothing stays selected
    _scrubber.selectionOverlayStyle = nil;
    _scrubber.showsArrowButtons = NO;
    _scrubber.continuous = NO;
    _scrubber.floatsSelectionViews = NO;
    _scrubber.backgroundColor = NSColor.clearColor;

    NSScrubberFlowLayout *layout = [[NSScrubberFlowLayout alloc] init];
    layout.itemSpacing = 6;
    _scrubber.scrubberLayout = layout;
    [_scrubber registerClass:NSScrubberTextItemView.class forItemIdentifier:@"cb.item"];

    // Usage panel, shown in place of the strip on the Usage tab.
    NSStackView *contextCol = [self usageColumnWithCaption:@"CONTEXT" width:150];
    NSStackView *todayCol   = [self usageColumnWithCaption:@"TODAY" width:150];
    NSStackView *limitsCol  = [self usageColumnWithCaption:@"ROLLING" width:140];
    _contextValue = [self usageValueFieldInColumn:contextCol];
    _todayValue   = [self usageValueFieldInColumn:todayCol];
    _limitsValue  = [self usageValueFieldInColumn:limitsCol];
    _usagePanel = [NSStackView stackViewWithViews:@[contextCol, todayCol, limitsCol]];
    ((NSStackView *)_usagePanel).orientation = NSUserInterfaceLayoutOrientationHorizontal;
    ((NSStackView *)_usagePanel).spacing = 8;
    _usagePanel.hidden = YES;

    _contentContainer = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 450, 30)];
    _scrubber.translatesAutoresizingMaskIntoConstraints = NO;
    _usagePanel.translatesAutoresizingMaskIntoConstraints = NO;
    [_contentContainer addSubview:_scrubber];
    [_contentContainer addSubview:_usagePanel];
    [NSLayoutConstraint activateConstraints:@[
        [_contentContainer.widthAnchor constraintEqualToConstant:450],
        [_scrubber.leadingAnchor constraintEqualToAnchor:_contentContainer.leadingAnchor],
        [_scrubber.trailingAnchor constraintEqualToAnchor:_contentContainer.trailingAnchor],
        [_scrubber.topAnchor constraintEqualToAnchor:_contentContainer.topAnchor],
        [_scrubber.bottomAnchor constraintEqualToAnchor:_contentContainer.bottomAnchor],
        [_usagePanel.leadingAnchor constraintEqualToAnchor:_contentContainer.leadingAnchor],
        [_usagePanel.centerYAnchor constraintEqualToAnchor:_contentContainer.centerYAnchor],
    ]];

    NSCustomTouchBarItem *item = [[NSCustomTouchBarItem alloc] initWithIdentifier:identifier];
    item.view = _contentContainer;
    return item;
}

- (NSTouchBarItem *)makeMascotItem:(NSTouchBarItemIdentifier)identifier {
    NSButton *mascot = [NSButton buttonWithImage:CBClaudeMascotImage(22)
                                          target:self
                                          action:@selector(mascotTapped:)];
    mascot.bezelStyle = NSBezelStyleRounded;
    mascot.bordered = NO;
    mascot.toolTip = @"ClaudeBar — tap to collapse";
    [mascot.widthAnchor constraintEqualToConstant:44].active = YES;

    NSCustomTouchBarItem *item = [[NSCustomTouchBarItem alloc] initWithIdentifier:identifier];
    item.view = mascot;
    return item;
}

#pragma mark - Tabs

- (void)tabChanged:(NSSegmentedControl *)sender {
    _tab = (CBTab)sender.selectedSegment;
    [self refreshContentForTab];
}

- (void)refreshContentForTab {
    BOOL showUsage = (_tab == CBTabUsage);
    _usagePanel.hidden = !showUsage;
    _scrubber.hidden = showUsage;

    if (!showUsage) {
        _visibleItems = (_tab == CBTabSkills) ? CBCommands.shared.skills
                                              : CBCommands.shared.slashCommands;
        [_scrubber reloadData];
        [_scrubber scrollItemAtIndex:0 toAlignment:NSScrubberAlignmentLeading];
    }
    [self applySnapshot:_snapshot];
}

- (void)mascotTapped:(id)sender { [self dismiss]; }

#pragma mark - Scrubber

- (NSInteger)numberOfItemsForScrubber:(NSScrubber *)scrubber {
    return (NSInteger)_visibleItems.count;
}

- (NSScrubberItemView *)scrubber:(NSScrubber *)scrubber viewForItemAtIndex:(NSInteger)index {
    NSScrubberTextItemView *view = [scrubber makeItemWithIdentifier:@"cb.item" owner:nil];
    if (index >= 0 && index < (NSInteger)_visibleItems.count) {
        view.title = _visibleItems[(NSUInteger)index].displayTitle;
    }
    return view;
}

- (NSSize)scrubber:(NSScrubber *)scrubber
            layout:(NSScrubberFlowLayout *)layout
sizeForItemAtIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)_visibleItems.count) return NSMakeSize(60, 30);
    NSString *title = _visibleItems[(NSUInteger)index].displayTitle;
    NSDictionary *attrs = @{NSFontAttributeName: [NSFont systemFontOfSize:13]};
    CGFloat width = [title sizeWithAttributes:attrs].width + 22;
    // Skill names run long, so give them more room before truncating.
    CGFloat cap = (_tab == CBTabSkills) ? 300 : 230;
    return NSMakeSize(MAX(54, MIN(width, cap)), 30);
}

- (void)scrubber:(NSScrubber *)scrubber didSelectItemAtIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)_visibleItems.count) return;
    CBCommand *command = _visibleItems[(NSUInteger)index];

    if (![CBTyper hasAccessibilityPermission]) {
        [CBTyper requestAccessibilityPermission];
        [self flashStatus:@"Needs Accessibility permission"];
        return;
    }

    [CBTyper typeString:command.insertionText submit:CBConfig.shared.submitOnTap];
    [CBCommands.shared recordUseOfCommand:command.name];
    [self flashStatus:[NSString stringWithFormat:@"Inserted %@", command.displayTitle]];

    // Clear the selection so the same entry can be tapped twice in a row.
    scrubber.selectedIndex = -1;
}

- (void)reloadCommands {
    if (_tab == CBTabUsage) return;
    _visibleItems = (_tab == CBTabSkills) ? CBCommands.shared.skills
                                          : CBCommands.shared.slashCommands;
    [_scrubber reloadData];
}

#pragma mark - Rendering

- (void)applySnapshot:(CBSnapshot *)snapshot {
    if (!snapshot) return;
    _snapshot = snapshot;

    _mascot.state = snapshot.state;
    [_mascot setAnimating:_expanded];

    if (_statusField) {
        _statusField.stringValue = snapshot.activityText ?: @"";
        _statusField.textColor = (snapshot.state == CBActivityStateUnknown)
            ? NSColor.tertiaryLabelColor : NSColor.labelColor;
    }

    _contextValue.stringValue = snapshot.contextText ?: @"—";
    _todayValue.stringValue = snapshot.todayText ?: @"—";
    _limitsValue.stringValue = snapshot.windowText ?: @"—";

    if (_controlStripButton) {
        _controlStripButton.title = snapshot.compactText ?: @"";
    }
}

/// Briefly replaces the activity line with a confirmation.
- (void)flashStatus:(NSString *)message {
    if (!_statusField) return;
    _statusField.stringValue = message;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.6 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [self applySnapshot:self->_snapshot];
    });
}

@end
