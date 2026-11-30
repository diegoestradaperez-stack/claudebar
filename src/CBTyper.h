// Types text into whatever app currently has keyboard focus.
//
// ClaudeBar runs as an accessory app and never takes focus, so a Touch Bar tap
// leaves the terminal frontmost and the synthesized keystrokes land there.
// Requires Accessibility permission.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface CBTyper : NSObject

/// Whether this process is allowed to post synthetic keyboard events.
+ (BOOL)hasAccessibilityPermission;

/// Same check, but shows the system prompt that deep-links to
/// System Settings › Privacy & Security › Accessibility.
+ (BOOL)requestAccessibilityPermission;

/// Posts `text` as keystrokes, optionally followed by Return.
/// Returns NO when permission is missing.
+ (BOOL)typeString:(NSString *)text submit:(BOOL)submit;

@end

NS_ASSUME_NONNULL_END
