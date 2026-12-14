//
// GrowingUniAppPlugin.h
// GrowingAnalytics
//
//  Created by YoloMao on 2024/12/2.
//  Copyright (C) 2024 Beijing Yishu Technology Co., Ltd.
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

#import <Foundation/Foundation.h>
#import "GrowingModuleProtocol.h"

NS_ASSUME_NONNULL_BEGIN

@interface GrowingUniAppPlugin : NSObject <GrowingModuleProtocol>

+ (instancetype)sharedInstance;

- (void)configureWithPermissions:(NSDictionary<NSString *, NSNumber *> *_Nullable)permissions;
- (void)onUniMPEvent:(NSString *)appId event:(NSString *)event data:(id _Nullable)data;

// 保留向后兼容
- (void)trackPageEvent:(NSString *)pageName attributes:(NSDictionary<NSString *, NSString *> *_Nullable)attributes;

@end

NS_ASSUME_NONNULL_END
