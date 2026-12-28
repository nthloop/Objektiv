//
//  HomebrewUpgrade.h
//  Objektiv
//

#import <Foundation/Foundation.h>

// Notices when Homebrew has installed another version of this app.
//
// Homebrew keeps every version in its own folder, such as
// /opt/homebrew/Cellar/objektiv/0.7.0, and points the link
// /opt/homebrew/opt/objektiv at the current one.
@interface HomebrewUpgrade : NSObject

// Returns nil if Homebrew did not install the app at this path.
- (instancetype)initWithAppPath:(NSString *)appPath;

// False while Homebrew is replacing the link, too.
@property (readonly) BOOL isCurrent;

// The app Homebrew's link leads to, or nil if that is still this one.
@property (readonly) NSURL *otherVersion;

// Calls the block on the current run loop whenever Homebrew changes its links.
- (void)watchWithBlock:(void (^)(void))block;

@end
