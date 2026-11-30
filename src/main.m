#import <AppKit/AppKit.h>
#import "CBAppDelegate.h"

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        CBAppDelegate *delegate = [CBAppDelegate new];
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
