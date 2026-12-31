#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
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

@interface UIView (AntiNotchSpringBoard)
- (UIView *)fakeStatusBar;
- (UIView *)statusBar;
- (NSString *)iconLocation;
@end

static char offsetKey, coverMaskKey, coverBarKey;
static NSArray<NSString *> *barNames;

static BOOL isBar(UIView *view) {
    if (objc_getAssociatedObject(view, &coverBarKey)) return YES;
    for (NSString *name in barNames) {
        if ([view isKindOfClass:NSClassFromString(name)]) return YES;
    }
    return NO;
}

static void alignBar(UIView *bar) {
    UIWindow *window = bar.window;
    if (!window.windowScene || isIslandWindow(window)) return;
    // The wrapper and the actual status view can both receive layout callbacks.
    for (UIView *v = bar.superview; v && v != window; v = v.superview) {
        if (isBar(v)) bar = v;
    }
    CGFloat shift = shiftForScene(window.windowScene);
    CGAffineTransform t = bar.transform;
    CGFloat previous = [objc_getAssociatedObject(bar, &offsetKey) doubleValue];
    if (t.b != 0 || t.c != 0 || t.d != 1 || (t.ty != 0 && t.ty != previous)) return;
    CGRect rect = [bar convertRect:bar.bounds toCoordinateSpace:window.windowScene.coordinateSpace];
    if (rect.size.width < 250 || rect.size.height < 15 || rect.size.height > 100) return;
    CGFloat correction = statusCorrection(CGRectGetMidY(rect) - t.ty, shift);
    if (correction > 0) {
        // A 44/59 pt wrapper otherwise crops the translated foreground.
        for (UIView *v = bar.superview; v && v != window; v = v.superview) {
            if (v.bounds.size.height <= 100 && v.clipsToBounds) v.clipsToBounds = NO;
        }
    }
    if (fabs(t.ty - correction) < 0.01) return;
    objc_setAssociatedObject(bar, &offsetKey, @(correction), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    t.ty = correction;
    bar.transform = t;
}

static void layoutCover(UIView *cover) {
    if (!cover.window) return;
    CGFloat shift = shiftForScene(cover.window.windowScene);
    UIView *strip = objc_getAssociatedObject(cover, &coverMaskKey);
    if (shift > 0 && !strip) {
        strip = [[UIView alloc] init];
        strip.backgroundColor = UIColor.blackColor;
        strip.userInteractionEnabled = NO;
        strip.accessibilityElementsHidden = YES;
        strip.layer.zPosition = 10000;
        objc_setAssociatedObject(cover, &coverMaskKey, strip, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [cover addSubview:strip];
    }
    strip.hidden = shift == 0;
    strip.frame = CGRectMake(0, 0, cover.bounds.size.width, shift);
    if ([cover respondsToSelector:@selector(fakeStatusBar)]) {
        UIView *bar = cover.fakeStatusBar;
        if (bar) {
            objc_setAssociatedObject(bar, &coverBarKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            alignBar(bar);
        }
    }
}

static void afterLayout(NSString *name, void (*apply)(UIView *)) {
    Class cls = NSClassFromString(name);
    if (!cls || ![cls isSubclassOfClass:UIView.class]) return;
    static char installed;
    if (objc_getAssociatedObject(cls, &installed)) return;
    objc_setAssociatedObject(cls, &installed, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __block IMP original = NULL;
    IMP handler = imp_implementationWithBlock(^(UIView *view) {
        ((void (*)(UIView *, SEL))original)(view, @selector(layoutSubviews));
        apply(view);
    });
    MSHookMessageEx(cls, @selector(layoutSubviews), handler, &original);
}

static void installBarLayouts(void) {
    for (NSString *name in barNames) afterLayout(name, alignBar);
    if (springBoard) afterLayout(@"CSCoverSheetView", layoutCover);
}

static UIEdgeInsets (*gridOriginal)(UIView *, SEL, UIInterfaceOrientation);
static UIEdgeInsets gridInsets(UIView *list, SEL cmd, UIInterfaceOrientation orientation) {
    UIEdgeInsets result = gridOriginal(list, cmd, orientation);
    if (orientation == UIInterfaceOrientationPortrait &&
        [list respondsToSelector:@selector(iconLocation)] &&
        [list.iconLocation isEqualToString:@"SBIconLocationRoot"]) {
        CGSize size = UIScreen.mainScreen.bounds.size;
        result.top = contentTop(result.top, notchShift(size.width, size.height));
    }
    return result;
}

static void layoutWindow(UIWindow *window, SEL cmd) {
    layoutOriginal(window, cmd);
    BOOL status = isStatusWindow(window);
    if (!status && !isIslandWindow(window)) return;
    UIWindowScene *scene = window.windowScene;
    if (!scene) return;
    CGFloat shift = shiftForScene(scene);
    if (status) {
        if (springBoard) updateMask(scene, shift);
        if ([window respondsToSelector:@selector(statusBar)]) {
            UIView *bar = window.statusBar;
            if ([bar isKindOfClass:UIView.class]) alignBar(bar);
        }
        return;
    }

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
        barNames = @[@"STUIStatusBar_Wrapper", @"STUIStatusBar", @"UIStatusBar_Modern", @"_UIStatusBar"];
        installBarLayouts();
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidFinishLaunchingNotification
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                installBarLayouts();
            }];
        if (springBoard) {
            Class list = NSClassFromString(@"SBIconListView");
            SEL grid = NSSelectorFromString(@"layoutInsetsForOrientation:");
            if ([list instancesRespondToSelector:grid]) {
                MSHookMessageEx(list, grid, (IMP)gridInsets, (IMP *)&gridOriginal);
            }
        }
        MSHookMessageEx(UIWindow.class, @selector(layoutSubviews),
                        (IMP)layoutWindow, (IMP *)&layoutOriginal);
        SEL selector = NSSelectorFromString(@"_sceneSafeAreaInsetsIncludingStatusBar:");
        if ([UIWindow instancesRespondToSelector:selector]) {
            MSHookMessageEx(UIWindow.class, selector, (IMP)sceneInsets, (IMP *)&insetsOriginal);
        }
    }
}
