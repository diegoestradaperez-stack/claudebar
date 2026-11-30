// The slash-command catalog shown on the Touch Bar.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, CBCommandSource) {
    CBCommandSourceBuiltin = 0,
    CBCommandSourceUser,     // ~/.claude/commands
    CBCommandSourceProject,  // <cwd>/.claude/commands
    CBCommandSourcePlugin,   // a plugin's commands/*.md
    CBCommandSourceConfig,   // extraCommands in config.json
    CBCommandSourceSkill,    // a skill bundle (<dir>/<name>/SKILL.md)
};

@interface CBCommand : NSObject
@property (nonatomic, copy) NSString *name;    // without the leading slash
@property (nonatomic) CBCommandSource source;
/// Text typed into the focused app, e.g. "/code-review ".
- (NSString *)insertionText;
- (NSString *)displayTitle;
@end

@interface CBCommands : NSObject

+ (instancetype)shared;

/// Everything, favorites first, then most-used, then alphabetical.
@property (nonatomic, readonly) NSArray<CBCommand *> *commands;

/// Slash commands only — skills are excluded so the two strips stay distinct.
@property (nonatomic, readonly) NSArray<CBCommand *> *slashCommands;

/// Skill bundles only.
@property (nonatomic, readonly) NSArray<CBCommand *> *skills;

/// Extra directory to search for project commands (the active session's cwd).
@property (nonatomic, copy, nullable) NSString *projectDirectory;

- (void)reload;

/// Bumps a command's use count and re-sorts. Persisted across launches.
- (void)recordUseOfCommand:(NSString *)name;

/// The built-in Claude Code command list.
+ (NSArray<NSString *> *)builtinCommandNames;

/// Ordering helper, split out so the self-tests can exercise it directly.
+ (NSArray<CBCommand *> *)sortCommands:(NSArray<CBCommand *> *)commands
                             favorites:(NSArray<NSString *> *)favorites
                             useCounts:(NSDictionary<NSString *, NSNumber *> *)useCounts;

@end

NS_ASSUME_NONNULL_END
