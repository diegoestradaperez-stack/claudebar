#import "CBCommands.h"
#import "CBConfig.h"

@implementation CBCommand

- (NSString *)insertionText {
    NSString *base = [@"/" stringByAppendingString:self.name];
    return CBConfig.shared.trailingSpace ? [base stringByAppendingString:@" "] : base;
}

- (NSString *)displayTitle {
    return [@"/" stringByAppendingString:self.name];
}

@end

@implementation CBCommands {
    NSMutableArray<CBCommand *> *_commands;
    NSMutableDictionary<NSString *, NSNumber *> *_useCounts;
}

+ (instancetype)shared {
    static CBCommands *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [CBCommands new]; [shared reload]; });
    return shared;
}

- (instancetype)init {
    if ((self = [super init])) {
        _commands = [NSMutableArray array];
        _useCounts = [NSMutableDictionary dictionary];
        [self loadUseCounts];
    }
    return self;
}

- (NSArray<CBCommand *> *)commands { return _commands; }

- (NSArray<CBCommand *> *)slashCommands {
    NSMutableArray *out = [NSMutableArray array];
    for (CBCommand *c in _commands) {
        if (c.source != CBCommandSourceSkill) [out addObject:c];
    }
    return out;
}

- (NSArray<CBCommand *> *)skills {
    NSMutableArray *out = [NSMutableArray array];
    for (CBCommand *c in _commands) {
        if (c.source == CBCommandSourceSkill) [out addObject:c];
    }
    return out;
}

+ (NSArray<NSString *> *)builtinCommandNames {
    return @[
        @"add-dir", @"agents", @"bug", @"clear", @"code-review", @"compact",
        @"config", @"context", @"cost", @"doctor", @"exit", @"export",
        @"help", @"hooks", @"ide", @"init", @"install-github-app", @"login",
        @"logout", @"mcp", @"memory", @"migrate-installer", @"model",
        @"permissions", @"pr-comments", @"privacy-settings",
        @"release-notes", @"resume", @"review", @"rewind", @"security-review",
        @"status", @"statusline", @"terminal-setup", @"todos", @"upgrade",
        @"usage", @"vim",
    ];
}

#pragma mark - Discovery

/// Each `*.md` directly inside a commands directory is one slash command.
- (void)addCommandsFromDirectory:(NSString *)dir
                          source:(CBCommandSource)source
                            into:(NSMutableDictionary<NSString *, CBCommand *> *)seen {
    if (dir.length == 0) return;
    NSFileManager *fm = NSFileManager.defaultManager;
    BOOL isDir = NO;
    if (![fm fileExistsAtPath:dir isDirectory:&isDir] || !isDir) return;

    for (NSString *f in [fm contentsOfDirectoryAtPath:dir error:NULL]) {
        if (![f.pathExtension isEqualToString:@"md"]) continue;
        NSString *name = f.stringByDeletingPathExtension;
        if (name.length == 0 || seen[name]) continue;
        CBCommand *c = [CBCommand new];
        c.name = name;
        c.source = source;
        seen[name] = c;
    }
}

/// Plugins expose commands at <plugin>/commands/*.md; the layout varies by
/// install location, so scan one level of plugin roots.
- (void)addPluginCommandsInto:(NSMutableDictionary<NSString *, CBCommand *> *)seen {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *home = NSHomeDirectory();
    NSArray<NSString *> *roots = @[
        [home stringByAppendingPathComponent:@".claude/plugins"],
        [home stringByAppendingPathComponent:@"Library/Application Support/Claude/plugins"],
    ];
    for (NSString *root in roots) {
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:root isDirectory:&isDir] || !isDir) continue;
        for (NSString *entry in [fm contentsOfDirectoryAtPath:root error:NULL]) {
            NSString *pluginDir = [root stringByAppendingPathComponent:entry];
            [self addCommandsFromDirectory:[pluginDir stringByAppendingPathComponent:@"commands"]
                                    source:CBCommandSourcePlugin
                                      into:seen];
            // Marketplace-style layout nests one more level.
            for (NSString *sub in [fm contentsOfDirectoryAtPath:pluginDir error:NULL]) {
                NSString *subDir = [pluginDir stringByAppendingPathComponent:sub];
                [self addCommandsFromDirectory:[subDir stringByAppendingPathComponent:@"commands"]
                                        source:CBCommandSourcePlugin
                                          into:seen];
            }
        }
    }
}

/// Each `<dir>/<name>/SKILL.md` is a skill invocable as `/<name>`.
- (void)addSkillsFromDirectory:(NSString *)skillsDir
                        source:(CBCommandSource)source
                          into:(NSMutableDictionary<NSString *, CBCommand *> *)seen {
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *entry in [fm contentsOfDirectoryAtPath:skillsDir error:NULL]) {
        NSString *manifest = [[skillsDir stringByAppendingPathComponent:entry]
                              stringByAppendingPathComponent:@"SKILL.md"];
        if (![fm fileExistsAtPath:manifest]) continue;
        if (entry.length == 0 || seen[entry]) continue;
        CBCommand *c = [CBCommand new];
        c.name = entry;
        c.source = source;
        seen[entry] = c;
    }
}

