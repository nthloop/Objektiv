//
//  AppDelegate.m
//  Objektiv
//
//  Created by Ankit Solanki on 01/11/12.
//  Copyright (c) 2012 nth loop. All rights reserved.
//

#import "AppDelegate.h"
#import "BrowserItem.h"
#import "Browsers.h"
#import "Constants.h"
#import "PrefsController.h"
#import "ImageUtils.h"
#import "BrowsersMenu.h"
#import "OverlayWindow.h"
#import "ZeroKitUtilities.h"
#import "Shortcut.h"
#import "PFMoveApplication.h"
#import "CDEvents.h"
#import "HomebrewUpgrade.h"

@interface AppDelegate()
{
    @private
    NSStatusItem *statusBarIcon;
    BrowsersMenu *browserMenu;
    NSUserDefaults *defaults;
    NSWorkspace *sharedWorkspace;
    OverlayWindow *overlayWindow;
    CDEvents *cdEvents;
    HomebrewUpgrade *homebrewUpgrade;
    BOOL checkedLoginItem;
    BOOL restarting;
    NSString *_defaultBrowser;
}
@end

@implementation AppDelegate

{} // TODO Figure out why the first pragma mark requires this empty block to show up

#pragma mark - NSApplicationDelegate

- (void)applicationWillFinishLaunching:(NSNotification *)aNotification
{
    NSAppleEventManager *em = [NSAppleEventManager sharedAppleEventManager];
    [em setEventHandler:self
            andSelector:@selector(getUrl:withReplyEvent:)
          forEventClass:kInternetEventClass
             andEventID:kAEGetURL];
}

- (void)applicationDidFinishLaunching:(NSNotification *)aNotification
{

    PFMoveToApplicationsFolderIfNecessary();

    NSLog(@"applicationDidFinishLaunching");

    self.prefsController = [[PrefsController alloc] initWithWindowNibName:@"PrefsController"];
    sharedWorkspace = [NSWorkspace sharedWorkspace];

    browserMenu = [[BrowsersMenu alloc] init];

    NSLog(@"Setting defaults");
    [ZeroKitUtilities registerDefaultsForBundle:[NSBundle mainBundle]];
    defaults = [NSUserDefaults standardUserDefaults];

    homebrewUpgrade = [[HomebrewUpgrade alloc] initWithAppPath:[[NSBundle mainBundle] bundlePath]];
    [self checkLoginItem];
    if (!homebrewUpgrade.otherVersion) [self displayAreWeDefaultMsg];

    [defaults addObserver:self
               forKeyPath:PrefAutoHideIcon
                  options:NSKeyValueObservingOptionNew
                  context:NULL];
    [defaults addObserver:self
               forKeyPath:PrefStartAtLogin
                  options:NSKeyValueObservingOptionNew
                  context:NULL];
    
    [[MASShortcutBinder sharedBinder] bindShortcutWithDefaultsKey:PrefHotkey toAction:^{
        [self hotkeyTriggered];
     }];
    
    [[Browsers sharedInstance] findBrowsers];
    [self showAndHideIcon:nil];

    overlayWindow = [[OverlayWindow alloc] init];

    @try {
        [self watchApplicationsFolder];
    } @catch (NSException *exception) {
        if (![exception.name isEqualToString:CDEventsEventStreamCreationFailureException]) @throw;
        NSLog(@"Can't watch for application changes: %@", exception);
    }
    [self watchHomebrew];
    // The link may already have changed before the watcher was registered.
    [self restartAfterUpgrade];

    NSLog(@"applicationDidFinishLaunching :: finish");
}

- (void)watchApplicationsFolder
{
    // Watch the /Applications & ~/Applications directories for a change
    NSArray *urls = @[
        [NSURL URLWithString:@"/Applications"],
        [NSURL URLWithString:[NSHomeDirectoryForUser(NSUserName()) stringByAppendingString:@"/Applications"]]
    ];

    cdEvents = [[CDEvents alloc] initWithURLs:urls block:^(CDEvents *watcher, CDEvent *event) {
        [[Browsers sharedInstance] findBrowsersAsync];
    }];
    cdEvents.ignoreEventsFromSubDirectories = YES;
}

- (void)watchHomebrew
{
    __weak AppDelegate *weakSelf = self;
    [homebrewUpgrade watchWithBlock:^{
        [weakSelf restartAfterUpgrade];
    }];
}

- (BOOL)canRestart
{
    BOOL prefsAreOpen = self.prefsController.isWindowLoaded && self.prefsController.window.isVisible;
    return !browserMenu.menuIsOpen && !overlayWindow.isVisible && !prefsAreOpen;
}

- (void)checkLoginItem
{
    // An obsolete copy can itself be started at login. Wait for a missing
    // link to return before deciding whether this copy should repair it.
    if (checkedLoginItem || (homebrewUpgrade && !homebrewUpgrade.isCurrent)) return;
    checkedLoginItem = YES;
    if ([defaults boolForKey:PrefStartAtLogin]) {
        [ZeroKitUtilities migrateLoginItemForBundle:[NSBundle mainBundle]];
    }
}

