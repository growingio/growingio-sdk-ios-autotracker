//
//  GrowingUIKitHelpersTest.m
//  GrowingAnalytics
//
//  Created by YoloMao on 2022/1/19.
//  Copyright (C) 2021 Beijing Yishu Technology Co., Ltd.
//
//  Licensed under the Apache License, Version 2.0 (the "License");
//  you may not use this file except in compliance with the License.
//  You may obtain a copy of the License at
//
//      http://www.apache.org/licenses/LICENSE-2.0
//
//  Unless required by applicable law or agreed to in writing, software
//  distributed under the License is distributed on an "AS IS" BASIS,
//  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
//  See the License for the specific language governing permissions and
//  limitations under the License.

#import <XCTest/XCTest.h>
#import <objc/runtime.h>

#import "GrowingTrackerCore/Helpers/GrowingHelpers.h"
#import "InvocationHelper.h"

static NSSet<UIScene *> *GrowingOrientationTestScenes;
static UISceneActivationState GrowingOrientationTestActivationState;

@interface UIApplication (GrowingOrientationTest)

- (UIWindow *)growingOrientationTest_nilKeyWindow;
- (NSSet<UIScene *> *)growingOrientationTest_scenes;

@end

@implementation UIApplication (GrowingOrientationTest)

- (UIWindow *)growingOrientationTest_nilKeyWindow {
    return nil;
}

- (NSSet<UIScene *> *)growingOrientationTest_scenes {
    return GrowingOrientationTestScenes;
}

@end

@interface UIWindowScene (GrowingOrientationTest)

- (UISceneActivationState)growingOrientationTest_activationState;

@end

@implementation UIWindowScene (GrowingOrientationTest)

- (UISceneActivationState)growingOrientationTest_activationState {
    return GrowingOrientationTestActivationState;
}

@end

static void GrowingOrientationTestExchangeMethods(Class cls, SEL original, SEL replacement) {
    method_exchangeImplementations(class_getInstanceMethod(cls, original), class_getInstanceMethod(cls, replacement));
}

@interface GrowingUIKitHelpersTest : XCTestCase

@end

@implementation GrowingUIKitHelpersTest

- (void)setUp {
    // Put setup code here. This method is called before the invocation of each test method in the class.
}

- (void)tearDown {
    // Put teardown code here. This method is called after the invocation of each test method in the class.
}

- (void)testUIApplicationHelper {
    UIApplication *application = UIApplication.sharedApplication;
    [application growingHelper_allWindowsWithoutGrowingWindow];
}

- (void)testImageHelper {
    UIImage *image = [UIImage new];
    [image growingHelper_JPEG:0.8];
}

- (void)testUIViewHelper {
    UIView *view = [[UIView alloc] init];
    [view growingHelper_viewController];
}

- (void)testInterfaceOrientationWithoutWindowScene {
    if (@available(iOS 13.0, *)) {
        UIApplication *application = UIApplication.sharedApplication;
        [self swapApplicationSceneAccessors];
        @try {
            GrowingOrientationTestScenes = [NSSet set];
            XCTAssertEqual(application.growingHelper_interfaceOrientation, UIInterfaceOrientationUnknown);

            GrowingOrientationTestScenes = [NSSet setWithObject:(UIScene *)[NSObject new]];
            XCTAssertEqual(application.growingHelper_interfaceOrientation, UIInterfaceOrientationUnknown);
        } @finally {
            [self swapApplicationSceneAccessors];
            GrowingOrientationTestScenes = nil;
        }
    }
}

- (void)testInterfaceOrientationWindowSceneFallback {
    if (@available(iOS 13.0, *)) {
        UIApplication *application = UIApplication.sharedApplication;
        UIWindowScene *windowScene = nil;
        for (UIScene *scene in application.connectedScenes) {
            if ([scene isKindOfClass:UIWindowScene.class]) {
                windowScene = (UIWindowScene *)scene;
                break;
            }
        }
        if (!windowScene) {
            XCTSkip(@"No window scene is available");
        }

        UIInterfaceOrientation expectedOrientation = [self orientationForScene:windowScene];
        [self swapApplicationSceneAccessors];
        @try {
            GrowingOrientationTestScenes = [NSSet setWithObject:windowScene];
            GrowingOrientationTestExchangeMethods(UIWindowScene.class,
                                                  @selector(activationState),
                                                  @selector(growingOrientationTest_activationState));
            @try {
                NSArray<NSNumber *> *states = @[
                    @(UISceneActivationStateBackground),
                    @(UISceneActivationStateForegroundInactive),
                    @(UISceneActivationStateForegroundActive)
                ];
                for (NSNumber *state in states) {
                    GrowingOrientationTestActivationState = state.integerValue;
                    XCTAssertEqual(application.growingHelper_interfaceOrientation, expectedOrientation);
                }
            } @finally {
                GrowingOrientationTestExchangeMethods(UIWindowScene.class,
                                                      @selector(activationState),
                                                      @selector(growingOrientationTest_activationState));
            }
        } @finally {
            [self swapApplicationSceneAccessors];
            GrowingOrientationTestScenes = nil;
        }
    }
}

- (void)swapApplicationSceneAccessors {
    GrowingOrientationTestExchangeMethods(UIApplication.class,
                                          NSSelectorFromString(@"growingul_keyWindow"),
                                          @selector(growingOrientationTest_nilKeyWindow));
    GrowingOrientationTestExchangeMethods(UIApplication.class,
                                          @selector(connectedScenes),
                                          @selector(growingOrientationTest_scenes));
}

- (UIInterfaceOrientation)orientationForScene:(UIWindowScene *)scene {
    if (@available(iOS 16.0, *)) {
        return scene.effectiveGeometry.interfaceOrientation;
    }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    return scene.interfaceOrientation;
#pragma clang diagnostic pop
}

@end
