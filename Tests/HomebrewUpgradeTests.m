#import <Cocoa/Cocoa.h>
#import "../Objektiv/HomebrewUpgrade.h"

// A made-up Homebrew folder in a temporary folder. Nothing here touches the real one.
static NSUInteger failures;

static void Check(NSString *name, BOOL passed) {
    printf("%s %s\n", passed ? "PASS" : "FAIL", name.UTF8String);
    if (!passed) failures++;
}

static NSString *AddVersion(NSString *prefix, NSString *version, NSString *identifier) {
    NSString *app = [prefix stringByAppendingFormat:@"/Cellar/objektiv/%@/Applications/Objektiv.app", version];
    NSString *contents = [app stringByAppendingPathComponent:@"Contents"];
    NSDictionary *info = @{@"CFBundleIdentifier": identifier, @"CFBundlePackageType": @"APPL"};
    NSError *error = nil;
    if (![[NSFileManager defaultManager] createDirectoryAtPath:contents withIntermediateDirectories:YES
                                                    attributes:nil error:&error] ||
        ![info writeToFile:[contents stringByAppendingPathComponent:@"Info.plist"] atomically:YES]) {
        [NSException raise:@"FixtureError" format:@"Could not create %@: %@", app, error];
    }
    return [app stringByResolvingSymlinksInPath];
}

static void Link(NSString *prefix, NSString *version) {
    NSFileManager *files = [NSFileManager defaultManager];
    NSString *link = [prefix stringByAppendingString:@"/opt/objektiv"];
    NSError *error = nil;
    if (![files removeItemAtPath:link error:&error] && error.code != NSFileNoSuchFileError) {
        [NSException raise:@"FixtureError" format:@"%@", error];
    }
    if (version && ![files createSymbolicLinkAtPath:link
                                 withDestinationPath:[@"../Cellar/objektiv/" stringByAppendingString:version]
                                               error:&error]) {
        [NSException raise:@"FixtureError" format:@"%@", error];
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
        NSString *identifier = @"com.nthloop.Objektiv";
        NSString *first = AddVersion(prefix, @"1.0", identifier);
        Link(prefix, @"1.0");

        // Not the real /Applications, where people may have a link to Homebrew's copy.
        NSString *elsewhere = [prefix stringByAppendingString:@"/Applications/Objektiv.app"];
        [files createDirectoryAtPath:elsewhere.stringByDeletingLastPathComponent
         withIntermediateDirectories:YES attributes:nil error:NULL];
        Check(@"the standalone fixture is a copy of the app", [files copyItemAtPath:first toPath:elsewhere error:NULL]);
        Check(@"an app in another folder is not from Homebrew",
              [[HomebrewUpgrade alloc] initWithAppPath:elsewhere] == nil);

        HomebrewUpgrade *upgrade = [[HomebrewUpgrade alloc] initWithAppPath:first];
        NSString *link = [prefix stringByAppendingString:@"/opt/objektiv/Applications/Objektiv.app"];
        HomebrewUpgrade *throughLink = [[HomebrewUpgrade alloc] initWithAppPath:link];
        Check(@"the linked version is up to date", upgrade.isCurrent && upgrade.otherVersion == nil);
        Check(@"the same, opened through the link", throughLink.isCurrent && throughLink.otherVersion == nil);

        __block BOOL calledAfterRelease = NO;
        __weak HomebrewUpgrade *released;
        @autoreleasepool {
            HomebrewUpgrade *temporary = [[HomebrewUpgrade alloc] initWithAppPath:first];
            released = temporary;
            [temporary watchWithBlock:^{ calledAfterRelease = YES; }];
        }
        __block BOOL noticed = NO;
        __weak HomebrewUpgrade *weakUpgrade = upgrade;
        [upgrade watchWithBlock:^{ noticed = weakUpgrade.otherVersion != nil; }];
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:1]];
        NSString *second = AddVersion(prefix, @"1.1", identifier);
        Check(@"a new version without the link does not count", upgrade.otherVersion == nil);

        noticed = NO;
        Link(prefix, @"1.1");
        Check(@"moving the link is noticed", WaitFor(&noticed));
        Check(@"releasing the owner stops its watcher", !released && !calledAfterRelease);
        Check(@"it leads to the new version", !upgrade.isCurrent && [upgrade.otherVersion.path isEqualToString:second]);
        Check(@"the same, opened through the link", [throughLink.otherVersion.path isEqualToString:second]);

        HomebrewUpgrade *newer = [[HomebrewUpgrade alloc] initWithAppPath:second];
        Link(prefix, @"1.0");
        Check(@"a downgrade follows the selected copy", [newer.otherVersion.path isEqualToString:first]);
        Check(@"switching back cancels a pending upgrade", upgrade.isCurrent && upgrade.otherVersion == nil);
        AddVersion(prefix, @"1.2", @"org.example.unrelated");
        Link(prefix, @"1.2");
        Check(@"a different app is never opened", !upgrade.isCurrent && upgrade.otherVersion == nil);
        AddVersion([prefix stringByAppendingString:@"/other"], @"1.3", identifier);
        Link(prefix, @"../../other/Cellar/objektiv/1.3");
        Check(@"a link outside this installation is ignored", upgrade.otherVersion == nil);
        Link(prefix, @"missing");
        Check(@"a dangling link is ignored", !upgrade.isCurrent && upgrade.otherVersion == nil);
        Link(prefix, @"1.1");
        Check(@"cleanup removes the old version",
              [files removeItemAtPath:[prefix stringByAppendingString:@"/Cellar/objektiv/1.0"] error:NULL] &&
              ![files fileExistsAtPath:first]);
        Check(@"the old version may be gone already", [upgrade.otherVersion.path isEqualToString:second]);

        Link(prefix, nil);
        Check(@"uninstalling is not an upgrade", !upgrade.isCurrent && upgrade.otherVersion == nil);

        [files removeItemAtPath:prefix error:NULL];
        return failures ? 1 : 0;
    }
}
