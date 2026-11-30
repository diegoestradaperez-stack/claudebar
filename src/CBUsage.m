#import "CBUsage.h"
#include <time.h>
#include <string.h>
#include <stdlib.h>

// Published values from the Anthropic model catalog. Models absent from this
// table get a zero spec; the UI then shows raw tokens instead of a percentage
// or a dollar figure, rather than inventing a denominator.
static NSDictionary *CBBuiltinSpecs(void) {
    static NSDictionary *specs;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        specs = @{
            // model id          : @[context window, $/MTok in, $/MTok out]
            @"claude-fable-5"    : @[@1000000, @10.0, @50.0],
            @"claude-mythos-5"   : @[@1000000, @10.0, @50.0],
            @"claude-opus-4-8"   : @[@1000000, @5.0,  @25.0],
            @"claude-opus-4-7"   : @[@1000000, @5.0,  @25.0],
            @"claude-opus-4-6"   : @[@1000000, @5.0,  @25.0],
            @"claude-sonnet-5"   : @[@1000000, @3.0,  @15.0],
            @"claude-sonnet-4-6" : @[@1000000, @3.0,  @15.0],
            @"claude-haiku-4-5"  : @[@200000,  @1.0,  @5.0],
        };
    });
    return specs;
}

static NSMutableDictionary *gOverrides = nil;

@implementation CBUsage

+ (void)applyModelOverrides:(NSDictionary *)overrides {
    if (![overrides isKindOfClass:NSDictionary.class]) return;
    if (!gOverrides) gOverrides = [NSMutableDictionary dictionary];
    [overrides enumerateKeysAndObjectsUsingBlock:^(id key, id val, BOOL *stop) {
        if ([key isKindOfClass:NSString.class] && [val isKindOfClass:NSDictionary.class]) {
            gOverrides[key] = val;
        }
    }];
}

+ (CBModelSpec)specForModel:(NSString *)model {
    CBModelSpec spec = {0, 0, 0};
    if (![model isKindOfClass:NSString.class] || model.length == 0) return spec;

    NSDictionary *ov = gOverrides[model];
    if ([ov isKindOfClass:NSDictionary.class]) {
        spec.contextWindow = [ov[@"contextWindow"] doubleValue];
        spec.inputPerMTok  = [ov[@"inputPerMTok"] doubleValue];
        spec.outputPerMTok = [ov[@"outputPerMTok"] doubleValue];
        return spec;
    }

    NSArray *a = CBBuiltinSpecs()[model];
    if (a.count == 3) {
        spec.contextWindow = [a[0] doubleValue];
        spec.inputPerMTok  = [a[1] doubleValue];
        spec.outputPerMTok = [a[2] doubleValue];
    }
    return spec;
}

+ (double)weightedTokens:(CBTokens)t {
    return t.input + t.output + (t.cacheCreation * 1.25) + (t.cacheRead * 0.1);
}

+ (double)totalTokens:(CBTokens)t {
    return t.input + t.output + t.cacheCreation + t.cacheRead;
}

+ (double)costForTokens:(CBTokens)t model:(NSString *)model {
    CBModelSpec spec = [self specForModel:model];
    if (spec.inputPerMTok <= 0 || spec.outputPerMTok <= 0) return -1;
    double inputEquivalent = t.input + (t.cacheCreation * 1.25) + (t.cacheRead * 0.1);
    return (inputEquivalent / 1e6) * spec.inputPerMTok
         + (t.output / 1e6) * spec.outputPerMTok;
}

+ (CBTokens)sumSamples:(NSArray<CBUsageSample *> *)samples since:(NSTimeInterval)since {
    return [self sumSamples:samples since:since sessionId:nil];
}

+ (CBTokens)sumSamples:(NSArray<CBUsageSample *> *)samples
                 since:(NSTimeInterval)since
             sessionId:(NSString *)sessionId {
    CBTokens total = CBTokensZero();
    for (CBUsageSample *s in samples) {
        if (s.timestamp < since) continue;
        if (sessionId && ![s.sessionId isEqualToString:sessionId]) continue;
        total = CBTokensAdd(total, s.tokens);
    }
    return total;
}

+ (double)costForSamples:(NSArray<CBUsageSample *> *)samples since:(NSTimeInterval)since {
    double total = 0;
    BOOL anyPriced = NO;
    for (CBUsageSample *s in samples) {
        if (s.timestamp < since) continue;
        double c = [self costForTokens:s.tokens model:s.model];
        if (c < 0) continue;  // unpriced model — can't attribute a cost
        anyPriced = YES;
        total += c;
    }
    // Returning 0 here would render as "$0.00", which reads as "this was free"
    // rather than "no pricing is published for these models".
    return anyPriced ? total : -1;
}

+ (NSTimeInterval)startOfToday {
    NSCalendar *cal = NSCalendar.currentCalendar;
    NSDate *start = [cal startOfDayForDate:[NSDate date]];
    return start.timeIntervalSince1970;
}

+ (NSTimeInterval)parseISO8601:(nullable const char *)s length:(size_t)len {
    // Expected: YYYY-MM-DDTHH:MM:SS[.mmm]Z  (minimum 20 chars)
    if (!s || len < 20) return -1;
    if (s[4] != '-' || s[7] != '-' || s[10] != 'T' || s[13] != ':' || s[16] != ':') return -1;

    #define CB_D(i) (s[i] >= '0' && s[i] <= '9' ? s[i] - '0' : -1)
    int year  = CB_D(0) * 1000 + CB_D(1) * 100 + CB_D(2) * 10 + CB_D(3);
    int month = CB_D(5) * 10 + CB_D(6);
    int day   = CB_D(8) * 10 + CB_D(9);
    int hour  = CB_D(11) * 10 + CB_D(12);
    int min   = CB_D(14) * 10 + CB_D(15);
    int sec   = CB_D(17) * 10 + CB_D(18);
    #undef CB_D

    if (year < 1970 || month < 1 || month > 12 || day < 1 || day > 31) return -1;
    if (hour < 0 || hour > 23 || min < 0 || min > 59 || sec < 0 || sec > 60) return -1;

    struct tm tmv;
    memset(&tmv, 0, sizeof(tmv));
    tmv.tm_year = year - 1900;
    tmv.tm_mon  = month - 1;
    tmv.tm_mday = day;
    tmv.tm_hour = hour;
    tmv.tm_min  = min;
    tmv.tm_sec  = sec;
    time_t t = timegm(&tmv);
    if (t == (time_t)-1) return -1;

    double frac = 0;
    if (len > 20 && s[19] == '.') {
        double scale = 0.1;
        for (size_t i = 20; i < len && s[i] >= '0' && s[i] <= '9'; i++) {
            frac += (s[i] - '0') * scale;
            scale /= 10.0;
        }
    }
    return (NSTimeInterval)t + frac;
}

@end
