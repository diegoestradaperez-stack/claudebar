// Number and label formatting for the narrow Touch Bar strip.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface CBFormat : NSObject

/// 940 -> "940", 12400 -> "12.4k", 1840000 -> "1.84M"
+ (NSString *)compactTokens:(double)tokens;

/// 0.062 -> "6%", 1.4 -> "140%". Clamped at 0.
+ (NSString *)percent:(double)fraction;

/// 1.2345 -> "$1.23". Negative input (unknown pricing) -> "—".
+ (NSString *)currency:(double)usd;

/// Seconds until a time, as "1h22m" / "14m" / "now".
+ (NSString *)countdownUntil:(NSTimeInterval)target from:(NSTimeInterval)now;

@end

NS_ASSUME_NONNULL_END
