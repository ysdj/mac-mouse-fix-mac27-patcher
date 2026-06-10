#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

typedef enum {
    kMFAxisNone,
    kMFAxisHorizontal,
    kMFAxisVertical,
} MFAxis;

typedef NSString *MFStringConstant;
typedef CGPoint Vector;

typedef enum {
    kMFModifiedInputActivationStateNone,
    kMFModifiedInputActivationStateInitialized,
    kMFModifiedInputActivationStateInUse,
} MFModifiedInputActivationState;

typedef struct {
    CFMachPortRef eventTap;
    int64_t usageThreshold;
    NSDictionary *effectDict;
    bool naturalDirection;
    MFStringConstant type;
    id outputPlugin;
    MFModifiedInputActivationState activationState;
    CFTimeInterval initTime;
    bool isSuspended;
    CGPoint origin;
    Vector originOffset;
    CGPoint usageOrigin;
    MFAxis usageAxis;
    bool firstCallback;
    dispatch_queue_t queue;
} ModifiedDragState;

typedef int32_t CGSSymbolicHotKey;

enum {
    kCGSHotKeyExposeAllWindows = 32,
    kCGSHotKeyExposeApplicationWindows = 33,
    kCGSHotKeySpaceLeft = 79,
    kCGSHotKeySpaceRight = 81,
};

typedef void (*InitIMP)(id, SEL, ModifiedDragState *);
typedef void (*VoidIMP)(id, SEL);
typedef void (*MouseIMP)(id, SEL, double, double, CGEventRef);
typedef void (*DeactivationIMP)(id, SEL, BOOL);
typedef void (*PostHotKeyIMP)(id, SEL, CGSSymbolicHotKey);
typedef void (*FreezeIMP)(id, SEL, CGPoint);

static InitIMP originalInitializeWithDragState = NULL;
static VoidIMP originalHandleBecameInUse = NULL;
static MouseIMP originalHandleMouseInput = NULL;
static DeactivationIMP originalHandleDeactivation = NULL;

static ModifiedDragState *dragState = NULL;

static double accumulatedDelta = 0.0;
static double smoothedVelocity = 0.0;
static CFTimeInterval lastInputTime = 0.0;
static CGSSymbolicHotKey lastVerticalSHK = -1;
static CFTimeInterval lastVerticalPostTime = 0.0;
static CFTimeInterval lastHorizontalPostTime = 0.0;

static double thresholdHorizontal = 220.0;
static double thresholdVertical = 150.0;
static const double flickMinDistance = 50.0;
static const double flickMinVelocity = 600.0;
static const double flickMaxIdleTime = 0.08;
static const double verticalCooldown = 0.4;
static const double horizontalCooldown = 0.35;

static BOOL useFallback(void) {
    if (@available(macOS 26.0, *)) return YES;
    return NO;
}

static NSString *configPath(void) {
    return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/com.nuebling.mac-mouse-fix/config.plist"];
}

static void loadThresholds(void) {
    NSDictionary *config = [NSDictionary dictionaryWithContentsOfFile:configPath()];
    NSDictionary *other = [config[@"Other"] isKindOfClass:NSDictionary.class] ? config[@"Other"] : nil;
    NSNumber *h = [other[@"threeFingerSwipeSHKThresholdHorizontal"] isKindOfClass:NSNumber.class] ? other[@"threeFingerSwipeSHKThresholdHorizontal"] : nil;
    NSNumber *v = [other[@"threeFingerSwipeSHKThresholdVertical"] isKindOfClass:NSNumber.class] ? other[@"threeFingerSwipeSHKThresholdVertical"] : nil;
    thresholdHorizontal = h.doubleValue > 0.0 ? h.doubleValue : 220.0;
    thresholdVertical = v.doubleValue > 0.0 ? v.doubleValue : 150.0;
}

static BOOL shouldFreezePointer(void) {
    NSDictionary *config = [NSDictionary dictionaryWithContentsOfFile:configPath()];
    NSDictionary *general = [config[@"General"] isKindOfClass:NSDictionary.class] ? config[@"General"] : nil;
    NSNumber *lockPointer = [general[@"lockPointerDuringDrag"] isKindOfClass:NSNumber.class] ? general[@"lockPointerDuringDrag"] : nil;
    return lockPointer.boolValue;
}

