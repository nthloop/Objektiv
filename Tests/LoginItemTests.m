#import <Cocoa/Cocoa.h>

// Compile the production helper against an in-memory Shared File List. These
// tests never read or change the user's real login items.
static NSMutableArray *testItems;
static NSMutableArray *removedItems;
static NSMutableArray *addedPaths;
static BOOL refuseNewItems;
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
              @"The check must not prompt or mount volumes");
    NSDictionary *entry = (NSDictionary *)item;
    NSString *path = [entry objectForKey:@"path"];
    *url = path ? (CFURLRef)[[NSURL fileURLWithPath:path] retain] : NULL;
    return [[entry objectForKey:@"resolveStatus"] intValue];
}

static OSStatus TestItemRemove(LSSharedFileListRef list, LSSharedFileListItemRef item) {
    OSStatus status = [[(NSDictionary *)item objectForKey:@"removeStatus"] intValue];
    if (status == noErr) {
        [removedItems addObject:(id)item];
        [testItems removeObjectIdenticalTo:(id)item];
    }
    return status;
}

static LSSharedFileListItemRef TestListInsertItemURL(LSSharedFileListRef list,
                                                    LSSharedFileListItemRef after,
                                                    CFStringRef name, IconRef icon, CFURLRef url,
                                                    CFDictionaryRef properties, CFArrayRef clear) {
    if (refuseNewItems) return NULL;
    [addedPaths addObject:[(NSURL *)url path]];
    return (LSSharedFileListItemRef)[[NSDictionary alloc] init];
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

static void Check(NSString *name, SEL action, NSBundle *bundle, NSArray *items,
                  NSArray *expectedRemoved, BOOL expectedAdded) {
    testItems = [[items mutableCopy] autorelease];
    [removedItems removeAllObjects];
    [addedPaths removeAllObjects];
    [ZeroKitUtilities performSelector:action withObject:bundle];
    NSArray *expectedPaths = expectedAdded ? @[[bundle bundlePath]] : @[];
    BOOL passed = [removedItems isEqualToArray:expectedRemoved] && [addedPaths isEqualToArray:expectedPaths];
    printf("%s %s\n", passed ? "PASS" : "FAIL", [name UTF8String]);
    if (!passed) {
        failures++;
        NSLog(@"removed=%@, added=%@", removedItems, addedPaths);
    }
}

int main(void) {
    @autoreleasepool {
        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
                         [@"ObjektivLoginTests-" stringByAppendingString:[[NSUUID UUID] UUIDString]]];
        removedItems = [[NSMutableArray alloc] init];
        addedPaths = [[NSMutableArray alloc] init];
        @try {
            NSString *currentPath = CreateBundle(root, @"new/Applications/Objektiv.app", @"com.nthloop.Objektiv");
            NSString *oldPath = CreateBundle(root, @"old/Applications/Objektiv.app", @"com.nthloop.Objektiv");
            NSString *foreignPath = CreateBundle(root, @"foreign/Applications/Objektiv.app", @"org.example.other");
            NSBundle *bundle = [NSBundle bundleWithPath:currentPath];

            NSDictionary *dead = Item(@"Objektiv.app", nil, fnfErr, noErr);
            NSDictionary *deadWithoutExtension = Item(@"Objektiv", nil, fnfErr, noErr);
            NSDictionary *deadUnrelated = Item(@"Unrelated", nil, fnfErr, noErr);
            NSDictionary *deadDocument = Item(@"Objektiv.pdf", nil, fnfErr, noErr);
            NSDictionary *current = Item(@"Objektiv", currentPath, noErr, noErr);
            NSDictionary *old = Item(@"Objektiv", oldPath, noErr, noErr);
            NSDictionary *foreign = Item(@"Objektiv", foreignPath, noErr, noErr);
            NSDictionary *notAnApp = Item(@"Objektiv", root, noErr, noErr);
            NSDictionary *failedRemoval = Item(@"Objektiv", nil, fnfErr, permErr);
            NSDictionary *unresolved = Item(@"Objektiv", nil, permErr, noErr);
            NSArray *others = @[foreign, notAnApp, deadUnrelated, deadDocument, unresolved];

            SEL start = @selector(replaceDeadLoginItemForBundle:);
            Check(@"at startup, the item of a deleted copy is replaced", start, bundle, @[dead], @[dead], YES);
            Check(@"the same, listed without .app", start, bundle, @[deadWithoutExtension], @[deadWithoutExtension], YES);
            Check(@"the item of this copy stays", start, bundle, @[current], @[], NO);
            Check(@"the item of an old version that still exists stays", start, bundle, @[old], @[], NO);
            Check(@"other items stay", start, bundle, others, @[], NO);
            Check(@"a removed item does not come back", start, bundle, @[], @[], NO);
            Check(@"nothing is added if the dead item cannot be removed", start, bundle, @[failedRemoval], @[], NO);
            Check(@"an unreadable list is left alone", start, bundle, nil, @[], NO);

            SEL enable = @selector(enableLoginItemForBundle:);
            Check(@"turning it on adds this copy", enable, bundle, others, @[], YES);
            Check(@"turning it on clears a dead item first", enable, bundle, @[dead], @[dead], YES);
            refuseNewItems = YES;
            Check(@"a refused new item does no harm", enable, bundle, @[], @[], NO);
            refuseNewItems = NO;

            SEL disable = @selector(disableLoginItemForBundle:);
            Check(@"turning it off removes this copy", disable, bundle, @[current], @[current], NO);
            Check(@"turning it off removes old versions and dead items", disable, bundle, @[old, dead], @[old, dead], NO);
            Check(@"turning it off leaves other items alone", disable, bundle, others, @[], NO);
            Check(@"turning it off copes with an unreadable list", disable, bundle, nil, @[], NO);
        } @finally {
            [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
            [removedItems release];
            [addedPaths release];
        }
        return failures ? 1 : 0;
    }
}
