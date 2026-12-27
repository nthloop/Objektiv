//
//  ZeroKitUtilities.m
//  Objektiv
//
//  A stripped-down version of the ZeroKit's ZeroKitUtilities class,
//  mainly containing code we use in this project.
//

#import "ZeroKitUtilities.h"

@implementation ZeroKitUtilities

+ (void)registerDefaultsForBundle: (NSBundle *)bundle {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *path = [bundle pathForResource: @"Defaults" ofType: @"plist"];
    NSDictionary *applicationDefaults = [[[NSDictionary alloc] initWithContentsOfFile: path] autorelease];

    [defaults registerDefaults: applicationDefaults];
}

+ (void)enableLoginItemForBundle: (NSBundle *)bundle {
    LSSharedFileListRef sharedFileList = LSSharedFileListCreate(NULL, kLSSharedFileListSessionLoginItems, NULL);
    NSString *applicationPath = [bundle bundlePath];
    CFURLRef applicationPathURL = (CFURLRef)[NSURL fileURLWithPath: applicationPath];

    if (sharedFileList) {
        LSSharedFileListItemRef sharedFileListItem = LSSharedFileListInsertItemURL(sharedFileList, kLSSharedFileListItemLast, NULL, NULL, applicationPathURL, NULL, NULL);

        if (sharedFileListItem) {
            CFRelease(sharedFileListItem);
        }

        CFRelease(sharedFileList);
    } else {
        NSLog(@"Unable to create the shared file list.");
    }
}

+ (void)disableLoginItemForBundle: (NSBundle *)bundle {
    LSSharedFileListRef sharedFileList = LSSharedFileListCreate(NULL, kLSSharedFileListSessionLoginItems, NULL);
    NSString *applicationPath = [bundle bundlePath];
    CFURLRef applicationPathURL = (CFURLRef)[NSURL fileURLWithPath: applicationPath];

    if (sharedFileList) {
        NSArray *sharedFileListArray = nil;
        UInt32 seedValue;

        sharedFileListArray = (NSArray *)LSSharedFileListCopySnapshot(sharedFileList, &seedValue);

        for (id sharedFile in sharedFileListArray) {
            LSSharedFileListItemRef sharedFileListItem = (LSSharedFileListItemRef)sharedFile;

            LSSharedFileListItemResolve(sharedFileListItem, 0, (CFURLRef *)&applicationPathURL, NULL);

            if (applicationPathURL != NULL) {
                NSString *resolvedApplicationPath = [(NSURL *)applicationPathURL path];

                if ([resolvedApplicationPath compare: applicationPath] == NSOrderedSame) {
                    LSSharedFileListItemRemove(sharedFileList, sharedFileListItem);
                }
            }
        }

        CFRelease(sharedFileListArray);
        CFRelease(sharedFileList);
    } else {
        NSLog(@"Unable to create the shared file list.");
    }
}

// macOS keeps one login item per app, tied to one copy of it. Homebrew deletes the old
// version after an upgrade, which leaves an item that does nothing and blocks a new one.
+ (BOOL)removeDeadLoginItemForBundle: (NSBundle *)bundle {
    LSSharedFileListRef sharedFileList = LSSharedFileListCreate(NULL, kLSSharedFileListSessionLoginItems, NULL);
    NSString *applicationName = [[[bundle bundlePath] lastPathComponent] stringByDeletingPathExtension];
    BOOL removed = NO;

    if (sharedFileList) {
        NSArray *sharedFileListArray = (NSArray *)LSSharedFileListCopySnapshot(sharedFileList, NULL);

        for (id sharedFile in sharedFileListArray) {
            LSSharedFileListItemRef sharedFileListItem = (LSSharedFileListItemRef)sharedFile;
            NSString *name = [(NSString *)LSSharedFileListItemCopyDisplayName(sharedFileListItem) autorelease];

            if (![[name stringByDeletingPathExtension] isEqualToString: applicationName]) {
                continue;
            }

            CFURLRef applicationPathURL = NULL;
            OSStatus status = LSSharedFileListItemResolve(sharedFileListItem, kLSSharedFileListNoUserInteraction | kLSSharedFileListDoNotMountVolumes, &applicationPathURL, NULL);

            if (status == fnfErr) {
                LSSharedFileListItemRemove(sharedFileList, sharedFileListItem);
                removed = YES;
            }

            if (applicationPathURL) {
                CFRelease(applicationPathURL);
            }
        }

        [sharedFileListArray release];
        CFRelease(sharedFileList);
    } else {
        NSLog(@"Unable to create the shared file list.");
    }

    return removed;
}

@end
