// Self-tests for ClaudeBar's logic layer.
//
// Built as a plain executable rather than an XCTest bundle so it runs with the
// Command Line Tools alone. Exit code is non-zero if any assertion fails.
#import <Foundation/Foundation.h>
#import "../src/CBUsage.h"
#import "../src/CBFormat.h"
#import "../src/CBTranscript.h"
#import "../src/CBSessions.h"
#import "../src/CBCommands.h"

static int gPassed = 0;
static int gFailed = 0;

static void CBCheck(BOOL condition, NSString *name, NSString *detail) {
    if (condition) {
        gPassed++;
        printf("  ok   %s\n", name.UTF8String);
    } else {
        gFailed++;
        printf("  FAIL %s\n       %s\n", name.UTF8String, detail.UTF8String ?: "");
    }
}

static void CBCheckEqualString(NSString *actual, NSString *expected, NSString *name) {
    CBCheck([actual isEqualToString:expected], name,
            [NSString stringWithFormat:@"expected \"%@\", got \"%@\"", expected, actual]);
}

static void CBCheckClose(double actual, double expected, double tolerance, NSString *name) {
    CBCheck(fabs(actual - expected) <= tolerance, name,
            [NSString stringWithFormat:@"expected %g (±%g), got %g", expected, tolerance, actual]);
}

static NSData *D(NSString *s) { return [s dataUsingEncoding:NSUTF8StringEncoding]; }

#pragma mark - Tests

static void TestISO8601(void) {
    printf("\nISO8601 parsing\n");

    const char *s = "2026-11-30T17:05:08.175Z";
    NSTimeInterval t = [CBUsage parseISO8601:s length:strlen(s)];
    // Cross-check against Foundation's own parser.
    NSISO8601DateFormatter *fmt = [[NSISO8601DateFormatter alloc] init];
    fmt.formatOptions = NSISO8601DateFormatWithInternetDateTime
                      | NSISO8601DateFormatWithFractionalSeconds;
    NSDate *ref = [fmt dateFromString:@"2026-11-30T17:05:08.175Z"];
    CBCheckClose(t, ref.timeIntervalSince1970, 0.01, @"matches NSISO8601DateFormatter");

    const char *noFrac = "2026-01-02T03:04:05Z";
    NSTimeInterval t2 = [CBUsage parseISO8601:noFrac length:strlen(noFrac)];
    CBCheck(t2 > 0, @"parses without fractional seconds",
            [NSString stringWithFormat:@"got %f", t2]);

    const char *garbage = "not-a-timestamp-at-all";
    CBCheck([CBUsage parseISO8601:garbage length:strlen(garbage)] < 0,
            @"rejects malformed input", @"");
    CBCheck([CBUsage parseISO8601:"short" length:5] < 0, @"rejects short input", @"");
    CBCheck([CBUsage parseISO8601:NULL length:0] < 0, @"rejects NULL", @"");

    // Month boundary, to catch an off-by-one in the tm conversion.
    const char *jan1 = "1970-01-01T00:00:00Z";
    CBCheckClose([CBUsage parseISO8601:jan1 length:strlen(jan1)], 0, 0.001, @"epoch == 0");
}

static void TestTokenMath(void) {
    printf("\nToken math\n");

    CBTokens t = {.input = 1000, .output = 500, .cacheCreation = 2000, .cacheRead = 10000};

    CBCheckClose([CBUsage totalTokens:t], 13500, 0.001, @"totalTokens sums every field");
    CBCheckClose(CBTokensPrompt(t), 13000, 0.001, @"prompt excludes output");
    // 1000 + 500 + 2000*1.25 + 10000*0.1 = 5000
    CBCheckClose([CBUsage weightedTokens:t], 5000, 0.001, @"weightedTokens applies cache rates");

    CBTokens zero = CBTokensZero();
    CBCheckClose([CBUsage totalTokens:zero], 0, 0.001, @"zero tokens total zero");

    CBTokens sum = CBTokensAdd(t, t);
    CBCheckClose(sum.input, 2000, 0.001, @"CBTokensAdd adds input");
    CBCheckClose(sum.cacheRead, 20000, 0.001, @"CBTokensAdd adds cacheRead");
}