/// Skill bundles sit at varying depths depending on how they were installed
/// (`skills-plugin/<a>/<b>/skills`, `<a>/<b>/rpm/<plugin>/skills`, …), so walk
/// a bounded number of levels looking for directories named `skills`. The walk
/// never descends into a `skills` directory it has already matched.
- (void)findSkillsDirsUnder:(NSString *)root
                      depth:(NSInteger)depth
                       into:(NSMutableDictionary<NSString *, CBCommand *> *)seen {
    if (depth <= 0) return;
    NSFileManager *fm = NSFileManager.defaultManager;
    BOOL isDir = NO;
    if (![fm fileExistsAtPath:root isDirectory:&isDir] || !isDir) return;

    for (NSString *entry in [fm contentsOfDirectoryAtPath:root error:NULL]) {
        if ([entry hasPrefix:@"."]) continue;
        NSString *child = [root stringByAppendingPathComponent:entry];
        BOOL childIsDir = NO;
        if (![fm fileExistsAtPath:child isDirectory:&childIsDir] || !childIsDir) continue;

        if ([entry isEqualToString:@"skills"]) {
            [self addSkillsFromDirectory:child source:CBCommandSourceSkill into:seen];
            continue;  // don't recurse into individual skill bundles
        }
        [self findSkillsDirsUnder:child depth:depth - 1 into:seen];
    }
}

- (void)addSkillCommandsInto:(NSMutableDictionary<NSString *, CBCommand *> *)seen {
    NSString *home = NSHomeDirectory();

    // Explicit, shallow locations first.
    [self addSkillsFromDirectory:[home stringByAppendingPathComponent:@".claude/skills"]
                          source:CBCommandSourceSkill
                            into:seen];
    if (self.projectDirectory.length) {
        [self addSkillsFromDirectory:
            [self.projectDirectory stringByAppendingPathComponent:@".claude/skills"]
                              source:CBCommandSourceSkill
                                into:seen];
    }

    // Desktop-app plugin skills live several levels down under session ids.
    [self findSkillsDirsUnder:
        [home stringByAppendingPathComponent:
            @"Library/Application Support/Claude/local-agent-mode-sessions"]
                        depth:6
                         into:seen];
}

- (void)reload {
    NSMutableDictionary<NSString *, CBCommand *> *seen = [NSMutableDictionary dictionary];

    for (NSString *name in [CBCommands builtinCommandNames]) {
        CBCommand *c = [CBCommand new];
        c.name = name;
        c.source = CBCommandSourceBuiltin;
        seen[name] = c;
    }

    NSString *home = NSHomeDirectory();
    [self addCommandsFromDirectory:[home stringByAppendingPathComponent:@".claude/commands"]
                            source:CBCommandSourceUser
                              into:seen];
    if (self.projectDirectory.length) {
        [self addCommandsFromDirectory:
            [self.projectDirectory stringByAppendingPathComponent:@".claude/commands"]
                                source:CBCommandSourceProject
                                  into:seen];
    }
    [self addPluginCommandsInto:seen];
    [self addSkillCommandsInto:seen];

    for (NSString *name in CBConfig.shared.extraCommands) {
        if (![name isKindOfClass:NSString.class] || name.length == 0) continue;
        NSString *clean = [name hasPrefix:@"/"] ? [name substringFromIndex:1] : name;
        if (seen[clean]) continue;
        CBCommand *c = [CBCommand new];
        c.name = clean;
        c.source = CBCommandSourceConfig;
        seen[clean] = c;
    }

    for (NSString *hidden in CBConfig.shared.hiddenCommands) {
        if (![hidden isKindOfClass:NSString.class]) continue;
        NSString *clean = [hidden hasPrefix:@"/"] ? [hidden substringFromIndex:1] : hidden;
        [seen removeObjectForKey:clean];
    }

    _commands = [[CBCommands sortCommands:seen.allValues
                                favorites:CBConfig.shared.favorites
                                useCounts:_useCounts] mutableCopy];
}

#pragma mark - Ordering

+ (NSArray<CBCommand *> *)sortCommands:(NSArray<CBCommand *> *)commands
                             favorites:(NSArray<NSString *> *)favorites
                             useCounts:(NSDictionary<NSString *, NSNumber *> *)useCounts {
    NSMutableDictionary<NSString *, NSNumber *> *favRank = [NSMutableDictionary dictionary];
    [favorites enumerateObjectsUsingBlock:^(NSString *n, NSUInteger i, BOOL *stop) {
        if (![n isKindOfClass:NSString.class]) return;
        NSString *clean = [n hasPrefix:@"/"] ? [n substringFromIndex:1] : n;
        favRank[clean] = @(i);
    }];

    return [commands sortedArrayUsingComparator:^NSComparisonResult(CBCommand *a, CBCommand *b) {
        NSNumber *fa = favRank[a.name], *fb = favRank[b.name];
        if (fa && !fb) return NSOrderedAscending;
        if (fb && !fa) return NSOrderedDescending;
        if (fa && fb) return [fa compare:fb];

        NSInteger ua = [useCounts[a.name] integerValue];
        NSInteger ub = [useCounts[b.name] integerValue];
        if (ua != ub) return ua > ub ? NSOrderedAscending : NSOrderedDescending;

        return [a.name caseInsensitiveCompare:b.name];
    }];
}

#pragma mark - Use counts

- (NSString *)useCountsPath {
    return [CBConfig.shared.supportDir stringByAppendingPathComponent:@"usage-counts.json"];
}

- (void)loadUseCounts {
    NSData *data = [NSData dataWithContentsOfFile:[self useCountsPath]];
    if (!data) return;
    id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if ([json isKindOfClass:NSDictionary.class]) {
        _useCounts = [json mutableCopy];
    }
}

- (void)recordUseOfCommand:(NSString *)name {
    if (name.length == 0) return;
    _useCounts[name] = @([_useCounts[name] integerValue] + 1);
    NSData *data = [NSJSONSerialization dataWithJSONObject:_useCounts
                                                   options:NSJSONWritingPrettyPrinted
                                                     error:NULL];
    [data writeToFile:[self useCountsPath] atomically:YES];

    _commands = [[CBCommands sortCommands:_commands
                                favorites:CBConfig.shared.favorites
                                useCounts:_useCounts] mutableCopy];
}

@end