- (void)restartAfterUpgrade
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:_cmd object:nil];
    if (restarting) return;

    NSURL *newVersion = homebrewUpgrade.otherVersion;
    if (!newVersion) {
        [self checkLoginItem];
        return;
    }
    checkedLoginItem = NO;

    if (![self canRestart])
    {
        [self performSelector:_cmd withObject:nil afterDelay:10];
        return;
    }

    NSLog(@"Restarting as %@", newVersion.path);
    restarting = YES;

    NSWorkspaceOpenConfiguration *configuration = [NSWorkspaceOpenConfiguration configuration];
    // Reuse this exact installation if it is already running, never the old one.
    configuration.createsNewApplicationInstance = NO;
    configuration.allowsRunningApplicationSubstitution = NO;
    configuration.activates = NO;
    configuration.promptsUserIfNeeded = NO;
    __weak AppDelegate *weakSelf = self;
    [sharedWorkspace openApplicationAtURL:newVersion
                            configuration:configuration
                        completionHandler:^(NSRunningApplication *app, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (error) NSLog(@"Can't open the new version: %@", error);
            [weakSelf finishRestart:app atURL:newVersion];
        });
    }];
}

- (void)finishRestart:(NSRunningApplication *)app atURL:(NSURL *)url
{
    // Another link change may have arrived while the launch was in progress.
    if (![url.path isEqualToString:homebrewUpgrade.otherVersion.path]) {
        restarting = NO;
        [self restartAfterUpgrade];
        return;
    }
    if (!app || app.terminated || [app isEqual:[NSRunningApplication currentApplication]] ||
        ![app.bundleURL.path.stringByResolvingSymlinksInPath isEqualToString:url.path]) {
        restarting = NO;
        return;
    }
    // A reused process can still be launching, or the user may have opened the menu.
    if (!app.finishedLaunching || ![self canRestart]) {
        __weak AppDelegate *weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            [weakSelf finishRestart:app atURL:url];
        });
        return;
    }

    // A reused instance does not run its startup migration again.
    if ([defaults boolForKey:PrefStartAtLogin]) {
        [ZeroKitUtilities migrateLoginItemForBundle:[NSBundle bundleWithURL:url]];
    }
    [NSApp terminate:nil];
}

- (BOOL)applicationShouldHandleReopen: (NSApplication *)application hasVisibleWindows: (BOOL)visibleWindows
{
    [self showAndHideIcon:nil];
    return YES;
}

#pragma mark - NSKeyValueObserving

-(void)observeValueForKeyPath:(NSString *)keyPath
                     ofObject:(id)object
                       change:(NSDictionary *)change
                      context:(void *)context
{
    if ([keyPath isEqualToString:PrefAutoHideIcon])
    {
        [self showAndHideIcon:nil];
    }
    if ([keyPath isEqualToString:PrefStartAtLogin])
    {
        [self toggleLoginItem];
    }
}

#pragma mark - "Business" Logic

- (NSArray*) browsers
{
    return [Browsers browsers];
}

- (void) selectABrowser:sender
{
    NSString *newDefaultBrowser = [sender respondsToSelector:@selector(representedObject)]
        ? [sender representedObject]
        :sender;

    NSLog(@"Selecting a browser: %@", newDefaultBrowser);
    [Browsers sharedInstance].defaultBrowserIdentifier = newDefaultBrowser;
    [self performSelector:@selector(updateStatusBarIcon) withObject:nil afterDelay:0.1];
    
    if ([defaults boolForKey:PrefShowNotifications])
    {
        [self showNotification:newDefaultBrowser];
    }
}

- (NSBundle *)loginItemBundle
{
    NSBundle *running = [NSBundle mainBundle];
    NSURL *selected = homebrewUpgrade.otherVersion;
    if (!selected) return running;
    NSBundle *replacement = [NSBundle bundleWithURL:selected];
    if (!replacement.executablePath) return running;

    // Keep the working copy if its replacement failed to launch. Homebrew
    // may also have deleted this copy while Preferences was open.
    if (![[NSFileManager defaultManager] fileExistsAtPath:running.bundlePath]) return replacement;
    NSArray *copies = [NSRunningApplication runningApplicationsWithBundleIdentifier:running.bundleIdentifier];
    for (NSRunningApplication *app in copies) {
        if (!app.terminated && app.finishedLaunching &&
            [app.bundleURL.path.stringByResolvingSymlinksInPath isEqualToString:selected.path]) return replacement;
    }
    return running;
}

- (void) toggleLoginItem
{
    if ([defaults boolForKey:PrefStartAtLogin])
    {
        [ZeroKitUtilities enableLoginItemForBundle:[self loginItemBundle]];
    }
    else
    {
        [ZeroKitUtilities disableLoginItemForBundle:[NSBundle mainBundle]];
    }
}

#pragma mark - UI


- (void) hotkeyTriggered
{
    NSLog(@"@Hotkey triggered");
    if (overlayWindow.isVisible) {
        [overlayWindow close];
        return;
    }
    [overlayWindow makeKeyAndOrderFront:NSApp];
    [self showAndHideIcon:nil];
}

