#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <sys/utsname.h>
#import "Layout.h"

extern void MSHookMessageEx(Class cls, SEL sel, IMP replacement, IMP *original);

static BOOL springBoard;
static Class statusWindow, legacyStatusWindow, apertureWindow, secureAperture;
static void (*layoutOriginal)(UIWindow *, SEL);
static UIEdgeInsets (*insetsOriginal)(UIWindow *, SEL, BOOL);

static BOOL isStatusWindow(UIWindow *window) {
    return [window isKindOfClass:statusWindow] || [window isKindOfClass:legacyStatusWindow];
}

static BOOL isIslandWindow(UIWindow *window) {
    return [window isKindOfClass:apertureWindow] || [window isKindOfClass:secureAperture];
}

static CGFloat shiftForScene(UIWindowScene *scene) {
    if (!scene || scene.screen != UIScreen.mainScreen ||
        UIInterfaceOrientationIsLandscape(scene.interfaceOrientation)) return 0;
    CGSize size = scene.coordinateSpace.bounds.size;
    // A status-only scene can be as short as the status bar itself.
    if (size.height < 150) size = scene.screen.bounds.size;
    return notchShift(size.width, size.height);
}

@interface ANMaskWindow : UIWindow
@end

@implementation ANMaskWindow
- (BOOL)canBecomeKeyWindow { return NO; }
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event { return nil; }
@end

static ANMaskWindow *mask;

static void updateMask(UIWindowScene *scene, CGFloat shift) {
    if (shift == 0) {
        mask.hidden = YES;
        return;
    }
    if (mask.windowScene != scene) {
        mask.hidden = YES;
        mask = [[ANMaskWindow alloc] initWithWindowScene:scene];
        mask.userInteractionEnabled = NO;
        mask.accessibilityElementsHidden = YES;
        mask.backgroundColor = UIColor.blackColor;
        mask.windowLevel = UIWindowLevelStatusBar + 1;
    }
    CGRect frame = CGRectMake(0, 0, scene.coordinateSpace.bounds.size.width, shift);
    if (!CGRectEqualToRect(frame, mask.frame)) mask.frame = frame;
    if (mask.hidden) mask.hidden = NO;
}

static char offsetKey;

static void layoutWindow(UIWindow *window, SEL cmd) {
    layoutOriginal(window, cmd);
    BOOL status = isStatusWindow(window);
    if (!status && !isIslandWindow(window)) return;
    UIWindowScene *scene = window.windowScene;
    if (!scene) return;
    CGFloat shift = shiftForScene(scene);
    if (springBoard && status) updateMask(scene, shift);

    // Keep UIKit's rotation/animation transforms intact. Only undo our own translation.
    CGFloat old = [objc_getAssociatedObject(window, &offsetKey) doubleValue];
    CGAffineTransform current = window.transform;
    CGAffineTransform target = CGAffineTransformMakeTranslation(0, shift);
    if (CGAffineTransformEqualToTransform(current, target)) return;
    if (!CGAffineTransformIsIdentity(current) &&
        !CGAffineTransformEqualToTransform(current, CGAffineTransformMakeTranslation(0, old))) {
        return;
    }
    objc_setAssociatedObject(window, &offsetKey, @(shift), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    window.transform = target;
}

static UIEdgeInsets sceneInsets(UIWindow *window, SEL cmd, BOOL includesStatus) {
    UIEdgeInsets insets = insetsOriginal(window, cmd, includesStatus);
    if (includesStatus && window.windowLevel == UIWindowLevelNormal &&
        !isStatusWindow(window) && !isIslandWindow(window)) {
        insets.top = contentTop(insets.top, shiftForScene(window.windowScene));
    }
    return insets;
}

__attribute__((constructor))
static void installAntiNotch(void) {
    @autoreleasepool {
        struct utsname device;
        if (uname(&device) != 0 || (strcmp(device.machine, "iPhone11,4") &&
                                    strcmp(device.machine, "iPhone11,6"))) return;
        NSBundle *bundle = NSBundle.mainBundle;
        springBoard = [bundle.bundleIdentifier isEqualToString:@"com.apple.springboard"];
        if (!springBoard && ![bundle.bundlePath.pathExtension isEqualToString:@"app"]) return;
        statusWindow = NSClassFromString(@"SBStatusBarWindow");
        legacyStatusWindow = NSClassFromString(@"UIStatusBarWindow");
        apertureWindow = NSClassFromString(@"SBSystemApertureWindow");
        secureAperture = NSClassFromString(@"SBUISystemApertureSecureWindow");
        if (springBoard && (!statusWindow || !apertureWindow)) {
            NSLog(@"[AntiNotch] SpringBoard window classes unavailable");
            return;
        }
        MSHookMessageEx(UIWindow.class, @selector(layoutSubviews),
                        (IMP)layoutWindow, (IMP *)&layoutOriginal);
        SEL selector = NSSelectorFromString(@"_sceneSafeAreaInsetsIncludingStatusBar:");
        if ([UIWindow instancesRespondToSelector:selector]) {
            MSHookMessageEx(UIWindow.class, selector, (IMP)sceneInsets, (IMP *)&insetsOriginal);
        }
    }
}