static void postSymbolicHotKey(CGSSymbolicHotKey hotKey) {
    Class cls = objc_getClass("SymbolicHotKeys");
    Method method = cls ? class_getClassMethod(cls, @selector(post:)) : NULL;
    if (!method) {
        NSLog(@"[MMF27Patch] Could not find +[SymbolicHotKeys post:]");
        return;
    }
    ((PostHotKeyIMP)method_getImplementation(method))(cls, @selector(post:), hotKey);
}

static void freezePointerAtPosition(CGPoint point) {
    Class cls = objc_getClass("PointerFreeze");
    Method method = cls ? class_getClassMethod(cls, @selector(freezePointerAtPosition:)) : NULL;
    if (!method) return;
    ((FreezeIMP)method_getImplementation(method))(cls, @selector(freezePointerAtPosition:), point);
}

static void unfreezePointer(void) {
    Class cls = objc_getClass("PointerFreeze");
    Method method = cls ? class_getClassMethod(cls, @selector(unfreeze)) : NULL;
    if (!method) return;
    ((VoidIMP)method_getImplementation(method))(cls, @selector(unfreeze));
}

static BOOL exposeOverlayIsOpen(void) {
    NSArray *windows = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID));
    for (NSDictionary *window in windows) {
        if (![window[(__bridge NSString *)kCGWindowOwnerName] isEqualToString:@"WindowManager"]) continue;
        int layer = [window[(__bridge NSString *)kCGWindowLayer] intValue];
        if (1 <= layer && layer <= 19) return YES;
    }
    return NO;
}

static BOOL triggerVerticalSHK(BOOL draggedUp, CFTimeInterval now) {
    if (!exposeOverlayIsOpen()) {
        CGSSymbolicHotKey hotKey = draggedUp ? kCGSHotKeyExposeAllWindows : kCGSHotKeyExposeApplicationWindows;
        postSymbolicHotKey(hotKey);
        lastVerticalSHK = hotKey;
        lastVerticalPostTime = now;
        return YES;
    }

    CGSSymbolicHotKey opener = lastVerticalSHK;
    if (opener == (CGSSymbolicHotKey)-1) {
        opener = draggedUp ? kCGSHotKeyExposeApplicationWindows : kCGSHotKeyExposeAllWindows;
    }
    BOOL closes = (opener == kCGSHotKeyExposeAllWindows) ? !draggedUp : draggedUp;
    if (!closes) return NO;

    postSymbolicHotKey(opener);
    lastVerticalSHK = -1;
    lastVerticalPostTime = now;
    return YES;
}

static void patchedInitializeWithDragState(id self, SEL _cmd, ModifiedDragState *state) {
    dragState = state;
    if (originalInitializeWithDragState) originalInitializeWithDragState(self, _cmd, state);
}

static void patchedHandleBecameInUse(id self, SEL _cmd) {
    if (!useFallback()) {
        if (originalHandleBecameInUse) originalHandleBecameInUse(self, _cmd);
        return;
    }

    accumulatedDelta = 0.0;
    smoothedVelocity = 0.0;
    lastInputTime = CACurrentMediaTime();
    lastHorizontalPostTime = 0.0;
    loadThresholds();

    if (dragState && shouldFreezePointer()) {
        freezePointerAtPosition(dragState->usageOrigin);
    }
}

