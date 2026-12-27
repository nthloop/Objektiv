//
//  HomebrewUpgrade.m
//  Objektiv
//

#import "HomebrewUpgrade.h"
#import "CDEvents.h"

@implementation HomebrewUpgrade {
    NSString *_appPath;
    NSString *_linksFolder;
    NSString *_linkedAppPath;
    CDEvents *_events;
}

- (instancetype)initWithAppPath:(NSString *)appPath
{
    self = [super init];
    if (!self) return nil;

    // Resolve this now, because after an upgrade the link leads to the new version.
    _appPath = [appPath stringByResolvingSymlinksInPath];

    // <prefix>/Cellar/<formula>/<version>/<path of the app>
    NSArray *parts = [_appPath pathComponents];
    NSUInteger cellar = [parts indexOfObject:@"Cellar"];
    if (cellar == NSNotFound || parts.count < cellar + 4) return nil;

    NSString *prefix = [NSString pathWithComponents:[parts subarrayWithRange:NSMakeRange(0, cellar)]];
    NSString *appInVersion = [NSString pathWithComponents:
                              [parts subarrayWithRange:NSMakeRange(cellar + 3, parts.count - cellar - 3)]];
    _linksFolder = [prefix stringByAppendingPathComponent:@"opt"];
    _linkedAppPath = [[_linksFolder stringByAppendingPathComponent:parts[cellar + 1]]
                      stringByAppendingPathComponent:appInVersion];
    return self;
}

- (NSURL *)otherVersion
{
    // During an upgrade and after an uninstall there is no link.
    if (![[NSFileManager defaultManager] fileExistsAtPath:_linkedAppPath]) return nil;

    NSString *current = [_linkedAppPath stringByResolvingSymlinksInPath];
    return [current isEqualToString:_appPath] ? nil : [NSURL fileURLWithPath:current];
}

- (void)watchWithBlock:(void (^)(void))block
{
    _events = [[CDEvents alloc] initWithURLs:@[[NSURL fileURLWithPath:_linksFolder]]
                                       block:^(CDEvents *watcher, CDEvent *event) {
        block();
    }];
}

@end
