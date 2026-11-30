#import "CBAppDelegate.h"
#import "CBTouchBarController.h"
#import "CBTranscript.h"
#import "CBSessions.h"
#import "CBUsage.h"
#import "CBFormat.h"
#import "CBConfig.h"
#import "CBCommands.h"
#import "CBTyper.h"

static const NSTimeInterval kCBFastRefresh = 1.0;   // expanded: feels live
static const NSTimeInterval kCBSlowRefresh = 4.0;   // collapsed: stay cheap
static const unsigned long long kCBTailBytes = 256 * 1024;

@implementation CBAppDelegate {
    CBTouchBarController *_touchBar;
    CBTranscriptScanner *_scanner;
    CBSessions *_sessions;
    NSStatusItem *_statusItem;
    NSTimer *_timer;
    NSTimeInterval _currentInterval;
    NSString *_lastProjectDirectory;
}

#pragma mark - Lifecycle

- (void)applicationDidFinishLaunching:(NSNotification *)note {
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];

    [CBConfig shared];
    _scanner = [CBTranscriptScanner new];
    _sessions = [CBSessions new];
    _touchBar = [CBTouchBarController new];

    [self buildStatusItem];

    NSLog(@"[ClaudeBar] touchBarAPI=%@ accessibility=%@ commands=%lu skills=%lu",
          _touchBar.available ? @"yes" : @"no",
          [CBTyper hasAccessibilityPermission] ? @"granted" : @"NOT GRANTED",
          (unsigned long)CBCommands.shared.slashCommands.count,
          (unsigned long)CBCommands.shared.skills.count);

    if (_touchBar.available) {
        [_touchBar install];
    } else {
        NSLog(@"[ClaudeBar] Touch Bar private API unavailable; "
              @"running as a menu bar item only.");
    }

    // Prime the sample window before the first render.
    [_scanner refresh];
    [self tick];
    [self scheduleTimerWithInterval:kCBFastRefresh];

    if (![CBTyper hasAccessibilityPermission]) {
        [CBTyper requestAccessibilityPermission];
    }

    // Testing hook: types the given text into the frontmost app once, so the
    // insertion path can be verified without a physical Touch Bar tap.
    // See "Verifying a build" in the README.
    NSString *probe = NSProcessInfo.processInfo.environment[@"CLAUDEBAR_SELFTEST_TYPE"];
    if (probe.length) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            BOOL ok = [CBTyper typeString:probe submit:NO];
            NSLog(@"[ClaudeBar] selftest type %@: \"%@\"", ok ? @"sent" : @"BLOCKED", probe);
        });
    }
}

- (void)applicationWillTerminate:(NSNotification *)note {
    [_timer invalidate];
    [_touchBar uninstall];
}

#pragma mark - Menu bar

- (void)buildStatusItem {
    _statusItem = [NSStatusBar.systemStatusBar
        statusItemWithLength:NSVariableStatusItemLength];
    _statusItem.button.title = @"◧";
    _statusItem.button.toolTip = @"ClaudeBar";

    NSMenu *menu = [[NSMenu alloc] init];
    [menu addItemWithTitle:@"Toggle Touch Bar"
                    action:@selector(toggleTouchBar:)
             keyEquivalent:@""].target = self;
    [menu addItemWithTitle:@"Reload Commands"
                    action:@selector(reloadCommands:)
             keyEquivalent:@""].target = self;
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:@"Open config.json"
                    action:@selector(openConfig:)
             keyEquivalent:@""].target = self;
    [menu addItemWithTitle:@"Accessibility Settings…"
                    action:@selector(openAccessibility:)
             keyEquivalent:@""].target = self;
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:@"Quit ClaudeBar"
                    action:@selector(terminate:)
             keyEquivalent:@"q"].target = NSApp;
    _statusItem.menu = menu;
}

- (void)toggleTouchBar:(id)sender { [_touchBar toggle]; [self tick]; }

- (void)reloadCommands:(id)sender {
    [CBConfig.shared load];
    [CBCommands.shared reload];
    [_touchBar reloadCommands];
}

- (void)openConfig:(id)sender {
    [NSWorkspace.sharedWorkspace openURL:
        [NSURL fileURLWithPath:CBConfig.shared.configPath]];
}

- (void)openAccessibility:(id)sender {
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:
        @"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"]];
}

#pragma mark - Refresh loop

- (void)scheduleTimerWithInterval:(NSTimeInterval)interval {
    if (_timer && _currentInterval == interval) return;
    [_timer invalidate];
    _currentInterval = interval;
    _timer = [NSTimer scheduledTimerWithTimeInterval:interval
                                              target:self
                                            selector:@selector(tick)
                                            userInfo:nil
                                             repeats:YES];
    _timer.tolerance = interval * 0.25;
}

- (void)tick {
    [self scheduleTimerWithInterval:_touchBar.expanded ? kCBFastRefresh : kCBSlowRefresh];
    [_scanner refresh];

    CBSessionInfo *active = [_sessions activeSessionWithScanner:_scanner];

    // Project-scoped commands follow whichever session is in front.
    if (active.cwd.length && ![active.cwd isEqualToString:_lastProjectDirectory]) {
        _lastProjectDirectory = active.cwd;
        CBCommands.shared.projectDirectory = active.cwd;
        [CBCommands.shared reload];
        [_touchBar reloadCommands];
    }

    [_touchBar applySnapshot:[self snapshotForSession:active]];
}

