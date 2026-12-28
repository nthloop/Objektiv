//
//  ZeroKitUtilities.m
//  Objektiv
//
//  A stripped-down version of the ZeroKit's ZeroKitUtilities class,
//  mainly containing code we use in this project.
//

#import "ZeroKitUtilities.h"

// Removes the login items of deleted copies of the app and, if asked, of all other copies too.
static BOOL RemoveLoginItems(NSBundle *bundle, BOOL includeExisting) {
    LSSharedFileListRef sharedFileList = LSSharedFileListCreate(NULL, kLSSharedFileListSessionLoginItems, NULL);
    if (!sharedFileList) {
        NSLog(@"Unable to create the shared file list.");
        return NO;
    }

    NSString *fileName = [[bundle bundlePath] lastPathComponent];
    NSString *applicationName = [fileName stringByDeletingPathExtension];
    NSArray *items = [(NSArray *)LSSharedFileListCopySnapshot(sharedFileList, NULL) autorelease];
    BOOL removed = NO;

    for (id object in items) {
        LSSharedFileListItemRef item = (LSSharedFileListItemRef)object;
        CFURLRef url = NULL;
        OSStatus status = LSSharedFileListItemResolve(item, kLSSharedFileListNoUserInteraction | kLSSharedFileListDoNotMountVolumes, &url, NULL);
        BOOL matches = NO;

        if (status == fnfErr) {
            // A deleted app has no bundle ID to compare, only the name in the list.
            NSString *name = [(NSString *)LSSharedFileListItemCopyDisplayName(item) autorelease];
            matches = [name isEqualToString: applicationName] || [name isEqualToString: fileName];
        } else if (status == noErr && url && includeExisting) {
            NSString *identifier = [[NSBundle bundleWithPath: [(NSURL *)url path]] bundleIdentifier];
            matches = identifier && [identifier caseInsensitiveCompare: [bundle bundleIdentifier]] == NSOrderedSame;
        }

        if (matches && LSSharedFileListItemRemove(sharedFileList, item) == noErr) {
            removed = YES;
        }
        if (url) {
            CFRelease(url);
        }
    }

    CFRelease(sharedFileList);
    return removed;
}

@implementation ZeroKitUtilities

+ (void)registerDefaultsForBundle: (NSBundle *)bundle {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *path = [bundle pathForResource: @"Defaults" ofType: @"plist"];
    NSDictionary *applicationDefaults = [[[NSDictionary alloc] initWithContentsOfFile: path] autorelease];

    [defaults registerDefaults: applicationDefaults];
}

+ (void)enableLoginItemForBundle: (NSBundle *)bundle {
    // macOS keeps one login item per app, so a dead one would block the new one.
    RemoveLoginItems(bundle, NO);

    LSSharedFileListRef sharedFileList = LSSharedFileListCreate(NULL, kLSSharedFileListSessionLoginItems, NULL);
    NSString *applicationPath = [bundle bundlePath];
    CFURLRef applicationPathURL = (CFURLRef)[NSURL fileURLWithPath: applicationPath];

    if (sharedFileList) {
        LSSharedFileListItemRef sharedFileListItem = LSSharedFileListInsertItemURL(sharedFileList, kLSSharedFileListItemLast, NULL, NULL, applicationPathURL, NULL, NULL);

        if (sharedFileListItem) {
            CFRelease(sharedFileListItem);
        } else {
            NSLog(@"Unable to add the login item.");
        }

        CFRelease(sharedFileList);
    } else {
        NSLog(@"Unable to create the shared file list.");
    }
}

+ (void)disableLoginItemForBundle: (NSBundle *)bundle {
    RemoveLoginItems(bundle, YES);
}

+ (void)replaceDeadLoginItemForBundle: (NSBundle *)bundle {
    if (RemoveLoginItems(bundle, NO)) {
        [self enableLoginItemForBundle: bundle];
    }
}

@end