static void patchedHandleMouseInput(id self, SEL _cmd, double deltaX, double deltaY, CGEventRef event) {
    if (!useFallback()) {
        if (originalHandleMouseInput) originalHandleMouseInput(self, _cmd, deltaX, deltaY, event);
        return;
    }
    if (!dragState) return;

    CFTimeInterval now = CACurrentMediaTime();
    CFTimeInterval dt = now - lastInputTime;
    lastInputTime = now;

    double axisDelta = dragState->usageAxis == kMFAxisHorizontal ? deltaX : deltaY;
    if (dt > 0.0 && dt < 0.5) {
        smoothedVelocity = 0.7 * smoothedVelocity + 0.3 * (axisDelta / dt);
    }

    if (dragState->usageAxis == kMFAxisHorizontal) {
        if ((now - lastHorizontalPostTime) < horizontalCooldown) {
            accumulatedDelta = 0.0;
        } else {
            accumulatedDelta += deltaX;
            if (fabs(accumulatedDelta) >= thresholdHorizontal) {
                postSymbolicHotKey(accumulatedDelta > 0.0 ? kCGSHotKeySpaceLeft : kCGSHotKeySpaceRight);
                accumulatedDelta = 0.0;
                lastHorizontalPostTime = now;
            }
        }
    } else if (dragState->usageAxis == kMFAxisVertical) {
        accumulatedDelta += deltaY;
        if ((now - lastVerticalPostTime) >= verticalCooldown && fabs(accumulatedDelta) >= thresholdVertical) {
            triggerVerticalSHK(accumulatedDelta < 0.0, now);
            accumulatedDelta = 0.0;
        }
    }
}

static void patchedHandleDeactivation(id self, SEL _cmd, BOOL cancel) {
    if (!useFallback()) {
        if (originalHandleDeactivation) originalHandleDeactivation(self, _cmd, cancel);
        return;
    }
    if (!dragState) return;

    CFTimeInterval now = CACurrentMediaTime();
    BOOL stillMoving = (now - lastInputTime) <= flickMaxIdleTime;
    if (!cancel
        && stillMoving
        && fabs(accumulatedDelta) >= flickMinDistance
        && fabs(smoothedVelocity) >= flickMinVelocity
        && (smoothedVelocity > 0.0) == (accumulatedDelta > 0.0)) {

        if (dragState->usageAxis == kMFAxisHorizontal) {
            if ((now - lastHorizontalPostTime) >= horizontalCooldown) {
                postSymbolicHotKey(accumulatedDelta > 0.0 ? kCGSHotKeySpaceLeft : kCGSHotKeySpaceRight);
                lastHorizontalPostTime = now;
            }
        } else if (dragState->usageAxis == kMFAxisVertical) {
            if ((now - lastVerticalPostTime) >= verticalCooldown) {
                triggerVerticalSHK(accumulatedDelta < 0.0, now);
            }
        }
    }

    accumulatedDelta = 0.0;
    if (shouldFreezePointer()) {
        unfreezePointer();
    }
}

static BOOL replaceClassMethod(Class cls, SEL selector, IMP replacement, IMP *original) {
    Method method = class_getClassMethod(cls, selector);
    if (!method) return NO;
    *original = method_getImplementation(method);
    method_setImplementation(method, replacement);
    return YES;
}

static void installPatch(void);

static void retryInstallPatch(int attemptsLeft) {
    if (attemptsLeft <= 0) {
        NSLog(@"[MMF27Patch] Could not install patch: target class did not appear");
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        installPatch();
        if (!originalHandleMouseInput) retryInstallPatch(attemptsLeft - 1);
    });
}

static void installPatch(void) {
    static BOOL attempted = NO;
    if (attempted && originalHandleMouseInput) return;
    attempted = YES;

    Class cls = objc_getClass("ModifiedDragOutputThreeFingerSwipe");
    if (!cls) {
        attempted = NO;
        retryInstallPatch(20);
        return;
    }

    BOOL ok = YES;
    ok &= replaceClassMethod(cls, @selector(initializeWithDragState:), (IMP)patchedInitializeWithDragState, (IMP *)&originalInitializeWithDragState);
    ok &= replaceClassMethod(cls, @selector(handleBecameInUse), (IMP)patchedHandleBecameInUse, (IMP *)&originalHandleBecameInUse);
    ok &= replaceClassMethod(cls, @selector(handleMouseInputWhileInUseWithDeltaX:deltaY:event:), (IMP)patchedHandleMouseInput, (IMP *)&originalHandleMouseInput);
    ok &= replaceClassMethod(cls, @selector(handleDeactivationWhileInUseWithCancel:), (IMP)patchedHandleDeactivation, (IMP *)&originalHandleDeactivation);

    NSLog(@"[MMF27Patch] macOS 26+ three-finger-swipe fallback %@", ok ? @"installed" : @"partially installed");
}

__attribute__((constructor))
static void MMF27PatchLoad(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        installPatch();
    });
}