#pragma mark - Snapshot

/// Most recent usage sample belonging to a session, or overall if none given.
- (CBUsageSample *)latestSampleForSession:(NSString *)sessionId {
    NSArray<CBUsageSample *> *samples = _scanner.samples;
    for (NSInteger i = (NSInteger)samples.count - 1; i >= 0; i--) {
        CBUsageSample *s = samples[(NSUInteger)i];
        if (!sessionId || [s.sessionId isEqualToString:sessionId]) return s;
    }
    return nil;
}

- (NSString *)titleForSession:(CBSessionInfo *)session {
    if (!session) return nil;
    return [CBSessions displayTitleForName:session.name
                                nameSource:session.nameSource
                                       cwd:session.cwd
                                   aiTitle:[_scanner titleForSessionId:session.sessionId]];
}

- (CBSnapshot *)snapshotForSession:(CBSessionInfo *)session {
    CBSnapshot *snap = [CBSnapshot new];
    NSTimeInterval now = [NSDate date].timeIntervalSince1970;

    // --- Live activity -----------------------------------------------------
    CBActivity *activity = [CBActivity new];
    activity.state = CBActivityStateUnknown;
    if (session.transcriptPath) {
        NSData *tail = [CBTranscript tailOfFileAtPath:session.transcriptPath
                                             maxBytes:kCBTailBytes];
        if (tail) activity = [CBTranscript activityFromTail:tail];
    }
    // A session the CLI has already marked idle outranks a stale transcript.
    if ([session.status isEqualToString:@"idle"] &&
        activity.state == CBActivityStateThinking) {
        activity.state = CBActivityStateIdle;
    }
    snap.state = activity.state;

    // While a tool runs the label names the tool; once the turn is over it
    // names the session instead. Clawd already signals idle by sitting still,
    // so the text doesn't repeat it and the full width goes to the title.
    NSString *label = [activity displayText];
    if (activity.state == CBActivityStateIdle) {
        NSString *title = [self titleForSession:session];
        if (title.length) label = title;
    }
    snap.activityText = label;

    // --- Context -----------------------------------------------------------
    CBUsageSample *latest = [self latestSampleForSession:session.sessionId];
    double promptTokens = latest ? CBTokensPrompt(latest.tokens) : 0;
    CBModelSpec spec = [CBUsage specForModel:latest.model];

    if (latest && spec.contextWindow > 0) {
        snap.contextText = [NSString stringWithFormat:@"%@/%@ · %@",
            [CBFormat compactTokens:promptTokens],
            [CBFormat compactTokens:spec.contextWindow],
            [CBFormat percent:promptTokens / spec.contextWindow]];
    } else if (latest) {
        // No published window for this model — show the raw number instead of
        // inventing a denominator.
        snap.contextText = [NSString stringWithFormat:@"%@ tokens",
            [CBFormat compactTokens:promptTokens]];
    } else {
        snap.contextText = @"—";
    }

    // --- Today -------------------------------------------------------------
    NSTimeInterval dayStart = [CBUsage startOfToday];
    CBTokens today = [CBUsage sumSamples:_scanner.samples since:dayStart];
    double todayCost = [CBUsage costForSamples:_scanner.samples since:dayStart];
    snap.todayText = [NSString stringWithFormat:@"%@ · %@",
        [CBFormat compactTokens:[CBUsage totalTokens:today]],
        [CBFormat currency:todayCost]];

    // --- Rolling windows (local estimate) ----------------------------------
    CBTokens fiveHour = [CBUsage sumSamples:_scanner.samples since:now - 5 * 3600];
    CBTokens weekly = [CBUsage sumSamples:_scanner.samples since:now - 7 * 24 * 3600];
    double fiveHourUsed = [CBUsage weightedTokens:fiveHour];
    double weeklyUsed = [CBUsage weightedTokens:weekly];
    double fiveHourBudget = CBConfig.shared.fiveHourBudget;
    double weeklyBudget = CBConfig.shared.weeklyBudget;

    // Percentages only once the user has calibrated a budget; otherwise show
    // the real weighted totals rather than a share of a made-up limit.
    NSString *fiveHourText = fiveHourBudget > 0
        ? [CBFormat percent:fiveHourUsed / fiveHourBudget]
        : [CBFormat compactTokens:fiveHourUsed];
    NSString *weeklyText = weeklyBudget > 0
        ? [CBFormat percent:weeklyUsed / weeklyBudget]
        : [CBFormat compactTokens:weeklyUsed];
    snap.windowText = [NSString stringWithFormat:@"5h %@ · wk %@",
        fiveHourText, weeklyText];

    // --- Control Strip label -----------------------------------------------
    if (latest && spec.contextWindow > 0) {
        snap.compactText = [CBFormat percent:promptTokens / spec.contextWindow];
    } else if (latest) {
        snap.compactText = [CBFormat compactTokens:promptTokens];
    } else {
        snap.compactText = @"claude";
    }

    return snap;
}

@end
