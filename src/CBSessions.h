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

/// Best human-readable label for a session.
///
/// Claude Code's own AI title ("Build touch bar app…") wins. The registry's
/// `name` is only useful when it isn't a derived slug — a derived one is the
/// folder plus an instance suffix ("claude-code-c5") and tells the user
/// nothing, so the folder name itself is a better fallback.
+ (nullable NSString *)displayTitleForName:(nullable NSString *)name
                                nameSource:(nullable NSString *)nameSource
                                       cwd:(nullable NSString *)cwd
                                   aiTitle:(nullable NSString *)aiTitle;

@end

NS_ASSUME_NONNULL_END
