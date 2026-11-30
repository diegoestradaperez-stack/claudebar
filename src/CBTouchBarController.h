// Owns the Control Strip entry and the expanded ClaudeBar Touch Bar.
#import <AppKit/AppKit.h>
#import "CBModels.h"
#import "CBCommands.h"

NS_ASSUME_NONNULL_BEGIN

/// Everything the Touch Bar renders in one pass.
@interface CBSnapshot : NSObject
@property (nonatomic, copy) NSString *activityText;   // "Bash: npm test"
@property (nonatomic) CBActivityState state;
@property (nonatomic, copy) NSString *contextText;    // "ctx 46k/1M · 5%"
@property (nonatomic, copy) NSString *todayText;      // "today 1.84M · $4.12"
@property (nonatomic, copy) NSString *windowText;     // "5h 34% · wk 12% (est.)"
@property (nonatomic, copy) NSString *compactText;    // Control Strip label
@end

@interface CBTouchBarController : NSObject

/// NO when the private Touch Bar API is unavailable on this macOS build.
@property (nonatomic, readonly) BOOL available;
@property (nonatomic, readonly) BOOL expanded;

/// Installs the Control Strip entry.
- (void)install;
- (void)uninstall;

- (void)present;
- (void)dismiss;
- (void)toggle;

- (void)applySnapshot:(CBSnapshot *)snapshot;

/// Rebuilds the command strip after the catalog changes.
- (void)reloadCommands;

@end

NS_ASSUME_NONNULL_END
