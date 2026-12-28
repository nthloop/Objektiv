#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>
#import "../Objektiv/Browsers.h"
#import "../Objektiv/Constants.h"
#import "../Objektiv/mozilla/NSWorkspace+Utils.h"

// Compile the real browser list against made-up installed browsers. The test
// runner puts the app's Blacklist.plist next to this program.
static NSArray *installed;

@implementation NSWorkspace (CaminoDefaultBrowserAdditions)

- (NSArray *)installedBrowserIdentifiers { return installed; }
- (NSString *)defaultBrowserIdentifier { return [installed lastObject]; }
- (void)setDefaultBrowserWithIdentifier:(NSString *)bundleID {}

@end

static NSString *PathForIdentifier(id self, SEL command, NSString *identifier) {
    return [NSString stringWithFormat:@"/Applications/%@.app", identifier];
}

static NSUInteger failures;

static void CheckSelection(NSString *saved, NSString *expected) {
    [[NSUserDefaults standardUserDefaults] registerDefaults:@{PrefSelectedBrowser: saved}];
    NSString *selected = [Browsers sharedInstance].defaultBrowserIdentifier;
    BOOL passed = [selected isEqualToString:expected];
    printf("%s forward links to %s when %s was selected\n",
           passed ? "PASS" : "FAIL", expected.UTF8String, saved.UTF8String);
    if (!passed) failures++;
}

static void Check(NSString *name, NSArray *identifiers, NSArray *expected) {
    installed = identifiers;
    Browsers *browsers = [[Browsers alloc] init];
    [browsers findBrowsers];
    NSArray *listed = [browsers.browsers valueForKey:@"identifier"];
    BOOL passed = [[NSSet setWithArray:listed] isEqualToSet:[NSSet setWithArray:expected]] &&
                  listed.count == expected.count;
    printf("%s %s\n", passed ? "PASS" : "FAIL", name.UTF8String);
    if (!passed) {
        failures++;
        NSLog(@"listed %@, expected %@", listed, expected);
    }
}

int main(void) {
    @autoreleasepool {
        method_setImplementation(class_getInstanceMethod([NSWorkspace class],
                                     @selector(absolutePathForAppBundleWithIdentifier:)),
                                 (IMP)PathForIdentifier);
        [[NSUserDefaults standardUserDefaults] registerDefaults:@{PrefBlacklist: @[]}];

        NSString *safari = @"com.apple.Safari", *chrome = @"com.google.Chrome";

        Check(@"other browsers are listed", @[safari, chrome], @[safari, chrome]);
        Check(@"Objektiv is not listed, spelled as in its Info.plist",
              @[safari, @"com.nthloop.Objektiv"], @[safari]);
        Check(@"Objektiv is not listed in lower case", @[safari, @"com.nthloop.objektiv"], @[safari]);
        Check(@"Objektiv is not listed when macOS reports both spellings",
              @[@"com.nthloop.objektiv", safari, @"com.nthloop.Objektiv"], @[safari]);
        Check(@"other apps to hide are not listed in any case",
              @[@"com.googlecode.iterm2", @"com.evernote.Evernote", chrome], @[chrome]);

        CheckSelection(@"com.nthloop.Objektiv", safari);
        CheckSelection(@"com.nthloop.objektiv", safari);
        CheckSelection(chrome, chrome);
        return failures ? 1 : 0;
    }
}
