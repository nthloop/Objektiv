//
//  ZeroKitUtilities.m
//  Objektiv
//
//  A stripped-down version of the ZeroKit's ZeroKitUtilities class,
//  mainly containing code we use in this project.
//

#import "ZeroKitUtilities.h"

typedef NS_ENUM(NSUInteger, LoginItemAction) {
    LoginItemEnable,
    LoginItemDisable,
    LoginItemMigrate
};

static BOOL InsertLoginItem(LSSharedFileListRef list, NSURL *url) {
    LSSharedFileListItemRef item = LSSharedFileListInsertItemURL(list, kLSSharedFileListItemLast, NULL, NULL, (CFURLRef)url, NULL, NULL);
    if (!item) {
        NSLog(@"Unable to add the login item for %@.", url);
        return NO;
    }
    CFRelease(item);
    return YES;
}

@implementation ZeroKitUtilities

+ (void)registerDefaultsForBundle: (NSBundle *)bundle {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *path = [bundle pathForResource: @"Defaults" ofType: @"plist"];
    NSDictionary *applicationDefaults = [[[NSDictionary alloc] initWithContentsOfFile: path] autorelease];

    [defaults registerDefaults: applicationDefaults];
}

// A login item can still point to an older copy after an upgrade, whether or not
// Homebrew has deleted that copy. Only an explicit enable can add a missing item.
+ (void)updateLoginItemForBundle: (NSBundle *)bundle action: (LoginItemAction)action {
    NSString *applicationPath = [[bundle bundlePath] stringByResolvingSymlinksInPath];
    if (!applicationPath || (action != LoginItemDisable && ![[NSFileManager defaultManager] fileExistsAtPath: applicationPath])) {
        return;
    }

    LSSharedFileListRef sharedFileList = LSSharedFileListCreate(NULL, kLSSharedFileListSessionLoginItems, NULL);
    NSString *applicationName = [[applicationPath lastPathComponent] stringByDeletingPathExtension];
    NSString *applicationIdentifier = [bundle bundleIdentifier];
    NSURL *previousURL = nil;
    BOOL foundCurrent = NO;
    BOOL removed = NO;

    if (sharedFileList) {
        NSArray *sharedFileListArray = (NSArray *)LSSharedFileListCopySnapshot(sharedFileList, NULL);
        if (!sharedFileListArray) {
            NSLog(@"Unable to read the shared file list.");
            CFRelease(sharedFileList);
            return;
        }

        for (id sharedFile in sharedFileListArray) {
            LSSharedFileListItemRef sharedFileListItem = (LSSharedFileListItemRef)sharedFile;
            CFURLRef applicationPathURL = NULL;
            OSStatus status = LSSharedFileListItemResolve(sharedFileListItem, kLSSharedFileListNoUserInteraction | kLSSharedFileListDoNotMountVolumes, &applicationPathURL, NULL);
            BOOL current = NO;
            BOOL stale = NO;
            if (status == fnfErr) {
                // A deleted bundle cannot provide its identifier; use the saved name.
                NSString *name = [(NSString *)LSSharedFileListItemCopyDisplayName(sharedFileListItem) autorelease];
                stale = [name isEqualToString: applicationName] || [name isEqualToString: [applicationPath lastPathComponent]];
            } else if (status == noErr && [(NSURL *)applicationPathURL isFileURL]) {
                NSString *resolvedPath = [[(NSURL *)applicationPathURL path] stringByResolvingSymlinksInPath];
                current = [resolvedPath isEqualToString: applicationPath];
                if (current) {
                    foundCurrent = YES;
                } else {
                    NSString *identifier = [[NSBundle bundleWithPath: resolvedPath] bundleIdentifier];
                    stale = [applicationIdentifier length] > 0 && [identifier length] > 0 &&
                        [identifier caseInsensitiveCompare: applicationIdentifier] == NSOrderedSame;
                }
            }

            if (stale || (current && action == LoginItemDisable)) {
                OSStatus result = LSSharedFileListItemRemove(sharedFileList, sharedFileListItem);
                if (result == noErr) {
                    removed = YES;
                    if (status == noErr) {
                        previousURL = [[(NSURL *)applicationPathURL retain] autorelease];
                    }
                } else {
                    NSLog(@"Unable to remove the login item (%d).", (int)result);
                }
            }

            if (applicationPathURL) {
                CFRelease(applicationPathURL);
            }
        }

        if (!foundCurrent && (action == LoginItemEnable || (action == LoginItemMigrate && removed))) {
            // An old item blocks insertion. Restore it if replacement fails,
            // or retry the new path once if the old copy is already gone.
            NSURL *url = [NSURL fileURLWithPath: applicationPath];
            if (!InsertLoginItem(sharedFileList, url) && removed) {
                InsertLoginItem(sharedFileList, previousURL ?: url);
            }
        }

        [sharedFileListArray release];
        CFRelease(sharedFileList);
    } else {
        NSLog(@"Unable to create the shared file list.");
    }
}

+ (void)enableLoginItemForBundle: (NSBundle *)bundle {
    [self updateLoginItemForBundle: bundle action: LoginItemEnable];
}

+ (void)disableLoginItemForBundle: (NSBundle *)bundle {
    [self updateLoginItemForBundle: bundle action: LoginItemDisable];
}

+ (void)migrateLoginItemForBundle: (NSBundle *)bundle {
    [self updateLoginItemForBundle: bundle action: LoginItemMigrate];
}

@end
