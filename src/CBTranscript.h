// Reads Claude Code transcript JSONL files.
//
// Transcripts are append-only and can reach tens of MB, so the scanner
// remembers a byte offset per file and only parses what was appended since the
// last pass. Lines are pre-filtered with a substring check before the JSON
// parser is involved.
#import <Foundation/Foundation.h>
#import "CBModels.h"

NS_ASSUME_NONNULL_BEGIN

/// Substring search over raw bytes, used to skip lines before paying for JSON.
BOOL CBDataContainsToken(NSData *data, const char *token);

@interface CBTranscript : NSObject

/// Parses one JSONL line into a usage sample. Returns nil for lines that carry
/// no assistant token usage. Exposed for the self-tests.
+ (nullable CBUsageSample *)sampleFromLine:(NSData *)line;

/// Splits a buffer on newlines, dropping empty lines.
+ (NSArray<NSData *> *)splitLines:(NSData *)data;

/// Derives the current activity from the tail of a transcript. `tail` should be
/// the last few hundred KB of the file; partial first lines are tolerated.
+ (CBActivity *)activityFromTail:(NSData *)tail;

/// Reads the last `maxBytes` of a file (or the whole file if smaller).
+ (nullable NSData *)tailOfFileAtPath:(NSString *)path maxBytes:(unsigned long long)maxBytes;

@end

/// Walks ~/.claude/projects/ and keeps a rolling window of usage samples.
@interface CBTranscriptScanner : NSObject

/// Samples newer than `retentionSeconds`, oldest first.
@property (nonatomic, readonly) NSArray<CBUsageSample *> *samples;

/// How far back to keep samples. Defaults to 7 days.
@property (nonatomic) NSTimeInterval retentionSeconds;

/// Root to scan. Defaults to ~/.claude/projects.
@property (nonatomic, copy) NSString *projectsRoot;

/// Picks up anything appended since the last call. Safe to call on a timer.
- (void)refresh;

/// Full path to `<sessionId>.jsonl` under any project directory, or nil.
- (nullable NSString *)transcriptPathForSessionId:(NSString *)sessionId;

/// The most recent AI-generated title seen for a session, or nil. Claude Code
/// writes these into the transcript as `{"type":"ai-title","aiTitle":…}` and
/// refreshes them as the conversation develops.
- (nullable NSString *)titleForSessionId:(NSString *)sessionId;

@end

NS_ASSUME_NONNULL_END
