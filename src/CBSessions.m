#import "CBSessions.h"
#include <signal.h>
#include <errno.h>

@implementation CBSessions

- (instancetype)init {
    if ((self = [super init])) {
        _sessionsDir = [NSHomeDirectory() stringByAppendingPathComponent:@".claude/sessions"];
    }
    return self;
}

+ (CBSessionInfo *)sessionFromJSON:(NSDictionary *)json {
    if (![json isKindOfClass:NSDictionary.class]) return nil;
    id sid = json[@"sessionId"];
    if (![sid isKindOfClass:NSString.class] || [sid length] == 0) return nil;

    CBSessionInfo *s = [CBSessionInfo new];
    s.sessionId = sid;
    s.pid = (pid_t)[json[@"pid"] intValue];
    id cwd = json[@"cwd"];       s.cwd    = [cwd isKindOfClass:NSString.class] ? cwd : nil;
    id name = json[@"name"];     s.name   = [name isKindOfClass:NSString.class] ? name : nil;
    id st = json[@"status"];     s.status = [st isKindOfClass:NSString.class] ? st : nil;
    id ns = json[@"nameSource"]; s.nameSource = [ns isKindOfClass:NSString.class] ? ns : nil;
    return s;
}

+ (NSString *)displayTitleForName:(NSString *)name
                       nameSource:(NSString *)nameSource
                              cwd:(NSString *)cwd
                          aiTitle:(NSString *)aiTitle {
    if (aiTitle.length) return aiTitle;

    BOOL derived = [nameSource isEqualToString:@"derived"];
    if (name.length && !derived) return name;

    if (cwd.length) {
        NSString *folder = cwd.lastPathComponent;
        if (folder.length) return folder;
    }
    return name.length ? name : nil;
}

/// kill(pid, 0) succeeds for a live process; EPERM means it exists but is
/// owned by someone else, which still counts as running.
static BOOL CBProcessAlive(pid_t pid) {
    if (pid <= 0) return NO;
    if (kill(pid, 0) == 0) return YES;
    return errno == EPERM;
}

- (NSArray<CBSessionInfo *> *)currentSessionsWithScanner:(CBTranscriptScanner *)scanner {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSMutableArray<CBSessionInfo *> *out = [NSMutableArray array];

    for (NSString *f in [fm contentsOfDirectoryAtPath:self.sessionsDir error:NULL]) {
        if (![f.pathExtension isEqualToString:@"json"]) continue;
        NSString *path = [self.sessionsDir stringByAppendingPathComponent:f];
        NSData *data = [NSData dataWithContentsOfFile:path];
        if (!data) continue;
        id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
        CBSessionInfo *s = [CBSessions sessionFromJSON:json];
        if (!s) continue;

        s.alive = CBProcessAlive(s.pid);
        if (!s.alive) continue;

        s.transcriptPath = [scanner transcriptPathForSessionId:s.sessionId];
        if (s.transcriptPath) {
            NSDictionary *attrs = [fm attributesOfItemAtPath:s.transcriptPath error:NULL];
            s.lastModified = [attrs[NSFileModificationDate] timeIntervalSince1970];
        }
        [out addObject:s];
    }

    [out sortUsingComparator:^NSComparisonResult(CBSessionInfo *a, CBSessionInfo *b) {
        if (a.lastModified > b.lastModified) return NSOrderedAscending;
        if (a.lastModified < b.lastModified) return NSOrderedDescending;
        return NSOrderedSame;
    }];
    return out;
}

- (CBSessionInfo *)activeSessionWithScanner:(CBTranscriptScanner *)scanner {
    return [self currentSessionsWithScanner:scanner].firstObject;
}

@end
