//
//  GrowingForceLogin.h
//  GrowingAnalytics
//
//  Copyright (C) 2026 Beijing Yishu Technology Co., Ltd.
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

NS_ASSUME_NONNULL_BEGIN

/// 强制登录：开启后每次启动需 identify 才上传事件。
/// identify 前的事件使用自动生成的设备 ID 入库，并带待确认标志（数据库 forceLoginPending 列）。
/// 首次有效 identify 将访问用户 ID 写入带标志的事件并清除标志，写入完成后再上传。
/// identify 线程安全，可在任意线程同步切换状态；事件确认落盘与补发在 Growing 线程执行。
@interface GrowingForceLogin : NSObject

+ (void)setup;
/// 与 Web SDK 校验规则一致：非空即有效，不去除首尾空白，超过 1000 字符截断；每次启动仅首次有效调用生效
+ (BOOL)identify:(NSString *)deviceId;
/// 本次启动通过 identify 接受的访问用户 ID，尚未接受时为 nil
+ (nullable NSString *)identifiedDeviceId;
/// 未开启 forceLogin，或本次启动已 identify 时为 YES
+ (BOOL)canSend;
/// 当前构建的事件是否等待 identify 确认 deviceId（即 !canSend）
+ (BOOL)isPending;
/// 当前有效设备 ID：已持久化的访问用户 ID，否则为自动生成的设备 ID
+ (NSString *)deviceIdWithGeneratedDeviceId:(NSString *)generatedDeviceId;
/// 原子获取构建事件使用的设备 ID 与待确认标志：待确认时为自动生成的设备 ID（*forceLoginPending =
/// YES），否则为当前有效设备 ID（*forceLoginPending = NO）
+ (NSString *)eventDeviceIdWithGeneratedDeviceId:(NSString *)generatedDeviceId
                               forceLoginPending:(nullable BOOL *)forceLoginPending;

@end

NS_ASSUME_NONNULL_END
