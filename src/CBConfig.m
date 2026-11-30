#import "CBConfig.h"
#import "CBUsage.h"

@implementation CBConfig

+ (instancetype)shared {
    static CBConfig *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        shared = [CBConfig new];
        [shared writeDefaultsIfMissing];
        [shared load];
    });
    return shared;
}

- (instancetype)init {
    if ((self = [super init])) {
        _autoExpand = YES;
        _submitOnTap = NO;
        _trailingSpace = YES;
        // No budget by default. Plan limits are not published locally, and a
        // guessed denominator produces a meaningless percentage — so the
        // rolling windows show real weighted token totals until the user
        // calibrates a budget against /usage.
        _fiveHourBudget = 0;
        _weeklyBudget = 0;
        _favorites = @[@"code-review", @"compact", @"context", @"usage", @"model"];
        _extraCommands = @[];
        _hiddenCommands = @[];
    }
    return self;
}

- (NSString *)supportDir {
    return [NSHomeDirectory() stringByAppendingPathComponent:@".claudebar"];
}

- (NSString *)configPath {
    return [self.supportDir stringByAppendingPathComponent:@"config.json"];
}

- (void)writeDefaultsIfMissing {
    NSFileManager *fm = NSFileManager.defaultManager;
    [fm createDirectoryAtPath:self.supportDir withIntermediateDirectories:YES
                   attributes:nil error:NULL];
    if ([fm fileExistsAtPath:self.configPath]) return;

    NSDictionary *defaults = @{
        @"autoExpand": @(self.autoExpand),
        @"submitOnTap": @(self.submitOnTap),
        @"trailingSpace": @(self.trailingSpace),
        @"_comment_budgets": @"Cost-equivalent token budgets for the rolling "
                              "windows. Leave at 0 to display real weighted "
                              "token totals. Set a value only if you have "
                              "calibrated it against /usage — plan limits are "
                              "not published locally, so a guessed number "
                              "produces a meaningless percentage.",
        @"fiveHourBudget": @(self.fiveHourBudget),
        @"weeklyBudget": @(self.weeklyBudget),
        @"favorites": self.favorites,
        @"extraCommands": @[],
        @"hiddenCommands": @[],
        @"_comment_models": @"Context window and pricing for models missing "
                             "from the built-in table. Without an entry, "
                             "ClaudeBar shows raw tokens instead of a percentage.",
        @"models": @{
            @"claude-opus-5": @{
                @"contextWindow": @0,
                @"inputPerMTok": @0,
                @"outputPerMTok": @0,
            },
        },
    };
    NSData *data = [NSJSONSerialization dataWithJSONObject:defaults
                                                   options:NSJSONWritingPrettyPrinted
                                                     error:NULL];
    [data writeToFile:self.configPath atomically:YES];
}

- (void)load {
    NSData *data = [NSData dataWithContentsOfFile:self.configPath];
    if (!data) return;
    id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![json isKindOfClass:NSDictionary.class]) return;
    NSDictionary *d = json;

    if (d[@"autoExpand"])     _autoExpand = [d[@"autoExpand"] boolValue];
    if (d[@"submitOnTap"])    _submitOnTap = [d[@"submitOnTap"] boolValue];
    if (d[@"trailingSpace"])  _trailingSpace = [d[@"trailingSpace"] boolValue];
    if (d[@"fiveHourBudget"]) _fiveHourBudget = [d[@"fiveHourBudget"] doubleValue];
    if (d[@"weeklyBudget"])   _weeklyBudget = [d[@"weeklyBudget"] doubleValue];

    if ([d[@"favorites"] isKindOfClass:NSArray.class])      _favorites = d[@"favorites"];
    if ([d[@"extraCommands"] isKindOfClass:NSArray.class])  _extraCommands = d[@"extraCommands"];
    if ([d[@"hiddenCommands"] isKindOfClass:NSArray.class]) _hiddenCommands = d[@"hiddenCommands"];

    if ([d[@"models"] isKindOfClass:NSDictionary.class]) {
        _models = d[@"models"];
        // Entries with a zero window are placeholders; don't register them, so
        // the UI keeps falling back to raw token counts.
        NSMutableDictionary *real = [NSMutableDictionary dictionary];
        [_models enumerateKeysAndObjectsUsingBlock:^(id k, id v, BOOL *stop) {
            if ([v isKindOfClass:NSDictionary.class] &&
                ([v[@"contextWindow"] doubleValue] > 0 || [v[@"inputPerMTok"] doubleValue] > 0)) {
                real[k] = v;
            }
        }];
        if (real.count) [CBUsage applyModelOverrides:real];
    }
}

@end
