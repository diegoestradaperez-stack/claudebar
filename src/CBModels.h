// Shared value types for ClaudeBar. No AppKit here — this header is also
// pulled into the self-test binary.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Raw token counts as reported in a transcript's `message.usage` object.
typedef struct {
    double input;
    double output;
    double cacheCreation;
    double cacheRead;
} CBTokens;

static inline CBTokens CBTokensZero(void) { return (CBTokens){0, 0, 0, 0}; }

static inline CBTokens CBTokensAdd(CBTokens a, CBTokens b) {
    return (CBTokens){a.input + b.input, a.output + b.output,
                      a.cacheCreation + b.cacheCreation, a.cacheRead + b.cacheRead};
}

/// Total prompt size for a single request — what fills the context window.
static inline double CBTokensPrompt(CBTokens t) {
    return t.input + t.cacheCreation + t.cacheRead;
}

/// One assistant response's usage, pinned to a point in time.
@interface CBUsageSample : NSObject
@property (nonatomic) NSTimeInterval timestamp;  // seconds since 1970, UTC
@property (nonatomic, copy) NSString *model;
@property (nonatomic, copy) NSString *sessionId;
@property (nonatomic) CBTokens tokens;
@end

/// What a live Claude Code session is doing right now.
typedef NS_ENUM(NSInteger, CBActivityState) {
    CBActivityStateUnknown = 0,
    CBActivityStateIdle,     // waiting on the user
    CBActivityStateThinking, // model is generating
    CBActivityStateTool,     // a tool is running
};

@interface CBActivity : NSObject
@property (nonatomic) CBActivityState state;
@property (nonatomic, copy, nullable) NSString *toolName;
@property (nonatomic, copy, nullable) NSString *detail;   // e.g. "npm test", "CBUsage.m"
@property (nonatomic) NSTimeInterval timestamp;
/// Short line for the Touch Bar, e.g. "Bash: npm test".
- (NSString *)displayText;
@end

/// A Claude Code process registered in ~/.claude/sessions/.
@interface CBSessionInfo : NSObject
@property (nonatomic, copy) NSString *sessionId;
@property (nonatomic) pid_t pid;
@property (nonatomic, copy, nullable) NSString *cwd;
@property (nonatomic, copy, nullable) NSString *name;
/// "derived" when Claude Code auto-generated `name` from the folder (e.g.
/// "claude-code-c5") rather than titling the conversation.
@property (nonatomic, copy, nullable) NSString *nameSource;
@property (nonatomic, copy, nullable) NSString *status;
@property (nonatomic, copy, nullable) NSString *transcriptPath;
@property (nonatomic) NSTimeInterval lastModified;
@property (nonatomic) BOOL alive;
@end

NS_ASSUME_NONNULL_END