- (void) createStatusBarIcon
{
    NSLog(@"createStatusBarIcon");
    if (statusBarIcon != nil) return;
    NSStatusBar *statusBar = [NSStatusBar systemStatusBar];

    statusBarIcon = [statusBar statusItemWithLength:NSVariableStatusItemLength];
    statusBarIcon.toolTip = AppDescription;
    [self updateStatusBarIcon];
    statusBarIcon.highlightMode = YES;

    statusBarIcon.menu = browserMenu;
}

- (void) updateStatusBarIcon;
{
    NSString *identifier = [Browsers sharedInstance].defaultBrowserIdentifier;
    statusBarIcon.image = [ImageUtils statusBarIconForAppId:identifier];

    if ([identifier isEqualToString:_defaultBrowser]) return;
    _defaultBrowser = identifier;
    [[Browsers sharedInstance] findBrowsersAsync];
}

- (void) destroyStatusBarIcon
{
    NSLog(@"destroyStatusBarIcon");
    if (![defaults boolForKey:PrefAutoHideIcon])
    {
        return;
    }
    if (browserMenu.menuIsOpen)
    {
        [self performSelector:@selector(destroyStatusBarIcon) withObject:nil afterDelay:10];
    }
    else
    {
        [[statusBarIcon statusBar] removeStatusItem:statusBarIcon];
        statusBarIcon = nil;
    }
}

- (void) showAndHideIcon:(NSEvent*)hotKeyEvent
{
    NSLog(@"showAndHideIcon");
    [self createStatusBarIcon];
    if ([defaults boolForKey:PrefAutoHideIcon])
    {
        [self performSelector:@selector(destroyStatusBarIcon) withObject:nil afterDelay:10];
    }
}

- (void) showAbout
{
    [[NSApplication sharedApplication] orderFrontStandardAboutPanel:nil];
}

- (void) doQuit
{
    [NSApp terminate:nil];
}

#pragma mark - Utilities

- (void) showNotification:(NSString *)browserIdentifier
{
    NSString *browserPath = [sharedWorkspace absolutePathForAppBundleWithIdentifier:browserIdentifier];
    NSString *browserName = [[NSFileManager defaultManager] displayNameAtPath:browserPath];
    NSUserNotification *notification = [[NSUserNotification alloc] init];
    notification.title = [NSString stringWithFormat:NotificationTitle, browserName];
    notification.informativeText = [NSString stringWithFormat:NotificationText, browserName, AppName];
    NSUserNotificationCenter* center = [NSUserNotificationCenter defaultUserNotificationCenter];
    center.delegate = self;
    [center deliverNotification:notification];
}

- (BOOL)userNotificationCenter:(NSUserNotificationCenter *)center shouldPresentNotification:(NSUserNotification *)notification
{
    return YES;
}

-(void)displayAreWeDefaultMsg
{
    if([defaults boolForKey:PrefAreWeDefault]) return;
    if([[[NSBundle mainBundle] bundleIdentifier] caseInsensitiveCompare:[[Browsers sharedInstance] systemDefaultBrowser]] == NSOrderedSame) {
        return;
    }
    
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setShowsSuppressionButton:YES];
    [alert setMessageText:NSLocalizedString(@"Non Default Browser", @"Non Default Browser")];
    [alert setInformativeText:NSLocalizedString(@"No Default Browser Information", @"No Default Browser Information")];
    [alert addButtonWithTitle:NSLocalizedString(@"Set As Default", @"Set As Default")];
    NSButton *cancelButton = [alert addButtonWithTitle:NSLocalizedString(@"Cancel", @"Cancel")];
    [cancelButton setKeyEquivalent:@"\e"];
    
    if ([alert runModal] == NSAlertFirstButtonReturn) {
        [[Browsers sharedInstance] setOurselvesAsDefaultBrowser];
    }
    
    if ([[alert suppressionButton] state] == NSOnState) {
        NSLog(@"Suppress");
        [defaults setBool:YES forKey:PrefAreWeDefault];
    }
}

#pragma mark - File Handlers

- (BOOL)application:(NSApplication *)theApplication openFile:(NSString *)filename
{
    [self openWithBrowser:[NSString stringWithFormat:kLocalFileUri, filename]];
    return YES;
}

- (void)getUrl:(NSAppleEventDescriptor *)event
withReplyEvent:(NSAppleEventDescriptor *)replyEvent
{
    [self openWithBrowser:[[event paramDescriptorForKeyword:keyDirectObject]
                           stringValue]];
}

- (void)openWithBrowser:(NSString*)location
{
    
    NSArray *urls = [NSArray arrayWithObject:[NSURL URLWithString:location]];
    
    int options = NSWorkspaceLaunchAsync;
    
    [[NSWorkspace sharedWorkspace] openURLs: urls
                    withAppBundleIdentifier: [[Browsers sharedInstance] defaultBrowserIdentifier]
                                    options: options
             additionalEventParamDescriptor: nil
                          launchIdentifiers: nil];
}

@end
