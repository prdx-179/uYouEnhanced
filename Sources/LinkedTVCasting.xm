#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include <string.h>
#include <atomic>

// Verified in 21.07.4: status 1 means authorized. This changes YouTube's
// interpretation of its multicast probe; iOS still enforces network access.
typedef void (^UYTLocalNetworkCompletion)(NSInteger status);
static std::atomic_bool UYTCastPermissionPathUsed(false);
static BOOL UYTLinkedCastEnabled(void) {
    BOOL enabled = [NSUserDefaults.standardUserDefaults boolForKey:@"fixCasting_enabled"];
    if (enabled) UYTCastPermissionPathUsed.store(true);
    return enabled;
}

// Transient local diagnostic on a Cast tap; contains no account/pairing data.
static void UYTShowCastDiagnostic(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        static BOOL shown;
        if (shown) return;
        UIWindow *window = nil;
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (scene.activationState != UISceneActivationStateForegroundActive ||
                ![scene isKindOfClass:UIWindowScene.class]) continue;
            for (UIWindow *candidate in ((UIWindowScene *)scene).windows)
                if (candidate.isKeyWindow) { window = candidate; break; }
            if (window) break;
        }
        if (!window) return;
        UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(
            12, window.safeAreaInsets.top + 8, MAX(1, window.bounds.size.width - 24), 52)];
        label.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        label.text = UYTCastPermissionPathUsed.load() ? @"Linked-TV casting fix active"
                                                    : @"Linked-TV fix loaded; check pending";
        label.textAlignment = NSTextAlignmentCenter;
        label.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        label.textColor = UIColor.whiteColor;
        label.backgroundColor = [UIColor colorWithWhite:0.1 alpha:0.95];
        label.numberOfLines = 2;
        label.userInteractionEnabled = NO;
        [window addSubview:label];
        shown = UYTCastPermissionPathUsed.load();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC),
                       dispatch_get_main_queue(), ^{ [label removeFromSuperview]; });
    });
}

%group UYTLinkedTVPermission21074
%hook MDXLocalNetworkPermissions
- (BOOL)isAuthorized { return UYTLinkedCastEnabled() ? YES : %orig; }
- (NSInteger)lastKnownPermissionsStatus { return UYTLinkedCastEnabled() ? 1 : %orig; }
- (BOOL)localNetworkPermissionCheckRequired { return UYTLinkedCastEnabled() ? NO : %orig; }

// Preserve the status callback contract on every probe/polling entry point.
// YouTube's own no-check path calls the completion synchronously with status 1.
- (void)verifyAccessWithCompletion:(UYTLocalNetworkCompletion)completion {
    if (!UYTLinkedCastEnabled()) { %orig; return; }
    if (completion) completion(1);
}
- (void)verifyAccessWithCompletionInternal:(UYTLocalNetworkCompletion)completion {
    if (!UYTLinkedCastEnabled()) { %orig; return; }
    if (completion) completion(1);
}
- (void)verifyAccessFromPollingWithCompletionInternal:(UYTLocalNetworkCompletion)completion {
    if (!UYTLinkedCastEnabled()) { %orig; return; }
    if (completion) completion(1);
}
- (void)pollToVerifyAccessWithCompletionInternal:(UYTLocalNetworkCompletion)completion {
    if (!UYTLinkedCastEnabled()) { %orig; return; }
    if (completion) completion(1);
}
%end
%hook MDXLocalStorage
// Mask stale denial in memory. Do not write preferences or saved pairing data.
- (NSInteger)localNetworkPermissionsStatus { return UYTLinkedCastEnabled() ? 1 : %orig; }
%end
%hook MDXPlaybackRouteButtonController
- (void)didPressButton:(id)button {
    // Keep YouTube's native button, discovery, picker and active-session behavior.
    %orig;
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"fixCasting_enabled"])
        UYTShowCastDiagnostic();
}
%end
%end

static BOOL UYTMatchesCastMethod(Class cls, const char *name, const char *encoding) {
    Method method = cls ? class_getInstanceMethod(cls, sel_registerName(name)) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    return actual && strcmp(actual, encoding) == 0;
}
%ctor {
    @autoreleasepool {
        // Physical version, independent of in-app version spoofing.
        NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:
            [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"Info.plist"]];
        if (![info[@"CFBundleShortVersionString"] isEqualToString:@"21.07.4"]) return;
        Class permissions = objc_getClass("MDXLocalNetworkPermissions");
        const char *callbacks[] = {
            "verifyAccessWithCompletion:", "verifyAccessWithCompletionInternal:",
            "verifyAccessFromPollingWithCompletionInternal:",
            "pollToVerifyAccessWithCompletionInternal:"
        };
        BOOL valid = UYTMatchesCastMethod(permissions, "isAuthorized", "B16@0:8") &&
            UYTMatchesCastMethod(permissions, "lastKnownPermissionsStatus", "q16@0:8") &&
            UYTMatchesCastMethod(permissions, "localNetworkPermissionCheckRequired", "B16@0:8");
        for (unsigned i = 0; i < sizeof(callbacks) / sizeof(callbacks[0]); ++i)
            valid = valid && UYTMatchesCastMethod(permissions, callbacks[i], "v24@0:8@?16");
        valid = valid && UYTMatchesCastMethod(objc_getClass("MDXLocalStorage"),
            "localNetworkPermissionsStatus", "q16@0:8") &&
            UYTMatchesCastMethod(objc_getClass("MDXPlaybackRouteButtonController"),
            "didPressButton:", "v24@0:8@16");
        if (valid) {
            %init(UYTLinkedTVPermission21074);
            NSLog(@"[LinkedTVCasting] 21.07.4 permission adapter installed");
        } else {
            NSLog(@"[LinkedTVCasting] Not installed: method signature mismatch");
        }
    }
}