static void TestModelSpecs(void) {
    printf("\nModel specs\n");

    CBModelSpec opus = [CBUsage specForModel:@"claude-opus-4-8"];
    CBCheckClose(opus.contextWindow, 1000000, 1, @"opus-4-8 context window");
    CBCheckClose(opus.inputPerMTok, 5.0, 0.001, @"opus-4-8 input price");
    CBCheckClose(opus.outputPerMTok, 25.0, 0.001, @"opus-4-8 output price");

    CBModelSpec haiku = [CBUsage specForModel:@"claude-haiku-4-5"];
    CBCheckClose(haiku.contextWindow, 200000, 1, @"haiku-4-5 context window");

    // The key honesty property: unknown models must not get a fabricated
    // window, so the UI falls back to raw token counts.
    CBModelSpec unknown = [CBUsage specForModel:@"some-future-model"];
    CBCheckClose(unknown.contextWindow, 0, 0.001, @"unknown model has no window");
    CBCheckClose(unknown.inputPerMTok, 0, 0.001, @"unknown model has no price");

    CBModelSpec nilSpec = [CBUsage specForModel:nil];
    CBCheckClose(nilSpec.contextWindow, 0, 0.001, @"nil model is safe");

    CBTokens t = {.input = 1000000, .output = 0, .cacheCreation = 0, .cacheRead = 0};
    CBCheckClose([CBUsage costForTokens:t model:@"claude-opus-4-8"], 5.0, 0.001,
                 @"1M input tokens on opus-4-8 == $5");
    CBCheck([CBUsage costForTokens:t model:@"some-future-model"] < 0,
            @"unknown model yields no cost estimate", @"");

    [CBUsage applyModelOverrides:@{@"my-model": @{@"contextWindow": @123456,
                                                  @"inputPerMTok": @2,
                                                  @"outputPerMTok": @8}}];
    CBModelSpec override = [CBUsage specForModel:@"my-model"];
    CBCheckClose(override.contextWindow, 123456, 1, @"config override registers a window");
}

static void TestSampleParsing(void) {
    printf("\nTranscript sample parsing\n");

    NSString *line = @"{\"type\":\"assistant\",\"sessionId\":\"abc-123\","
                      "\"timestamp\":\"2026-11-30T17:05:08.175Z\","
                      "\"message\":{\"model\":\"claude-opus-4-8\",\"usage\":{"
                      "\"input_tokens\":26317,\"cache_creation_input_tokens\":3247,"
                      "\"cache_read_input_tokens\":15946,\"output_tokens\":2009}}}";
    CBUsageSample *s = [CBTranscript sampleFromLine:D(line)];
    CBCheck(s != nil, @"parses a real assistant line", @"got nil");
    if (s) {
        CBCheckEqualString(s.model, @"claude-opus-4-8", @"reads model id");
        CBCheckEqualString(s.sessionId, @"abc-123", @"reads session id");
        CBCheckClose(s.tokens.input, 26317, 0.001, @"reads input_tokens");
        CBCheckClose(s.tokens.cacheRead, 15946, 0.001, @"reads cache_read_input_tokens");
        CBCheckClose(s.tokens.cacheCreation, 3247, 0.001, @"reads cache_creation_input_tokens");
        CBCheckClose(s.tokens.output, 2009, 0.001, @"reads output_tokens");
        CBCheck(s.timestamp > 0, @"reads timestamp", @"");
    }

    CBCheck([CBTranscript sampleFromLine:D(@"{\"type\":\"user\",\"message\":{}}")] == nil,
            @"skips user lines", @"");
    CBCheck([CBTranscript sampleFromLine:D(@"not json at all")] == nil,
            @"survives malformed JSON", @"");
    CBCheck([CBTranscript sampleFromLine:D(@"")] == nil, @"survives empty line", @"");
    CBCheck([CBTranscript sampleFromLine:
                D(@"{\"type\":\"assistant\",\"message\":{\"usage\":{\"output_tokens\":5}}}")] == nil,
            @"skips assistant line with no timestamp", @"");
}

