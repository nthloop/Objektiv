#import <Cocoa/Cocoa.h>

// Compile the production helper against an in-memory Shared File List. These
// tests never read or change the user's real login items.
static NSArray *testItems;
static NSMutableArray *removedItems;
static NSUInteger removalAttempts;
static NSUInteger failures;

static LSSharedFileListRef TestListCreate(CFAllocatorRef allocator, CFStringRef type, CFTypeRef options) {
    return (LSSharedFileListRef)[[NSArray alloc] init];
}

static CFArrayRef TestListCopySnapshot(LSSharedFileListRef list, UInt32 *seed) {
    return (CFArrayRef)[testItems copy];
}

static CFStringRef TestItemCopyDisplayName(LSSharedFileListItemRef item) {
    return (CFStringRef)[[(NSDictionary *)item objectForKey:@"name"] copy];
}

static OSStatus TestItemResolve(LSSharedFileListItemRef item, UInt32 flags, CFURLRef *url, FSRef *ref) {
    NSCAssert(flags == (kLSSharedFileListNoUserInteraction | kLSSharedFileListDoNotMountVolumes),
              @"Login item migration must not prompt or mount volumes");
    NSDictionary *entry = (NSDictionary *)item;
    NSString *path = [entry objectForKey:@"path"];
    *url = path ? (CFURLRef)[[NSURL fileURLWithPath:path] retain] : NULL;
    return [[entry objectForKey:@"resolveStatus"] intValue];
}

static OSStatus TestItemRemove(LSSharedFileListRef list, LSSharedFileListItemRef item) {
    removalAttempts++;
    OSStatus status = [[(NSDictionary *)item objectForKey:@"removeStatus"] intValue];
    if (status == noErr) {
        [removedItems addObject:(id)item];
    }
    return status;
}

static LSSharedFileListItemRef TestListInsertItemURL(LSSharedFileListRef list,
                                                    LSSharedFileListItemRef after,
                                                    CFStringRef name, IconRef icon, CFURLRef url,
                                                    CFDictionaryRef properties, CFArrayRef clear) {
    [NSException raise:@"UnexpectedInsertion" format:@"Migration should only remove stale items"];
    return NULL;
}

#define LSSharedFileListCreate TestListCreate
#define LSSharedFileListCopySnapshot TestListCopySnapshot
#define LSSharedFileListItemCopyDisplayName TestItemCopyDisplayName
#define LSSharedFileListItemResolve TestItemResolve
#define LSSharedFileListItemRemove TestItemRemove
#define LSSharedFileListInsertItemURL TestListInsertItemURL
#import "../Objektiv/zerokit/ZeroKitUtilities.m"

static NSString *CreateBundle(NSString *root, NSString *relativePath, NSString *identifier) {
    NSString *path = [root stringByAppendingPathComponent:relativePath];
    NSString *contents = [path stringByAppendingPathComponent:@"Contents"];
    NSError *error = nil;
    if (![[NSFileManager defaultManager] createDirectoryAtPath:contents withIntermediateDirectories:YES
                                                 attributes:nil error:&error]) {
        [NSException raise:@"FixtureError" format:@"%@", error];
    }
    NSDictionary *info = @{@"CFBundleIdentifier": identifier, @"CFBundleName": @"Objektiv",
                           @"CFBundlePackageType": @"APPL", @"CFBundleVersion": @"1"};
    if (![info writeToFile:[contents stringByAppendingPathComponent:@"Info.plist"] atomically:YES]) {
        [NSException raise:@"FixtureError" format:@"Could not write the bundle fixture"];
    }
    return path;
}

static NSDictionary *Item(NSString *name, NSString *path, OSStatus resolveStatus, OSStatus removeStatus) {
    NSMutableDictionary *item = [NSMutableDictionary dictionaryWithDictionary:
        @{@"name": name, @"resolveStatus": @(resolveStatus), @"removeStatus": @(removeStatus)}];
    if (path) {
        [item setObject:path forKey:@"path"];
    }
    return item;
}

