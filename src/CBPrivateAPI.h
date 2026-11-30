// Private AppKit / DFRFoundation entry points used to place a persistent item
// in the Touch Bar Control Strip.
//
// These are the same calls Pock and MTMR rely on. They are not public API and
// could change in a future macOS release; CBTouchBarController checks every
// selector at runtime and degrades to a menu-bar-only mode if any is missing.
//
// Verified present on macOS 15.7.9 (Sequoia).
#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface NSTouchBarItem (CBPrivate)
+ (void)addSystemTrayItem:(NSTouchBarItem *)item;
+ (void)removeSystemTrayItem:(NSTouchBarItem *)item;
@end

@interface NSTouchBar (CBPrivate)
+ (void)presentSystemModalTouchBar:(NSTouchBar *)touchBar
           systemTrayItemIdentifier:(NSTouchBarItemIdentifier)identifier;
+ (void)presentSystemModalTouchBar:(NSTouchBar *)touchBar
                          placement:(long long)placement
           systemTrayItemIdentifier:(NSTouchBarItemIdentifier)identifier;
+ (void)dismissSystemModalTouchBar:(NSTouchBar *)touchBar;
+ (void)minimizeSystemModalTouchBar:(NSTouchBar *)touchBar;
@end

/// Shows or hides a Control Strip entry for the given item identifier.
extern void DFRElementSetControlStripPresenceForIdentifier(NSString *identifier, BOOL present);

/// Whether the Control Strip entry is currently installed.
extern BOOL DFRElementGetControlStripPresenceForIdentifier(NSString *identifier);

/// Adds the ✕ close box to a presented system-modal bar.
extern void DFRSystemModalShowsCloseBoxWhenFrontMost(BOOL shows);

NS_ASSUME_NONNULL_END