static void TestActivityExtraction(void) {
    printf("\nActivity extraction\n");

    NSString *toolLine = @"{\"type\":\"assistant\",\"timestamp\":\"2026-11-30T17:05:08.175Z\","
                          "\"message\":{\"content\":[{\"type\":\"tool_use\",\"name\":\"Bash\","
                          "\"input\":{\"command\":\"npm test\"}}]}}";
    CBActivity *a = [CBTranscript activityFromTail:D(toolLine)];
    CBCheck(a.state == CBActivityStateTool, @"detects a running tool",
            [NSString stringWithFormat:@"state %ld", (long)a.state]);
    CBCheckEqualString([a displayText], @"Bash: npm test", @"formats Bash command");

    NSString *readLine = @"{\"type\":\"assistant\",\"timestamp\":\"2026-11-30T17:05:08Z\","
                          "\"message\":{\"content\":[{\"type\":\"tool_use\",\"name\":\"Read\","
                          "\"input\":{\"file_path\":\"/a/b/CBUsage.m\"}}]}}";
    CBCheckEqualString([[CBTranscript activityFromTail:D(readLine)] displayText],
                       @"Read: CBUsage.m", @"shows basename for file tools");

    NSString *textLine = @"{\"type\":\"assistant\",\"timestamp\":\"2026-11-30T17:05:08Z\","
                          "\"message\":{\"content\":[{\"type\":\"text\",\"text\":\"Done.\"}]}}";
    CBCheck([CBTranscript activityFromTail:D(textLine)].state == CBActivityStateIdle,
            @"text-only assistant turn reads as idle", @"");

    NSString *userLine = @"{\"type\":\"user\",\"timestamp\":\"2026-11-30T17:05:08Z\","
                          "\"message\":{\"content\":\"hi\"}}";
    CBCheck([CBTranscript activityFromTail:D(userLine)].state == CBActivityStateThinking,
            @"user turn reads as thinking", @"");

    CBCheck([CBTranscript activityFromTail:D(@"")].state == CBActivityStateUnknown,
            @"empty tail is unknown", @"");

    // A tail usually starts mid-line; the truncated first line must not throw
    // off the result taken from the last complete line.
    NSString *truncated = [NSString stringWithFormat:@"ken\":123}}}\n%@", toolLine];
    CBCheck([CBTranscript activityFromTail:D(truncated)].state == CBActivityStateTool,
            @"tolerates a partial leading line", @"");

    // The newest entry wins, even when older tool calls appear earlier.
    NSString *multi = [NSString stringWithFormat:@"%@\n%@", toolLine, textLine];
    CBCheck([CBTranscript activityFromTail:D(multi)].state == CBActivityStateIdle,
            @"uses the last line, not the first", @"");
}

static void TestLineSplitting(void) {
    printf("\nLine splitting\n");

    NSArray<NSData *> *lines = [CBTranscript splitLines:D(@"a\nbb\n\nccc")];
    CBCheck(lines.count == 3, @"drops empty lines",
            [NSString stringWithFormat:@"got %lu", (unsigned long)lines.count]);
    CBCheck([CBTranscript splitLines:D(@"")].count == 0, @"empty data yields no lines", @"");
    CBCheck([CBTranscript splitLines:D(@"only")].count == 1,
            @"unterminated final line is kept", @"");

    CBCheck(CBDataContainsToken(D(@"xx output_tokens yy"), "output_tokens"),
            @"token search finds a match", @"");
    CBCheck(!CBDataContainsToken(D(@"nothing here"), "output_tokens"),
            @"token search rejects a non-match", @"");
    CBCheck(!CBDataContainsToken(D(@"abc"), "much-longer-than-haystack"),
            @"token longer than data is safe", @"");
}

