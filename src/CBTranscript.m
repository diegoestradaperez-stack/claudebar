#import "CBTranscript.h"
#import "CBUsage.h"

static NSString *CBTruncate(NSString *s, NSUInteger max) {
    if (!s) return nil;
    s = [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    // Collapse newlines so a multi-line bash command stays on one Touch Bar row.
    s = [[s componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]
         componentsJoinedByString:@" "];
    if (s.length <= max) return s;
    return [[s substringToIndex:max] stringByAppendingString:@"…"];
}

#pragma mark - CBTranscript

@implementation CBTranscript

+ (CBUsageSample *)sampleFromLine:(NSData *)line {
    if (line.length < 2) return nil;

    NSError *err = nil;
    id obj = [NSJSONSerialization JSONObjectWithData:line options:0 error:&err];
    if (![obj isKindOfClass:NSDictionary.class]) return nil;
    NSDictionary *d = obj;

    if (![d[@"type"] isEqual:@"assistant"]) return nil;
    NSDictionary *msg = d[@"message"];
    if (![msg isKindOfClass:NSDictionary.class]) return nil;
    NSDictionary *usage = msg[@"usage"];
    if (![usage isKindOfClass:NSDictionary.class]) return nil;

    CBUsageSample *s = [CBUsageSample new];
    s.tokens = (CBTokens){
        .input         = [usage[@"input_tokens"] doubleValue],
        .output        = [usage[@"output_tokens"] doubleValue],
        .cacheCreation = [usage[@"cache_creation_input_tokens"] doubleValue],
        .cacheRead     = [usage[@"cache_read_input_tokens"] doubleValue],
    };

    id model = msg[@"model"];
    s.model = [model isKindOfClass:NSString.class] ? model : @"";
    id sid = d[@"sessionId"];
    s.sessionId = [sid isKindOfClass:NSString.class] ? sid : @"";

    id ts = d[@"timestamp"];
    s.timestamp = -1;
    if ([ts isKindOfClass:NSString.class]) {
        const char *c = [ts UTF8String];
        s.timestamp = [CBUsage parseISO8601:c length:strlen(c)];
    }
    if (s.timestamp < 0) return nil;

    return s;
}

/// Pulls a human-readable argument out of a tool_use input block.
+ (NSString *)detailForTool:(NSString *)tool input:(NSDictionary *)input {
    if (![input isKindOfClass:NSDictionary.class]) return nil;

    NSString *(^str)(NSString *) = ^NSString *(NSString *key) {
        id v = input[key];
        return [v isKindOfClass:NSString.class] ? v : nil;
    };

    // Kept short: the status label is a single line about 190pt wide.
    if ([tool isEqualToString:@"Bash"])      return CBTruncate(str(@"command"), 26);
    if ([tool isEqualToString:@"Task"])      return CBTruncate(str(@"description"), 26);
    if ([tool isEqualToString:@"Grep"])      return CBTruncate(str(@"pattern"), 32);
    if ([tool isEqualToString:@"Glob"])      return CBTruncate(str(@"pattern"), 32);
    if ([tool isEqualToString:@"WebSearch"]) return CBTruncate(str(@"query"), 36);
    if ([tool isEqualToString:@"WebFetch"]) {
        NSString *u = str(@"url");
        return CBTruncate(u ? [NSURL URLWithString:u].host ?: u : nil, 32);
    }
    if ([tool isEqualToString:@"Skill"])     return CBTruncate(str(@"skill"), 32);

    NSString *path = str(@"file_path") ?: str(@"path") ?: str(@"notebook_path");
    if (path) return CBTruncate(path.lastPathComponent, 32);

    return nil;
}

+ (CBActivity *)activityFromTail:(NSData *)tail {
    CBActivity *activity = [CBActivity new];
    activity.state = CBActivityStateUnknown;
    if (tail.length == 0) return activity;

    // Walk lines newest-first and stop at the first one that tells us something.
    NSArray<NSData *> *lines = [self splitLines:tail];
    for (NSInteger i = (NSInteger)lines.count - 1; i >= 0; i--) {
        NSData *line = lines[(NSUInteger)i];
        if (line.length < 2) continue;

        id obj = [NSJSONSerialization JSONObjectWithData:line options:0 error:NULL];
        if (![obj isKindOfClass:NSDictionary.class]) continue;  // partial first line
        NSDictionary *d = obj;
        NSString *type = d[@"type"];

        NSTimeInterval ts = -1;
        id tsv = d[@"timestamp"];
        if ([tsv isKindOfClass:NSString.class]) {
            const char *c = [tsv UTF8String];
            ts = [CBUsage parseISO8601:c length:strlen(c)];
        }

        if ([type isEqualToString:@"assistant"]) {
            NSDictionary *msg = d[@"message"];
            NSArray *content = [msg isKindOfClass:NSDictionary.class] ? msg[@"content"] : nil;
            if ([content isKindOfClass:NSArray.class]) {
                // Last tool_use in the message is the one still running.
                for (NSInteger j = (NSInteger)[content count] - 1; j >= 0; j--) {
                    id blk = content[(NSUInteger)j];
                    if (![blk isKindOfClass:NSDictionary.class]) continue;
                    if (![blk[@"type"] isEqual:@"tool_use"]) continue;
                    NSString *name = blk[@"name"];
                    activity.state = CBActivityStateTool;
                    activity.toolName = [name isKindOfClass:NSString.class] ? name : @"Tool";
                    activity.detail = [self detailForTool:activity.toolName input:blk[@"input"]];
                    activity.timestamp = ts;
                    return activity;
                }
            }
            // Assistant spoke without calling a tool — turn is over.
            activity.state = CBActivityStateIdle;
            activity.timestamp = ts;
            return activity;
        }

        if ([type isEqualToString:@"user"]) {
            // Either a tool result came back or the user just sent a prompt;
            // either way the model is about to produce the next step.
            activity.state = CBActivityStateThinking;
            activity.timestamp = ts;
            return activity;
        }
    }
    return activity;
}

+ (NSArray<NSData *> *)splitLines:(NSData *)data {
    NSMutableArray<NSData *> *out = [NSMutableArray array];
    const char *bytes = data.bytes;
    NSUInteger len = data.length, start = 0;
    for (NSUInteger i = 0; i < len; i++) {
        if (bytes[i] == '\n') {
            if (i > start) [out addObject:[data subdataWithRange:NSMakeRange(start, i - start)]];
            start = i + 1;
        }
    }
    if (start < len) [out addObject:[data subdataWithRange:NSMakeRange(start, len - start)]];
    return out;
}

+ (NSData *)tailOfFileAtPath:(NSString *)path maxBytes:(unsigned long long)maxBytes {
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:path];
    if (!fh) return nil;
    NSData *data = nil;
    @try {
        unsigned long long size = [fh seekToEndOfFile];
        unsigned long long offset = size > maxBytes ? size - maxBytes : 0;
        [fh seekToFileOffset:offset];
        data = [fh readDataToEndOfFile];
    } @catch (NSException *e) {
        data = nil;
    }
    [fh closeFile];
    return data;
}

