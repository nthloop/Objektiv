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

// A login item can still point to an older copy after an upgrade, whether or not
// Homebrew has deleted that copy. Leave the current item and an empty list alone.
+ (BOOL)removeStaleLoginItemForBundle: (NSBundle *)bundle {
    LSSharedFileListRef sharedFileList = LSSharedFileListCreate(NULL, kLSSharedFileListSessionLoginItems, NULL);
    NSString *applicationPath = [[bundle bundlePath] stringByResolvingSymlinksInPath];
    NSString *applicationName = [[applicationPath lastPathComponent] stringByDeletingPathExtension];
    NSString *applicationIdentifier = [bundle bundleIdentifier];
    BOOL removed = NO;

    if (sharedFileList) {
        NSArray *sharedFileListArray = (NSArray *)LSSharedFileListCopySnapshot(sharedFileList, NULL);

        for (id sharedFile in sharedFileListArray) {
            LSSharedFileListItemRef sharedFileListItem = (LSSharedFileListItemRef)sharedFile;
            CFURLRef applicationPathURL = NULL;
            OSStatus status = LSSharedFileListItemResolve(sharedFileListItem, kLSSharedFileListNoUserInteraction | kLSSharedFileListDoNotMountVolumes, &applicationPathURL, NULL);
            BOOL stale = NO;

            if (status == fnfErr) {
                // A deleted bundle cannot provide its identifier; use the saved name.
                NSString *name = [(NSString *)LSSharedFileListItemCopyDisplayName(sharedFileListItem) autorelease];
                stale = [[name stringByDeletingPathExtension] isEqualToString: applicationName];
            } else if (status == noErr && applicationPathURL) {
                NSString *resolvedPath = [[(NSURL *)applicationPathURL path] stringByResolvingSymlinksInPath];
                if (![resolvedPath isEqualToString: applicationPath]) {
                    NSString *identifier = [[NSBundle bundleWithPath: resolvedPath] bundleIdentifier];
                    stale = [applicationIdentifier length] > 0 && [identifier length] > 0 &&
                        [identifier caseInsensitiveCompare: applicationIdentifier] == NSOrderedSame;
                }
            }

            if (stale && LSSharedFileListItemRemove(sharedFileList, sharedFileListItem) == noErr) {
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