static void TestSummation(void) {
    printf("\nSample summation\n");

    NSTimeInterval now = 1000000;
    NSMutableArray<CBUsageSample *> *samples = [NSMutableArray array];
    for (int i = 0; i < 5; i++) {
        CBUsageSample *s = [CBUsageSample new];
        s.timestamp = now - (i * 3600);  // one per hour going back
        s.model = @"claude-opus-4-8";
        s.sessionId = (i % 2 == 0) ? @"A" : @"B";
        s.tokens = (CBTokens){.input = 100, .output = 10, .cacheCreation = 0, .cacheRead = 0};
        [samples addObject:s];
    }

    CBTokens all = [CBUsage sumSamples:samples since:0];
    CBCheckClose(all.input, 500, 0.001, @"sums every sample");

    CBTokens recent = [CBUsage sumSamples:samples since:now - 7200];
    CBCheckClose(recent.input, 300, 0.001, @"respects the since cutoff");

    CBTokens sessionA = [CBUsage sumSamples:samples since:0 sessionId:@"A"];
    CBCheckClose(sessionA.input, 300, 0.001, @"filters by session id");

    CBTokens none = [CBUsage sumSamples:@[] since:0];
    CBCheckClose(none.input, 0, 0.001, @"empty array sums to zero");

    CBCheckClose([CBUsage costForSamples:samples since:0], (500.0 / 1e6) * 5.0 + (50.0 / 1e6) * 25.0,
                 0.0001, @"cost sums across samples");

    // Regression: when no sample has published pricing the total must come
    // back as "unknown" (-1), not 0 — otherwise the UI renders "$0.00" and
    // implies the usage was free.
    NSMutableArray<CBUsageSample *> *unpriced = [NSMutableArray array];
    for (int i = 0; i < 3; i++) {
        CBUsageSample *s = [CBUsageSample new];
        s.timestamp = now;
        s.model = @"model-with-no-published-price";
        s.sessionId = @"A";
        s.tokens = (CBTokens){.input = 1000, .output = 100, .cacheCreation = 0, .cacheRead = 0};
        [unpriced addObject:s];
    }
    CBCheck([CBUsage costForSamples:unpriced since:0] < 0,
            @"all-unpriced samples report unknown cost, not zero", @"");
    CBCheckEqualString([CBFormat currency:[CBUsage costForSamples:unpriced since:0]], @"—",
                       @"unknown total renders as a dash");

    // A mix should still report the part it can price.
    NSMutableArray<CBUsageSample *> *mixed = [NSMutableArray arrayWithArray:unpriced];
    [mixed addObjectsFromArray:samples];
    CBCheck([CBUsage costForSamples:mixed since:0] > 0,
            @"mixed samples report the priced portion", @"");
}

static void TestFormatting(void) {
    printf("\nFormatting\n");

    CBCheckEqualString([CBFormat compactTokens:0], @"0", @"zero tokens");
    CBCheckEqualString([CBFormat compactTokens:940], @"940", @"sub-1k tokens");
    CBCheckEqualString([CBFormat compactTokens:1500], @"1.5k", @"1.5k");
    CBCheckEqualString([CBFormat compactTokens:46000], @"46k", @"46k");
    CBCheckEqualString([CBFormat compactTokens:1000000], @"1.00M", @"1M");
    CBCheckEqualString([CBFormat compactTokens:-5], @"0", @"negative clamps to zero");

    CBCheckEqualString([CBFormat percent:0.0612], @"6%", @"rounds percent");
    CBCheckEqualString([CBFormat percent:1.4], @"140%", @"over 100% is not clamped");
    CBCheckEqualString([CBFormat percent:-1], @"0%", @"negative percent clamps");

    CBCheckEqualString([CBFormat currency:1.2345], @"$1.23", @"currency rounds");
    CBCheckEqualString([CBFormat currency:-1], @"—", @"unknown cost renders as a dash");
    CBCheckEqualString([CBFormat currency:0.002], @"<$0.01", @"tiny cost");

    CBCheckEqualString([CBFormat countdownUntil:1000 from:1000], @"now", @"countdown at zero");
    CBCheckEqualString([CBFormat countdownUntil:1000 + 840 from:1000], @"14m", @"minutes");
    CBCheckEqualString([CBFormat countdownUntil:1000 + 4920 from:1000], @"1h22m", @"hours");
}

