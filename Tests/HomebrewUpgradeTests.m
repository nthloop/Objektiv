#import <Cocoa/Cocoa.h>
#import "../Objektiv/HomebrewUpgrade.h"

// A made-up Homebrew folder in a temporary folder. Nothing here touches the real one.
static NSUInteger failures;

static void Check(NSString *name, BOOL passed) {
    printf("%s %s\n", passed ? "PASS" : "FAIL", name.UTF8String);
    if (!passed) failures++;
}

static NSString *AddVersion(NSString *prefix, NSString *version) {
    NSString *app = [prefix stringByAppendingFormat:@"/Cellar/objektiv/%@/Applications/Objektiv.app", version];
    [[NSFileManager defaultManager] createDirectoryAtPath:app withIntermediateDirectories:YES attributes:nil error:NULL];
    return [app stringByResolvingSymlinksInPath];
}

static void Link(NSString *prefix, NSString *version) {
    NSFileManager *files = [NSFileManager defaultManager];
    NSString *link = [prefix stringByAppendingString:@"/opt/objektiv"];
    [files removeItemAtPath:link error:NULL];
    if (version) {
        [files createSymbolicLinkAtPath:link
                    withDestinationPath:[@"../Cellar/objektiv/" stringByAppendingString:version] error:NULL];
    }
}

static BOOL WaitFor(BOOL *flag) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:30];
    while (!*flag && limit.timeIntervalSinceNow > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
    }
    return *flag;
}

int main(void) {
    @autoreleasepool {
        NSFileManager *files = [NSFileManager defaultManager];
        NSString *prefix = [NSTemporaryDirectory() stringByAppendingPathComponent:
                            [@"ObjektivHomebrew-" stringByAppendingString:[NSUUID UUID].UUIDString]];
        [files createDirectoryAtPath:[prefix stringByAppendingString:@"/opt"]
         withIntermediateDirectories:YES attributes:nil error:NULL];
        NSString *first = AddVersion(prefix, @"1.0");
        Link(prefix, @"1.0");

        // Not the real /Applications, where people may have a link to Homebrew's copy.
        NSString *elsewhere = [prefix stringByAppendingString:@"/Applications/Objektiv.app"];
        [files createDirectoryAtPath:elsewhere withIntermediateDirectories:YES attributes:nil error:NULL];
        Check(@"an app in another folder is not from Homebrew",
              [[HomebrewUpgrade alloc] initWithAppPath:elsewhere] == nil);

        HomebrewUpgrade *upgrade = [[HomebrewUpgrade alloc] initWithAppPath:first];
        NSString *link = [prefix stringByAppendingString:@"/opt/objektiv/Applications/Objektiv.app"];
        HomebrewUpgrade *throughLink = [[HomebrewUpgrade alloc] initWithAppPath:link];
        Check(@"the linked version is up to date", upgrade != nil && upgrade.otherVersion == nil);
        Check(@"the same, opened through the link", throughLink != nil && throughLink.otherVersion == nil);

        __block BOOL noticed = NO;
        [upgrade watchWithBlock:^{ noticed = YES; }];
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:1]];
        NSString *second = AddVersion(prefix, @"1.1");
        Check(@"a new version without the link does not count", upgrade.otherVersion == nil);

        noticed = NO;
        Link(prefix, @"1.1");
        Check(@"moving the link is noticed", WaitFor(&noticed));
        Check(@"it leads to the new version", [upgrade.otherVersion.path isEqualToString:second]);
        Check(@"the same, opened through the link", [throughLink.otherVersion.path isEqualToString:second]);

        [files removeItemAtPath:[prefix stringByAppendingString:@"/Cellar/objektiv/1.0"] error:NULL];
        Check(@"the old version may be gone already", [upgrade.otherVersion.path isEqualToString:second]);

        Link(prefix, nil);
        Check(@"uninstalling is not an upgrade", upgrade.otherVersion == nil);

        [files removeItemAtPath:prefix error:NULL];
        return failures ? 1 : 0;
    }
}
