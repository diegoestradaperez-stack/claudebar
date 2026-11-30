#import "CBModels.h"

@implementation CBUsageSample
@end

@implementation CBSessionInfo
@end

@implementation CBActivity

- (NSString *)displayText {
    switch (self.state) {
        case CBActivityStateTool: {
            NSString *tool = self.toolName.length ? self.toolName : @"Tool";
            if (self.detail.length) return [NSString stringWithFormat:@"%@: %@", tool, self.detail];
            return tool;
        }
        case CBActivityStateThinking:
            return @"Thinking";
        case CBActivityStateIdle:
            return @"Idle";
        case CBActivityStateUnknown:
        default:
            return @"No session";
    }
}

@end
