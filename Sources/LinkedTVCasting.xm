#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <string.h>

// Verified against the decrypted YouTube 21.07.4 executable.
@interface MDXPlaybackRouteButtonController : NSObject
- (void)didPressButton:(id)button;
- (id)activeRouteButton;
- (void)presentAvailableScreensFromButton:(id)button;
@end

%group UYTLinkedTVCasting21074
%hook MDXPlaybackRouteButtonController

- (void)didPressButton:(id)button {
    if ([[NSUserDefaults standardUserDefaults] boolForKey:@"fixCasting_enabled"]) {
        // performPlaybackRouteButtonAction deliberately calls didPressButton:nil.
        // Resolve its anchor using YouTube's own visible-button lookup.
        id anchor = button ?: [self activeRouteButton];
        if (!anchor) {
            %orig;
            return;
        }
        // Open the existing picker with its original sender/anchor. Its native
        // implementation retains device selection and connected-session UI.
        // This bypasses only the permission/discovery gate on the button path;
        // it does not grant network access or change saved pairing data.
        [self presentAvailableScreensFromButton:anchor];
        return;
    }
    %orig;
}

%end
%end

static BOOL UYTMatchesCastMethod(Class cls, SEL selector, const char *encoding) {
    Method method = class_getInstanceMethod(cls, selector);
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    return actual && strcmp(actual, encoding) == 0;
}

%ctor {
    @autoreleasepool {
        NSString *version = [[NSBundle mainBundle]
            objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
        Class cls = objc_getClass("MDXPlaybackRouteButtonController");
        // Leave other versions, absent classes and changed signatures alone.
        if ([version isEqualToString:@"21.07.4"] && cls &&
            UYTMatchesCastMethod(cls, @selector(didPressButton:), "v24@0:8@16") &&
            UYTMatchesCastMethod(cls, @selector(activeRouteButton), "@16@0:8") &&
            UYTMatchesCastMethod(cls, @selector(presentAvailableScreensFromButton:),
                                 "v24@0:8@16")) {
            %init(UYTLinkedTVCasting21074);
        }
    }
}