static void Check(NSString *name, NSBundle *bundle, NSArray *items, NSArray *expectedRemoved,
                  NSUInteger expectedAttempts) {
    testItems = items;
    removalAttempts = 0;
    [removedItems removeAllObjects];
    BOOL changed = [ZeroKitUtilities removeStaleLoginItemForBundle:bundle];
    BOOL passed = changed == ([expectedRemoved count] > 0) &&
                  [removedItems isEqualToArray:expectedRemoved] && removalAttempts == expectedAttempts;
    printf("%s %s\n", passed ? "PASS" : "FAIL", [name UTF8String]);
    if (!passed) {
        failures++;
        NSLog(@"changed=%d, removal attempts=%lu, removed=%@", changed,
              (unsigned long)removalAttempts, removedItems);
    }
}

int main(void) {
    @autoreleasepool {
        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
                         [@"ObjektivLoginTests-" stringByAppendingString:[[NSUUID UUID] UUIDString]]];
        removedItems = [[NSMutableArray alloc] init];
        @try {
            NSString *currentPath = CreateBundle(root, @"new/Applications/Objektiv.app", @"com.nthloop.Objektiv");
            NSString *oldPath = CreateBundle(root, @"old/Applications/Objektiv.app", @"com.nthloop.Objektiv");
            NSString *lowercasePath = CreateBundle(root, @"lowercase/Objektiv.app", @"com.nthloop.objektiv");
            NSString *foreignPath = CreateBundle(root, @"unrelated/Objektiv.app", @"org.example.unrelated");
            NSBundle *bundle = [NSBundle bundleWithPath:currentPath];
            NSCAssert([[bundle bundleIdentifier] isEqualToString:@"com.nthloop.Objektiv"], @"Invalid bundle fixture");

            NSString *linkPath = [root stringByAppendingPathComponent:@"Current.app"];
            NSError *error = nil;
            if (![[NSFileManager defaultManager] createSymbolicLinkAtPath:linkPath
                                                     withDestinationPath:currentPath error:&error]) {
                [NSException raise:@"FixtureError" format:@"%@", error];
            }

            NSDictionary *old = Item(@"Objektiv", oldPath, noErr, noErr);
            NSDictionary *dead = Item(@"Objektiv.app", nil, fnfErr, noErr);
            NSDictionary *current = Item(@"Objektiv", currentPath, noErr, noErr);
            NSDictionary *symlink = Item(@"Objektiv", linkPath, noErr, noErr);
            NSDictionary *foreign = Item(@"Objektiv", foreignPath, noErr, noErr);
            NSDictionary *missingForeign = Item(@"Unrelated", nil, fnfErr, noErr);
            NSDictionary *lowercase = Item(@"Renamed copy", lowercasePath, noErr, noErr);
            NSDictionary *failedRemoval = Item(@"Objektiv", oldPath, noErr, permErr);
            NSDictionary *unresolved = Item(@"Objektiv", nil, permErr, noErr);
            NSDictionary *nullURL = Item(@"Objektiv", nil, noErr, noErr);

            Check(@"retained old version is replaced", bundle, @[old], @[old], 1);
            Check(@"deleted old version is replaced", bundle, @[dead], @[dead], 1);
            Check(@"current version is preserved", bundle, @[current], @[], 0);
            Check(@"symlink to current version is preserved", bundle, @[symlink], @[], 0);
            Check(@"bundle launched through symlink is preserved", [NSBundle bundleWithPath:linkPath], @[current], @[], 0);
            Check(@"symlink launch still recognizes a deleted copy's name", [NSBundle bundleWithPath:linkPath], @[dead], @[dead], 1);
            Check(@"unrelated bundle with same name is preserved", bundle, @[foreign], @[], 0);
            Check(@"unrelated missing item is preserved", bundle, @[missingForeign], @[], 0);
            Check(@"bundle identity ignores case and display name", bundle, @[lowercase], @[lowercase], 1);
            Check(@"manually removed login item stays absent", bundle, @[], @[], 0);
            Check(@"failed removal does not request replacement", bundle, @[failedRemoval], @[], 1);
            Check(@"unresolved item is preserved", bundle, @[unresolved], @[], 0);
            Check(@"successful resolution with NULL URL is preserved", bundle, @[nullURL], @[], 0);
            Check(@"only stale items are removed from a mixed list", bundle,
                  @[current, foreign, dead, old], @[dead, old], 2);
        } @finally {
            [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
            [removedItems release];
        }
        return failures ? 1 : 0;
    }
}
