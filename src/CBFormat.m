#import "CBFormat.h"

@implementation CBFormat

+ (NSString *)compactTokens:(double)tokens {
    if (tokens < 0) tokens = 0;
    if (tokens < 1000)      return [NSString stringWithFormat:@"%.0f", tokens];
    if (tokens < 10000)     return [NSString stringWithFormat:@"%.1fk", tokens / 1000.0];
    if (tokens < 1000000)   return [NSString stringWithFormat:@"%.0fk", tokens / 1000.0];
    if (tokens < 10000000)  return [NSString stringWithFormat:@"%.2fM", tokens / 1e6];
    return [NSString stringWithFormat:@"%.1fM", tokens / 1e6];
}

+ (NSString *)percent:(double)fraction {
    if (fraction < 0) fraction = 0;
    return [NSString stringWithFormat:@"%.0f%%", fraction * 100.0];
}

+ (NSString *)currency:(double)usd {
    if (usd < 0) return @"—";
    if (usd > 0 && usd < 0.01) return @"<$0.01";
    return [NSString stringWithFormat:@"$%.2f", usd];
}

+ (NSString *)countdownUntil:(NSTimeInterval)target from:(NSTimeInterval)now {
    double remaining = target - now;
    if (remaining <= 0) return @"now";
    int mins = (int)(remaining / 60.0);
    int hours = mins / 60;
    mins = mins % 60;
    if (hours > 0) return [NSString stringWithFormat:@"%dh%02dm", hours, mins];
    return [NSString stringWithFormat:@"%dm", mins];
}

@end
