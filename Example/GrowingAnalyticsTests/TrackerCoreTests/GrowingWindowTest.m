//
//  GrowingWindowTest.m
//  GrowingAnalytics
//
//  Created by sheng on 2021/12/20.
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

#import "GrowingTrackerCore/GrowingWindow.h"
#import "GrowingTrackerCore/Helpers/UIKit/UIApplication+GrowingHelper.h"

static NSSet<UIScene *> *GrowingWindowTestScenes;
static UISceneActivationState GrowingWindowTestActivationState;

@interface UIApplication (GrowingWindowTest)

- (UIWindow *)growingWindowTest_nilKeyWindow;
- (NSSet<UIScene *> *)growingWindowTest_scenes;

@end

@implementation UIApplication (GrowingWindowTest)

- (UIWindow *)growingWindowTest_nilKeyWindow {
    return nil;
}

- (NSSet<UIScene *> *)growingWindowTest_scenes {
    return GrowingWindowTestScenes;
}

@end

@interface UIWindowScene (GrowingWindowTest)

- (UISceneActivationState)growingWindowTest_activationState;

@end

@implementation UIWindowScene (GrowingWindowTest)

- (UISceneActivationState)growingWindowTest_activationState {
    return GrowingWindowTestActivationState;
}

@end

static void GrowingWindowTestExchangeMethods(Class cls, SEL original, SEL replacement) {
    method_exchangeImplementations(class_getInstanceMethod(cls, original), class_getInstanceMethod(cls, replacement));
}

@interface GrowingWindowTest : XCTestCase

@end

@implementation GrowingWindowTest

- (void)setUp {
    // Put setup code here. This method is called before the invocation of each test method in the class.
}

- (void)tearDown {
    // Put teardown code here. This method is called after the invocation of each test method in the class.
}

- (void)testGrowingWindowViewController {
    GrowingWindow *window = [[GrowingWindow alloc] initWithFrame:CGRectMake(0,
                                                                            0,
                                                                            [UIScreen mainScreen].bounds.size.width,
                                                                            [UIScreen mainScreen].bounds.size.height)];
    XCTAssertTrue(window.rootViewController.shouldAutorotate);
    XCTAssertEqual(window.rootViewController.supportedInterfaceOrientations, UIInterfaceOrientationMaskAll);
    XCTAssertEqual(window.rootViewController.preferredInterfaceOrientationForPresentation,
                   [[UIApplication sharedApplication] growingHelper_interfaceOrientation]);
}

- (void)testGrowingWindow {
    GrowingWindow *window = [[GrowingWindow alloc] initWithFrame:CGRectMake(0,
                                                                            0,
                                                                            [UIScreen mainScreen].bounds.size.width,
                                                                            [UIScreen mainScreen].bounds.size.height)];

    XCTAssertTrue([window.rootViewController isKindOfClass:NSClassFromString(@"GrowingWindowViewController")]);
    [window setHidden:YES];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    Class cls = NSClassFromString(@"GrowingWindowContentView");
    id sharedInstance = [cls performSelector:NSSelectorFromString(@"sharedInstance")];
    NSMutableArray *array = [sharedInstance performSelector:NSSelectorFromString(@"childWindowView")];
    for (UIView *obj in array) {
        XCTAssertTrue(obj == window);
    }
    XCTAssertNoThrow([sharedInstance hitTest:CGPointMake(0, 0) withEvent:nil]);

    GrowingWindowView *windowView = [[GrowingWindowView alloc] init];
    windowView.growingViewLevel = 2;
    XCTAssertEqual(windowView.growingViewLevel, 2);

    XCTAssertNoThrow([window hitTest:CGPointMake(0, 0) withEvent:nil]);
#pragma clang diagnostic pop
}

- (void)testInterfaceOrientationWithoutWindowScene {
    if (@available(iOS 13.0, *)) {
        UIApplication *application = UIApplication.sharedApplication;
        SEL keyWindowSelector = NSSelectorFromString(@"growingul_keyWindow");
        GrowingWindowTestExchangeMethods(UIApplication.class, keyWindowSelector, @selector(growingWindowTest_nilKeyWindow));
        GrowingWindowTestExchangeMethods(UIApplication.class, @selector(connectedScenes), @selector(growingWindowTest_scenes));
        @try {
            GrowingWindowTestScenes = [NSSet set];
            XCTAssertEqual(application.growingHelper_interfaceOrientation, UIInterfaceOrientationUnknown);

            GrowingWindowTestScenes = [NSSet setWithObject:(UIScene *)[NSObject new]];
            XCTAssertEqual(application.growingHelper_interfaceOrientation, UIInterfaceOrientationUnknown);
        } @finally {
            GrowingWindowTestExchangeMethods(UIApplication.class, @selector(connectedScenes), @selector(growingWindowTest_scenes));
            GrowingWindowTestExchangeMethods(UIApplication.class, keyWindowSelector, @selector(growingWindowTest_nilKeyWindow));
            GrowingWindowTestScenes = nil;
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
        SEL keyWindowSelector = NSSelectorFromString(@"growingul_keyWindow");
        GrowingWindowTestExchangeMethods(UIApplication.class, keyWindowSelector, @selector(growingWindowTest_nilKeyWindow));
        GrowingWindowTestExchangeMethods(UIApplication.class, @selector(connectedScenes), @selector(growingWindowTest_scenes));
        @try {
            GrowingWindowTestScenes = [NSSet setWithObject:windowScene];
            GrowingWindowTestExchangeMethods(UIWindowScene.class,
                                             @selector(activationState),
                                             @selector(growingWindowTest_activationState));
            @try {
                NSArray<NSNumber *> *states = @[
                    @(UISceneActivationStateBackground),
                    @(UISceneActivationStateForegroundInactive),
                    @(UISceneActivationStateForegroundActive)
                ];
                for (NSNumber *state in states) {
                    GrowingWindowTestActivationState = state.integerValue;
                    XCTAssertEqual(application.growingHelper_interfaceOrientation, expectedOrientation);
                }
            } @finally {
                GrowingWindowTestExchangeMethods(UIWindowScene.class,
                                                 @selector(activationState),
                                                 @selector(growingWindowTest_activationState));
            }
        } @finally {
            GrowingWindowTestExchangeMethods(UIApplication.class, @selector(connectedScenes), @selector(growingWindowTest_scenes));
            GrowingWindowTestExchangeMethods(UIApplication.class, keyWindowSelector, @selector(growingWindowTest_nilKeyWindow));
            GrowingWindowTestScenes = nil;
        }
    }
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
