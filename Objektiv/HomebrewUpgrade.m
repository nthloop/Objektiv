//
//  HomebrewUpgrade.m
//  Objektiv
//

#import "HomebrewUpgrade.h"
#import "CDEvents.h"

static NSString *const AppInVersion = @"/Applications/Objektiv.app";

@implementation HomebrewUpgrade {
    NSString *_appPath;
    NSString *_identifier;
    NSString *_versionsFolder;
    NSString *_linksFolder;
    CDEvents *_events;
}

- (instancetype)initWithAppPath:(NSString *)appPath
{
    self = [super init];
    if (!self) return nil;

    // Resolve this now, because after an upgrade the link leads to the new version.
    _appPath = [appPath stringByResolvingSymlinksInPath];

    // <prefix>/Cellar/objektiv/<version>/Applications/Objektiv.app
    if (![_appPath hasSuffix:AppInVersion]) return nil;
    NSString *version = [_appPath substringToIndex:_appPath.length - AppInVersion.length];
    _versionsFolder = version.stringByDeletingLastPathComponent;
    if (![_versionsFolder hasSuffix:@"/Cellar/objektiv"]) return nil;

    _identifier = [NSBundle bundleWithPath:_appPath].bundleIdentifier;
    if (!_identifier.length) return nil;
    NSString *prefix = _versionsFolder.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent;
    _linksFolder = [prefix stringByAppendingPathComponent:@"opt"];
    return self;
}

- (NSString *)linkedAppPath
{
    NSString *link = [_linksFolder stringByAppendingPathComponent:@"objektiv"];
    NSString *path = [[link stringByAppendingString:AppInVersion] stringByResolvingSymlinksInPath];
    if (![path hasSuffix:AppInVersion] || ![[NSFileManager defaultManager] fileExistsAtPath:path]) return nil;

    // Never launch a stray link to another installation or a different app.
    NSString *version = [path substringToIndex:path.length - AppInVersion.length];
    if (![version.stringByDeletingLastPathComponent isEqualToString:_versionsFolder]) return nil;
    NSString *identifier = [NSBundle bundleWithPath:path].bundleIdentifier;
    return identifier.length && [_identifier caseInsensitiveCompare:identifier] == NSOrderedSame ? path : nil;
}

- (BOOL)isCurrent
{
    return [self.linkedAppPath isEqualToString:_appPath];
}

- (NSURL *)otherVersion
{
    NSString *current = self.linkedAppPath;
    return !current || [current isEqualToString:_appPath] ? nil : [NSURL fileURLWithPath:current];
}

- (void)watchWithBlock:(void (^)(void))block
{
    @try {
        _events = [[CDEvents alloc] initWithURLs:@[[NSURL fileURLWithPath:_linksFolder]]
                                           block:^(CDEvents *watcher, CDEvent *event) {
            block();
        }];
    } @catch (NSException *exception) {
        if (![exception.name isEqualToString:CDEventsEventStreamCreationFailureException]) @throw;
        NSLog(@"Can't watch Homebrew's links: %@", exception);
    }
}

@end