static void TestSessionParsing(void) {
    printf("\nSession registry parsing\n");

    NSDictionary *json = @{
        @"pid": @43393,
        @"sessionId": @"31841c3d-3d53-428c-a2ff-a014668b8123",
        @"cwd": @"/Users/x/project",
        @"name": @"my session",
        @"status": @"idle",
    };
    CBSessionInfo *s = [CBSessions sessionFromJSON:json];
    CBCheck(s != nil, @"parses a session file", @"got nil");
    if (s) {
        CBCheck(s.pid == 43393, @"reads pid", @"");
        CBCheckEqualString(s.cwd, @"/Users/x/project", @"reads cwd");
        CBCheckEqualString(s.status, @"idle", @"reads status");
    }

    // A derived name is a folder slug plus an instance suffix
    // ("claude-code-c5") and must be distinguishable from a real title.
    CBCheckEqualString(s.nameSource ?: @"", @"", @"real titles carry no nameSource");
    CBSessionInfo *derived = [CBSessions sessionFromJSON:@{
        @"sessionId": @"x", @"pid": @1,
        @"name": @"claude-code-c5", @"nameSource": @"derived",
    }];
    CBCheckEqualString(derived.nameSource, @"derived", @"reads nameSource");

    // Title resolution — the reason "claude-code-c5" used to show on the bar.
    CBCheckEqualString([CBSessions displayTitleForName:@"claude-code-c5"
                                            nameSource:@"derived"
                                                   cwd:@"/Users/x/Claude code"
                                               aiTitle:@"Build touch bar app"],
                       @"Build touch bar app", @"AI title wins over a derived slug");

    CBCheckEqualString([CBSessions displayTitleForName:@"claude-code-c5"
                                            nameSource:@"derived"
                                                   cwd:@"/Users/x/Claude code"
                                               aiTitle:nil],
                       @"Claude code", @"derived slug falls back to the folder");

    CBCheckEqualString([CBSessions displayTitleForName:@"Eco Water landing page"
                                            nameSource:nil
                                                   cwd:@"/Users/x/eco"
                                               aiTitle:nil],
                       @"Eco Water landing page", @"a real name is kept");

    CBCheckEqualString([CBSessions displayTitleForName:@"Eco Water landing page"
                                            nameSource:nil
                                                   cwd:@"/Users/x/eco"
                                               aiTitle:@"Continue Eco Water"],
                       @"Continue Eco Water", @"AI title outranks a real name too");

    CBCheck([CBSessions displayTitleForName:nil nameSource:nil cwd:nil aiTitle:nil] == nil,
            @"no sources yields nil", @"");

    CBCheck([CBSessions sessionFromJSON:@{}] == nil, @"rejects a session with no id", @"");
    CBCheck([CBSessions sessionFromJSON:(id)@"nope"] == nil, @"rejects a non-dictionary", @"");
    // Older session files omit status/name entirely.
    CBSessionInfo *minimal = [CBSessions sessionFromJSON:@{@"sessionId": @"x", @"pid": @1}];
    CBCheck(minimal != nil && minimal.status == nil, @"tolerates missing optional fields", @"");
}

static void TestCommandOrdering(void) {
    printf("\nCommand ordering\n");

    NSArray<NSString *> *names = @[@"zebra", @"compact", @"alpha", @"usage"];
    NSMutableArray<CBCommand *> *cmds = [NSMutableArray array];
    for (NSString *n in names) {
        CBCommand *c = [CBCommand new];
        c.name = n;
        [cmds addObject:c];
    }

    NSArray<CBCommand *> *sorted =
        [CBCommands sortCommands:cmds
                       favorites:@[@"usage", @"compact"]
                       useCounts:@{@"zebra": @99}];

    CBCheckEqualString(sorted[0].name, @"usage", @"first favorite leads");
    CBCheckEqualString(sorted[1].name, @"compact", @"favorites keep their order");
    CBCheckEqualString(sorted[2].name, @"zebra", @"most-used comes next");
    CBCheckEqualString(sorted[3].name, @"alpha", @"remainder is alphabetical");

    // A favorite written with a leading slash should still match.
    NSArray<CBCommand *> *slashed =
        [CBCommands sortCommands:cmds favorites:@[@"/alpha"] useCounts:@{}];
    CBCheckEqualString(slashed[0].name, @"alpha", @"favorites tolerate a leading slash");

    CBCheck([CBCommands builtinCommandNames].count > 20, @"builtin catalog is populated",
            [NSString stringWithFormat:@"got %lu",
             (unsigned long)[CBCommands builtinCommandNames].count]);
    CBCheck([[CBCommands builtinCommandNames] containsObject:@"compact"],
            @"builtin catalog includes /compact", @"");
}

