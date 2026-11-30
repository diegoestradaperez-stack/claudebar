// Discovers running Claude Code sessions from ~/.claude/sessions/.
#import <Foundation/Foundation.h>
#import "CBModels.h"
#import "CBTranscript.h"

NS_ASSUME_NONNULL_BEGIN

@interface CBSessions : NSObject

/// Directory holding the per-process session registry. Defaults to
/// ~/.claude/sessions.
@property (nonatomic, copy) NSString *sessionsDir;

/// Live sessions (process still running), most recently active first.
/// `scanner` resolves each session's transcript path.
- (NSArray<CBSessionInfo *> *)currentSessionsWithScanner:(CBTranscriptScanner *)scanner;

/// The session the user is most likely looking at: the live one whose
/// transcript changed most recently.
- (nullable CBSessionInfo *)activeSessionWithScanner:(CBTranscriptScanner *)scanner;

/// Parses one session registry file. Exposed for the self-tests.
+ (nullable CBSessionInfo *)sessionFromJSON:(NSDictionary *)json;

@end

NS_ASSUME_NONNULL_END