@end

#pragma mark - CBTranscriptScanner

@implementation CBTranscriptScanner {
    NSMutableDictionary<NSString *, NSNumber *> *_offsets;   // path -> bytes consumed
    NSMutableDictionary<NSString *, NSData *> *_partials;    // path -> trailing partial line
    NSMutableArray<CBUsageSample *> *_samples;
    NSMutableDictionary<NSString *, NSString *> *_titles;    // sessionId -> ai title
}

- (instancetype)init {
    if ((self = [super init])) {
        _offsets = [NSMutableDictionary dictionary];
        _partials = [NSMutableDictionary dictionary];
        _samples = [NSMutableArray array];
        _titles = [NSMutableDictionary dictionary];
        _retentionSeconds = 7 * 24 * 60 * 60;
        _projectsRoot = [NSHomeDirectory() stringByAppendingPathComponent:@".claude/projects"];
    }
    return self;
}

- (NSArray<CBUsageSample *> *)samples {
    return _samples;
}

- (NSArray<NSString *> *)transcriptPaths {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSMutableArray<NSString *> *paths = [NSMutableArray array];
    for (NSString *dir in [fm contentsOfDirectoryAtPath:_projectsRoot error:NULL]) {
        NSString *full = [_projectsRoot stringByAppendingPathComponent:dir];
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:full isDirectory:&isDir] || !isDir) continue;
        for (NSString *f in [fm contentsOfDirectoryAtPath:full error:NULL]) {
            if ([f.pathExtension isEqualToString:@"jsonl"]) {
                [paths addObject:[full stringByAppendingPathComponent:f]];
            }
        }
    }
    return paths;
}

- (NSString *)titleForSessionId:(NSString *)sessionId {
    return sessionId.length ? _titles[sessionId] : nil;
}

