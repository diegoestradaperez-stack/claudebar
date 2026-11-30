// User settings, stored at ~/.claudebar/config.json and created on first run.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface CBConfig : NSObject

+ (instancetype)shared;

/// Take over the whole Touch Bar on launch so every command is one tap away.
@property (nonatomic) BOOL autoExpand;

/// Press Return after inserting a command. Off by default: a mis-tap should
/// never run anything.
@property (nonatomic) BOOL submitOnTap;

/// Append a trailing space after the command so arguments can be typed.
@property (nonatomic) BOOL trailingSpace;

/// Cost-equivalent token budgets used for the rolling-window estimates.
/// These are placeholders, not published limits — calibrate against /usage.
@property (nonatomic) double fiveHourBudget;
@property (nonatomic) double weeklyBudget;

/// Commands pinned to the front of the strip.
@property (nonatomic, copy) NSArray<NSString *> *favorites;

/// Extra commands to offer, as bare names without the leading slash.
@property (nonatomic, copy) NSArray<NSString *> *extraCommands;

/// Commands to hide.
@property (nonatomic, copy) NSArray<NSString *> *hiddenCommands;

/// Per-model {contextWindow, inputPerMTok, outputPerMTok} overrides, for
/// models not in the built-in table.
@property (nonatomic, copy, nullable) NSDictionary *models;

@property (nonatomic, readonly) NSString *configPath;
@property (nonatomic, readonly) NSString *supportDir;

- (void)load;
- (void)writeDefaultsIfMissing;

@end

NS_ASSUME_NONNULL_END
