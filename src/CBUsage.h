// Model constants and usage arithmetic. Pure functions — no I/O, no AppKit.
#import <Foundation/Foundation.h>
#import "CBModels.h"

NS_ASSUME_NONNULL_BEGIN

/// Published context window and per-MTok pricing for a model.
/// A window or price of 0 means "unknown" — callers must not invent one.
typedef struct {
    double contextWindow;   // tokens, 0 = unknown
    double inputPerMTok;    // USD, 0 = unknown
    double outputPerMTok;   // USD, 0 = unknown
} CBModelSpec;

@interface CBUsage : NSObject

/// Looks up a model by id. Unknown models return an all-zero spec rather than
/// a guess, so the UI can fall back to raw token counts.
+ (CBModelSpec)specForModel:(nullable NSString *)model;

/// Overrides / adds model specs from the user's config file.
+ (void)applyModelOverrides:(nullable NSDictionary *)overrides;

/// Cost-equivalent tokens: cache reads count 0.1x and cache writes 1.25x, the
/// same weighting the API uses for billing. This is what the rolling-window
/// budget estimate is measured in.
+ (double)weightedTokens:(CBTokens)t;

/// Raw total of every token field.
+ (double)totalTokens:(CBTokens)t;

/// USD estimate. Returns -1 when the model's pricing is unknown.
+ (double)costForTokens:(CBTokens)t model:(nullable NSString *)model;

/// Sums samples whose timestamp is >= `since`.
+ (CBTokens)sumSamples:(NSArray<CBUsageSample *> *)samples since:(NSTimeInterval)since;

/// Sums samples in [since, now] restricted to one session.
+ (CBTokens)sumSamples:(NSArray<CBUsageSample *> *)samples
                 since:(NSTimeInterval)since
             sessionId:(nullable NSString *)sessionId;

/// USD estimate across samples, skipping models with unknown pricing.
/// Returns -1 when none of the samples in range have published pricing.
+ (double)costForSamples:(NSArray<CBUsageSample *> *)samples since:(NSTimeInterval)since;

/// Start of the current local day, as seconds since 1970.
+ (NSTimeInterval)startOfToday;

/// Parses "2026-11-30T17:05:08.175Z" without NSDateFormatter (this runs on
/// every line of multi-MB transcripts). Returns -1 if it doesn't match.
+ (NSTimeInterval)parseISO8601:(nullable const char *)s length:(size_t)len;

@end

NS_ASSUME_NONNULL_END
