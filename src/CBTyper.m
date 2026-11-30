#import "CBTyper.h"
#import <ApplicationServices/ApplicationServices.h>

static const CGKeyCode kCBKeyReturn = 36;

@implementation CBTyper

+ (BOOL)hasAccessibilityPermission {
    return AXIsProcessTrusted();
}

+ (BOOL)requestAccessibilityPermission {
    NSDictionary *options = @{(__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES};
    return AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options);
}

/// Unicode keystrokes are capped at 20 UTF-16 units per event, so long text is
/// posted in chunks.
+ (void)postUnicodeChunk:(NSString *)chunk source:(CGEventSourceRef)source {
    NSUInteger len = chunk.length;
    if (len == 0) return;

    unichar buffer[32];
    if (len > 20) len = 20;
    [chunk getCharacters:buffer range:NSMakeRange(0, len)];

    CGEventRef down = CGEventCreateKeyboardEvent(source, 0, true);
    CGEventKeyboardSetUnicodeString(down, len, buffer);
    CGEventPost(kCGHIDEventTap, down);
    CFRelease(down);

    CGEventRef up = CGEventCreateKeyboardEvent(source, 0, false);
    CGEventKeyboardSetUnicodeString(up, len, buffer);
    CGEventPost(kCGHIDEventTap, up);
    CFRelease(up);
}

+ (BOOL)typeString:(NSString *)text submit:(BOOL)submit {
    if (text.length == 0) return YES;
    if (![self hasAccessibilityPermission]) return NO;

    CGEventSourceRef source =
        CGEventSourceCreate(kCGEventSourceStateHIDSystemState);

    for (NSUInteger i = 0; i < text.length; i += 20) {
        NSRange r = NSMakeRange(i, MIN((NSUInteger)20, text.length - i));
        [self postUnicodeChunk:[text substringWithRange:r] source:source];
        // A short gap keeps terminal emulators from dropping characters.
        usleep(1500);
    }

    if (submit) {
        CGEventRef down = CGEventCreateKeyboardEvent(source, kCBKeyReturn, true);
        CGEventPost(kCGHIDEventTap, down);
        CFRelease(down);
        CGEventRef up = CGEventCreateKeyboardEvent(source, kCBKeyReturn, false);
        CGEventPost(kCGHIDEventTap, up);
        CFRelease(up);
    }

    if (source) CFRelease(source);
    return YES;
}

@end