- (NSString *)transcriptPathForSessionId:(NSString *)sessionId {
    if (sessionId.length == 0) return nil;
    NSString *needle = [sessionId stringByAppendingPathExtension:@"jsonl"];
    for (NSString *p in [self transcriptPaths]) {
        if ([p.lastPathComponent isEqualToString:needle]) return p;
    }
    return nil;
}

- (void)refresh {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSTimeInterval cutoff = [NSDate date].timeIntervalSince1970 - _retentionSeconds;
    BOOL added = NO;

    for (NSString *path in [self transcriptPaths]) {
        NSDictionary *attrs = [fm attributesOfItemAtPath:path error:NULL];
        if (!attrs) continue;

        NSDate *mtime = attrs[NSFileModificationDate];
        unsigned long long size = [attrs[NSFileSize] unsignedLongLongValue];
        unsigned long long offset = [_offsets[path] unsignedLongLongValue];

        // Files untouched within the retention window never need a first read.
        if (offset == 0 && mtime.timeIntervalSince1970 < cutoff) {
            _offsets[path] = @(size);
            continue;
        }
        if (size == offset) continue;
        if (size < offset) {   // truncated or replaced — start over
            offset = 0;
            [_partials removeObjectForKey:path];
        }

        NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:path];
        if (!fh) continue;
        NSData *chunk = nil;
        @try {
            [fh seekToFileOffset:offset];
            chunk = [fh readDataToEndOfFile];
        } @catch (NSException *e) {
            chunk = nil;
        }
        [fh closeFile];
        if (!chunk) continue;

        NSData *partial = _partials[path];
        if (partial.length) {
            NSMutableData *joined = [NSMutableData dataWithData:partial];
            [joined appendData:chunk];
            chunk = joined;
        }

        // Keep an unterminated trailing line for the next pass.
        const char *bytes = chunk.bytes;
        NSUInteger len = chunk.length, lastNewline = NSNotFound;
        for (NSUInteger i = len; i > 0; i--) {
            if (bytes[i - 1] == '\n') { lastNewline = i - 1; break; }
        }
        NSData *complete = chunk;
        if (lastNewline == NSNotFound) {
            _partials[path] = chunk;
            _offsets[path] = @(size);
            continue;
        }
        complete = [chunk subdataWithRange:NSMakeRange(0, lastNewline)];
        _partials[path] = (lastNewline + 1 < len)
            ? [chunk subdataWithRange:NSMakeRange(lastNewline + 1, len - lastNewline - 1)]
            : nil;
        _offsets[path] = @(size);

        for (NSData *line in [CBTranscript splitLines:complete]) {
            if (line.length < 40) continue;

            // Cheap byte-level rejects before invoking the JSON parser.
            if (CBDataContainsToken(line, "aiTitle")) {
                id obj = [NSJSONSerialization JSONObjectWithData:line options:0 error:NULL];
                if ([obj isKindOfClass:NSDictionary.class]) {
                    NSString *title = obj[@"aiTitle"];
                    NSString *sid = obj[@"sessionId"];
                    if ([title isKindOfClass:NSString.class] && title.length &&
                        [sid isKindOfClass:NSString.class] && sid.length) {
                        _titles[sid] = title;  // later entries supersede earlier ones
                    }
                }
                continue;
            }

            if (!CBDataContainsToken(line, "output_tokens")) continue;
            CBUsageSample *s = [CBTranscript sampleFromLine:line];
            if (s && s.timestamp >= cutoff) {
                [_samples addObject:s];
                added = YES;
            }
        }
    }

    // Drop anything that aged out, and keep the array ordered by time.
    if (added) {
        [_samples sortUsingComparator:^NSComparisonResult(CBUsageSample *a, CBUsageSample *b) {
            if (a.timestamp < b.timestamp) return NSOrderedAscending;
            if (a.timestamp > b.timestamp) return NSOrderedDescending;
            return NSOrderedSame;
        }];
    }
    NSUInteger drop = 0;
    while (drop < _samples.count && _samples[drop].timestamp < cutoff) drop++;
    if (drop) [_samples removeObjectsInRange:NSMakeRange(0, drop)];
}

@end

BOOL CBDataContainsToken(NSData *data, const char *token) {
    size_t tlen = strlen(token);
    if (data.length < tlen) return NO;
    const char *hay = data.bytes;
    size_t hlen = data.length;
    for (size_t i = 0; i + tlen <= hlen; i++) {
        if (hay[i] == token[0] && memcmp(hay + i, token, tlen) == 0) return YES;
    }
    return NO;
}