static void TestLiveData(void) {
    printf("\nLive data (this machine)\n");

    CBTranscriptScanner *scanner = [CBTranscriptScanner new];
    NSDate *start = [NSDate date];
    [scanner refresh];
    NSTimeInterval elapsed = -[start timeIntervalSinceNow];

    printf("       scanned in %.2fs, %lu samples in the last 7 days\n",
           elapsed, (unsigned long)scanner.samples.count);
    CBCheck(elapsed < 20.0, @"initial scan completes promptly",
            [NSString stringWithFormat:@"took %.2fs", elapsed]);

    // Incremental: a second pass has nothing new to read and must be fast.
    NSDate *s2 = [NSDate date];
    [scanner refresh];
    NSTimeInterval elapsed2 = -[s2 timeIntervalSinceNow];
    printf("       incremental refresh in %.3fs\n", elapsed2);
    CBCheck(elapsed2 < elapsed + 0.5, @"incremental refresh is not slower than the first",
            [NSString stringWithFormat:@"%.3fs vs %.3fs", elapsed2, elapsed]);

    // Samples must come back in chronological order.
    BOOL ordered = YES;
    for (NSUInteger i = 1; i < scanner.samples.count; i++) {
        if (scanner.samples[i].timestamp < scanner.samples[i - 1].timestamp) {
            ordered = NO;
            break;
        }
    }
    CBCheck(ordered, @"samples are sorted by timestamp", @"");

    if (scanner.samples.count > 0) {
        CBTokens today = [CBUsage sumSamples:scanner.samples since:[CBUsage startOfToday]];
        printf("       today: %s tokens, %s\n",
               [CBFormat compactTokens:[CBUsage totalTokens:today]].UTF8String,
               [CBFormat currency:[CBUsage costForSamples:scanner.samples
                                                    since:[CBUsage startOfToday]]].UTF8String);

        NSCountedSet *models = [NSCountedSet set];
        for (CBUsageSample *s in scanner.samples) [models addObject:s.model];
        for (NSString *m in models) {
            CBModelSpec spec = [CBUsage specForModel:m];
            printf("       model %-22s x%-4lu window=%s\n", m.UTF8String,
                   (unsigned long)[models countForObject:m],
                   spec.contextWindow > 0
                       ? [CBFormat compactTokens:spec.contextWindow].UTF8String
                       : "unknown (raw tokens shown)");
        }
    }

    CBSessions *sessions = [CBSessions new];
    NSArray<CBSessionInfo *> *live = [sessions currentSessionsWithScanner:scanner];
    printf("       %lu live session(s)\n", (unsigned long)live.count);
    for (CBSessionInfo *s in live) {
        NSString *aiTitle = [scanner titleForSessionId:s.sessionId];
        printf("       pid %-6d name=%-22s source=%-8s\n", s.pid,
               (s.name ?: @"-").UTF8String, (s.nameSource ?: @"-").UTF8String);
        printf("                   title=%s\n",
               aiTitle.length ? aiTitle.UTF8String : "(none — will fall back)");
    }
    // Every live session should resolve to a transcript; if not, the
    // sessionId -> path lookup is broken.
    BOOL allResolved = YES;
    for (CBSessionInfo *s in live) if (!s.transcriptPath) allResolved = NO;
    CBCheck(live.count == 0 || allResolved,
            @"every live session resolves to a transcript file", @"");
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        printf("ClaudeBar self-tests\n====================\n");

        TestISO8601();
        TestTokenMath();
        TestModelSpecs();
        TestSampleParsing();
        TestActivityExtraction();
        TestLineSplitting();
        TestSummation();
        TestFormatting();
        TestSessionParsing();
        TestCommandOrdering();
        TestLiveData();

        printf("\n====================\n%d passed, %d failed\n", gPassed, gFailed);
        return gFailed == 0 ? 0 : 1;
    }
}
