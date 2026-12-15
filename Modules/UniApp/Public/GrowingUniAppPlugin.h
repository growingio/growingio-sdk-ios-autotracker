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

/// 配置允许通过 UniMP 桥接上报数据的小程序白名单与权限（默认拒绝所有未配置的 appId）。
/// @param permissions 映射表，key 为 UniMP 小程序 appId，value 为权限开关：
///   - 未配置：默认拒绝，直接丢弃该小程序的所有桥接消息；
///   - @(NO)：仅允许上报 PAGE / CUSTOM / VIEW_CLICK / VIEW_CHANGE 事件，拒绝修改原生登录身份及上报 LOGIN_USER_ATTRIBUTES；
///   - @(YES)：允许上报全部事件并允许执行 setNativeUserId / setNativeUserIdAndUserKey / clearNativeUserId 身份操作。
///   传入 nil 或空字典会清空当前白名单（拒绝所有小程序）。
- (void)configureWithPermissions:(NSDictionary<NSString *, NSNumber *> *_Nullable)permissions;

/// 接收来自 DCUniMPSDK 的小程序事件回调。
/// 宿主需在 DCUniMPSDKEngineDelegate 的 `-onUniMPEventReceive:event:data:callback:` 中转发调用此方法。
/// @param appId 宿主回调提供的可信小程序 appId（用于白名单校验及非用户属性事件的 domain 覆写）。
/// @param event 桥接事件名，仅处理 `"__gio_unimp_bridge__"`，其余事件会被静默忽略。
/// @param data 桥接消息载荷（支持 NSDictionary 或 JSON NSString）。
- (void)onUniMPEvent:(NSString *)appId event:(NSString *)event data:(id _Nullable)data;

/// 历史兼容接口：手动上报 UniApp 页面事件（不走 UniMP 白名单校验）。
/// 新接入 UniMP 小程序请改用 `configureWithPermissions:` 与 `onUniMPEvent:event:data:`。
- (void)trackPageEvent:(NSString *)pageName attributes:(NSDictionary<NSString *, NSString *> *_Nullable)attributes;

@end

NS_ASSUME_NONNULL_END
