//
//  GrowingUniAppPlugin.m
//  GrowingAnalytics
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

#import "Modules/UniApp/Public/GrowingUniAppPlugin.h"
#import "GrowingTrackerCore/Event/Autotrack/GrowingAutotrackEventType.h"
#import "GrowingTrackerCore/Event/Autotrack/GrowingPageEvent.h"
#import "GrowingTrackerCore/Event/GrowingEventManager.h"
#import "GrowingTrackerCore/Event/GrowingLoginUserAttributesEvent.h"
#import "GrowingTrackerCore/Event/GrowingTrackEventType.h"
#import "GrowingTrackerCore/Helpers/Foundation/NSString+GrowingHelper.h"
#import "GrowingTrackerCore/Manager/GrowingConfigurationManager.h"
#import "GrowingTrackerCore/Manager/GrowingSession.h"
#import "GrowingTrackerCore/Public/GrowingAttributesBuilder.h"
#import "GrowingTrackerCore/Public/GrowingTrackConfiguration.h"
#import "GrowingTrackerCore/Thirdparty/Logger/GrowingLogMacros.h"
#import "GrowingTrackerCore/Thirdparty/Logger/GrowingLogger.h"
#import "GrowingTrackerCore/Thread/GrowingDispatchManager.h"
#import "GrowingTrackerCore/Utils/GrowingArgumentChecker.h"
#import "GrowingTrackerCore/Utils/GrowingInternalMacros.h"
#import "Modules/UniApp/Events/GrowingUniAppCustomEvent.h"
#import "Modules/UniApp/Events/GrowingUniAppPageEvent.h"
#import "Modules/UniApp/Events/GrowingUniAppViewElementEvent.h"

GrowingMod(GrowingUniAppPlugin)

static NSString *const kGrowingUniMPBridgeEventName = @"__gio_unimp_bridge__";
static NSString *const kGrowingUniMPMessageTypeKey = @"messageType";
static NSString *const kGrowingUniMPMessageDataKey = @"data";

static NSString *const kGrowingUniMPMessageTypeDispatchEvent = @"dispatchEvent";
static NSString *const kGrowingUniMPMessageTypeSetNativeUserId = @"setNativeUserId";
static NSString *const kGrowingUniMPMessageTypeSetNativeUserIdAndUserKey = @"setNativeUserIdAndUserKey";
static NSString *const kGrowingUniMPMessageTypeClearNativeUserId = @"clearNativeUserId";

static NSUInteger const kGrowingUniMPMaxSnapshotDepth = 8;

@interface GrowingUniAppPlugin ()

@property (nonatomic, copy) NSDictionary<NSString *, NSNumber *> *permissions;

@end

@implementation GrowingUniAppPlugin {
    GROWING_LOCK_DECLARE(_permissionsLock);
}

#pragma mark - GrowingModuleProtocol

- (void)growingModInit:(GrowingContext *)context {
}

+ (BOOL)singleton {
    return YES;
}

+ (instancetype)sharedInstance {
    static id plugin = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        plugin = [[GrowingUniAppPlugin alloc] init];
    });
    return plugin;
}

- (instancetype)init {
    if (self = [super init]) {
        GROWING_LOCK_INIT(_permissionsLock);
        _permissions = @{};
    }
    return self;
}

#pragma mark - UniMP Bridge Public API

- (void)configureWithPermissions:(NSDictionary<NSString *, NSNumber *> *_Nullable)permissions {
    // 在锁外完成白名单清洗与不可变拷贝，仅保留非空字符串 key 和布尔化的 NSNumber 权限值
    NSDictionary<NSString *, NSNumber *> *sanitized = @{};
    if ([permissions isKindOfClass:[NSDictionary class]] && permissions.count > 0) {
        NSMutableDictionary<NSString *, NSNumber *> *copy = [NSMutableDictionary dictionaryWithCapacity:permissions.count];
        for (id key in permissions) {
            id obj = permissions[key];
            if ([key isKindOfClass:[NSString class]] && ((NSString *)key).length > 0 &&
                [obj isKindOfClass:[NSNumber class]]) {
                copy[[(NSString *)key copy]] = @(((NSNumber *)obj).boolValue);
            }
        }
        sanitized = [copy copy];
    }

    GROWING_LOCK(_permissionsLock);
    self.permissions = sanitized;
    GROWING_UNLOCK(_permissionsLock);
}

- (void)onUniMPEvent:(NSString *)appId event:(NSString *)event data:(id _Nullable)data {
    // 1. 校验桥接事件名、appId 与顶层载荷类型（仅接受 NSString 或 NSDictionary）
    if (![event isKindOfClass:[NSString class]] || ![event isEqualToString:kGrowingUniMPBridgeEventName]) {
        return;
    }
    if (![appId isKindOfClass:[NSString class]] || appId.length == 0) {
        return;
    }
    if (!data || (![data isKindOfClass:[NSString class]] && ![data isKindOfClass:[NSDictionary class]])) {
        return;
    }

    // 2. 加锁读取白名单权限；未配置的 appId 直接丢弃
    NSString *trustedAppId = [appId copy];
    NSNumber *permission = nil;
    GROWING_LOCK(_permissionsLock);
    permission = self.permissions[trustedAppId];
    GROWING_UNLOCK(_permissionsLock);

    if (!permission) {
        GIOLogDebug(@"UniMP appId %@ is not in whitelist, event dropped", trustedAppId);
        return;
    }

    // 3. 在调用线程深拷贝载荷为不可变快照，再异步投递到 Growing 线程处理
    BOOL allowIdentityWrite = permission.boolValue;
    id payloadSnapshot = [self snapshotPayload:data depth:0];
    if (!payloadSnapshot) {
        return;
    }

    [GrowingDispatchManager dispatchInGrowingThread:^{
        [self handlePayloadInGrowingThread:payloadSnapshot
                                     appId:trustedAppId
                        allowIdentityWrite:allowIdentityWrite];
    }];
}

#pragma mark - Direct Page Event

- (void)trackPageEvent:(NSString *)pageName attributes:(NSDictionary<NSString *, NSString *> *_Nullable)attributes {
    if (!pageName || ![pageName isKindOfClass:[NSString class]] || pageName.length == 0) {
        return;
    }
    GrowingPageBuilder *builder = GrowingPageEvent.builder.setPath(pageName);
    if (attributes) {
        builder = builder.setAttributes(attributes);
    }
    [self trackAutotrackEventWithBuilder:builder];
}

- (void)trackAutotrackEventWithBuilder:(GrowingBaseBuilder *)builder {
    [GrowingDispatchManager dispatchInGrowingThread:^{
        GrowingSession *session = [GrowingSession currentSession];
        if (!session || session.state != GrowingSessionStateActive) {
            return;
        }
        GrowingBaseBuilder *b = builder.setScene(GrowingEventSceneUniApp);
        [[GrowingEventManager sharedInstance] postEventBuilder:b];
    }];
}

#pragma mark - Bridge Handling (Growing Thread)

- (void)handlePayloadInGrowingThread:(id)payload
                               appId:(NSString *)appId
                  allowIdentityWrite:(BOOL)allowIdentityWrite {
    GrowingTrackConfiguration *trackConfiguration = GrowingConfigurationManager.sharedInstance.trackConfiguration;
    if (!trackConfiguration) {
        GIOLogDebug(@"UniMP message dropped because SDK is uninitialized");
        return;
    }
    GrowingSession *session = [GrowingSession currentSession];
    if (!session) {
        GIOLogDebug(@"UniMP message dropped because SDK session is uninitialized");
        return;
    }

    NSDictionary *envelope = [self dictionaryFromObject:payload];
    if (!envelope) {
        return;
    }

    NSString *messageType = [self nonEmptyStringFromObject:envelope[kGrowingUniMPMessageTypeKey]];
    if (messageType.length == 0) {
        return;
    }

    // 按消息类型分发：事件上报在 handleDispatchEventData 中检查 dataCollectionEnabled；
    // 身份操作仅受 allowIdentityWrite 权限控制，不受停采开关阻塞
    id messageData = envelope[kGrowingUniMPMessageDataKey];

    if ([messageType isEqualToString:kGrowingUniMPMessageTypeDispatchEvent]) {
        [self handleDispatchEventData:messageData appId:appId allowIdentityWrite:allowIdentityWrite];
    } else if ([messageType isEqualToString:kGrowingUniMPMessageTypeSetNativeUserId]) {
        if (!allowIdentityWrite) {
            GIOLogDebug(@"UniMP appId %@ has no identity write permission for setNativeUserId", appId);
            return;
        }
        NSString *userId = [self nonEmptyStringFromObject:messageData];
        if (userId.length == 0) {
            return;
        }
        [session setLoginUserId:userId userKey:nil];
    } else if ([messageType isEqualToString:kGrowingUniMPMessageTypeSetNativeUserIdAndUserKey]) {
        if (!allowIdentityWrite) {
            GIOLogDebug(@"UniMP appId %@ has no identity write permission for setNativeUserIdAndUserKey", appId);
            return;
        }
        NSDictionary *identityDict = [self dictionaryFromObject:messageData];
        if (!identityDict) {
            return;
        }
        NSString *userId = [self nonEmptyStringFromObject:identityDict[@"userId"]];
        if (userId.length == 0) {
            return;
        }
        // userKey 缺省或为空串时传 nil，通知 session 清除原有 userKey
        NSString *userKey = [self nonEmptyStringFromObject:identityDict[@"userKey"]];
        [session setLoginUserId:userId userKey:userKey];
    } else if ([messageType isEqualToString:kGrowingUniMPMessageTypeClearNativeUserId]) {
        if (!allowIdentityWrite) {
            GIOLogDebug(@"UniMP appId %@ has no identity write permission for clearNativeUserId", appId);
            return;
        }
        [session setLoginUserId:nil userKey:nil];
    }
}

- (void)handleDispatchEventData:(id)messageData
                          appId:(NSString *)appId
             allowIdentityWrite:(BOOL)allowIdentityWrite {
    GrowingTrackConfiguration *trackConfiguration = GrowingConfigurationManager.sharedInstance.trackConfiguration;
    if (!trackConfiguration || !trackConfiguration.dataCollectionEnabled) {
        GIOLogDebug(@"UniMP event dropped because dataCollectionEnabled is NO");
        return;
    }

    // 不校验 session 活跃态，避免系统权限弹窗或下拉通知栏等 Inactive 状态下丢弃小程序事件。
    NSDictionary *eventDict = [self dictionaryFromObject:messageData];
    if (!eventDict) {
        return;
    }

    NSString *eventType = [self nonEmptyStringFromObject:eventDict[@"eventType"]];
    if (eventType.length == 0) {
        return;
    }

    GrowingBaseBuilder *builder = nil;

    if ([eventType isEqualToString:GrowingEventTypePage]) {
        builder = [self pageBuilderFromDict:eventDict];
    } else if ([eventType isEqualToString:GrowingEventTypeCustom]) {
        builder = [self customBuilderFromDict:eventDict];
    } else if ([eventType isEqualToString:GrowingEventTypeViewClick]) {
        builder = [self viewElementBuilderFromDict:eventDict eventType:GrowingEventTypeViewClick];
    } else if ([eventType isEqualToString:GrowingEventTypeViewChange]) {
        builder = [self viewElementBuilderFromDict:eventDict eventType:GrowingEventTypeViewChange];
    } else if ([eventType isEqualToString:GrowingEventTypeLoginUserAttributes]) {
        if (!allowIdentityWrite) {
            GIOLogDebug(@"UniMP appId %@ has no identity write permission for LOGIN_USER_ATTRIBUTES", appId);
            return;
        }
        builder = [self loginUserAttributesBuilderFromDict:eventDict];
    }

    if (!builder) {
        return;
    }

    long long timestamp = [self parseTimestampFromDict:eventDict];
    if (timestamp > 0) {
        builder = builder.setTimestamp(timestamp);
    }

    // 所有 UniMP 事件统一以宿主回调提供的可信 appId 覆写 domain，并标记为 UniApp 场景。
    builder = builder.setDomain(appId);
    builder = builder.setScene(GrowingEventSceneUniApp);
    [[GrowingEventManager sharedInstance] postEventBuilder:builder];
}

#pragma mark - Event Builders

- (nullable GrowingBaseBuilder *)pageBuilderFromDict:(NSDictionary *)dict {
    NSString *path = [self nonEmptyStringFromObject:dict[@"path"]];
    if (path.length == 0) {
        return nil;
    }

    GrowingUniAppPageBuilder *builder = GrowingUniAppPageEvent.builder.setPath(path);

    NSString *query = [self nonEmptyStringFromObject:dict[@"query"]];
    if (query.length > 0) {
        builder = builder.setQuery(query);
    }

    NSString *title = [self nonEmptyStringFromObject:dict[@"title"]];
    if (title.length > 0) {
        builder = builder.setTitle(title);
    }

    NSString *referralPage = [self nonEmptyStringFromObject:dict[@"referralPage"]];
    if (referralPage.length > 0) {
        builder = builder.setReferralPage(referralPage);
    }

    NSString *protocolType = [self nonEmptyStringFromObject:dict[@"protocolType"]];
    builder = builder.setProtocolType(protocolType.length > 0 ? protocolType : @"unimp");

    NSDictionary<NSString *, NSString *> *attributes = [self safeAttributesFromObject:dict[@"attributes"]];
    if (attributes.count > 0) {
        builder = builder.setAttributes(attributes);
    }

    return builder;
}

- (nullable GrowingBaseBuilder *)customBuilderFromDict:(NSDictionary *)dict {
    NSString *eventName = [self nonEmptyStringFromObject:dict[@"eventName"]];
    if (!eventName || [GrowingArgumentChecker isIllegalEventName:eventName]) {
        return nil;
    }

    GrowingUniAppCustomBuilder *builder = GrowingUniAppCustomEvent.builder.setEventName(eventName);

    NSString *path = [self nonEmptyStringFromObject:dict[@"path"]];
    if (path.length > 0) {
        builder = builder.setPath(path);
    }

    NSString *referralPage = [self nonEmptyStringFromObject:dict[@"referralPage"]];
    if (referralPage.length > 0) {
        builder = builder.setReferralPage(referralPage);
    }

    NSString *query = [self nonEmptyStringFromObject:dict[@"query"]];
    if (query.length > 0) {
        builder = builder.setQuery(query);
    }

    NSDictionary<NSString *, NSString *> *attributes = [self safeAttributesFromObject:dict[@"attributes"]];
    if (attributes.count > 0) {
        builder = builder.setAttributes(attributes);
    }

    return builder;
}

- (nullable GrowingBaseBuilder *)viewElementBuilderFromDict:(NSDictionary *)dict eventType:(NSString *)eventType {
    NSString *path = [self nonEmptyStringFromObject:dict[@"path"]];
    NSString *xpath = [self nonEmptyStringFromObject:dict[@"xpath"]];
    if (path.length == 0 || xpath.length == 0) {
        return nil;
    }

    GrowingUniAppViewElementBuilder *builder =
        GrowingUniAppViewElementEvent.builder.setEventType(eventType).setPath(path).setXpath(xpath);

    NSString *query = [self nonEmptyStringFromObject:dict[@"query"]];
    if (query.length > 0) {
        builder = builder.setQuery(query);
    }

    NSString *textValue = [self safeTextFromObject:dict[@"textValue"]];
    if (textValue.length > 0) {
        builder = builder.setTextValue(textValue);
    }

    NSString *xcontent = [self nonEmptyStringFromObject:dict[@"xcontent"]];
    if (xcontent.length > 0) {
        builder = builder.setXcontent(xcontent);
    }

    // index（正整数）与 hyperlink 仅属于点击事件（VIEW_CLICK）
    if ([eventType isEqualToString:GrowingEventTypeViewClick]) {
        int index = [self parseIndexFromDict:dict];
        if (index > 0) {
            builder = builder.setIndex(index);
        }

        NSString *hyperlink = [self nonEmptyStringFromObject:dict[@"hyperlink"]];
        if (hyperlink.length > 0) {
            builder = builder.setHyperlink(hyperlink);
        }
    }

    NSDictionary<NSString *, NSString *> *attributes = [self safeAttributesFromObject:dict[@"attributes"]];
    if (attributes.count > 0) {
        builder = builder.setAttributes(attributes);
    }

    return builder;
}

- (nullable GrowingBaseBuilder *)loginUserAttributesBuilderFromDict:(NSDictionary *)dict {
    NSDictionary<NSString *, NSString *> *attributes = [self safeAttributesFromObject:dict[@"attributes"]];
    if (attributes.count == 0) {
        return nil;
    }
    return GrowingLoginUserAttributesEvent.builder.setAttributes(attributes);
}

#pragma mark - Parsing Helpers

/// 递归深拷贝载荷为不可变基础对象（最大深度 kGrowingUniMPMaxSnapshotDepth），确保跨线程安全。
- (nullable id)snapshotPayload:(id)value depth:(NSUInteger)depth {
    if (!value || depth > kGrowingUniMPMaxSnapshotDepth) {
        return nil;
    }
    if ([value isKindOfClass:[NSString class]]) {
        return [(NSString *)value copy];
    }
    if ([value isKindOfClass:[NSNumber class]]) {
        return value;
    }
    if ([value isKindOfClass:[NSDictionary class]]) {
        NSDictionary *dict = (NSDictionary *)value;
        NSMutableDictionary *copy = [NSMutableDictionary dictionaryWithCapacity:dict.count];
        for (id key in dict) {
            if ([key isKindOfClass:[NSString class]]) {
                id copiedObj = [self snapshotPayload:dict[key] depth:depth + 1];
                if (copiedObj) {
                    copy[[(NSString *)key copy]] = copiedObj;
                }
            }
        }
        return [copy copy];
    }
    if ([value isKindOfClass:[NSArray class]]) {
        NSArray *array = (NSArray *)value;
        NSMutableArray *copy = [NSMutableArray arrayWithCapacity:array.count];
        for (id item in array) {
            id copiedItem = [self snapshotPayload:item depth:depth + 1];
            if (copiedItem) {
                [copy addObject:copiedItem];
            }
        }
        return [copy copy];
    }
    return nil;
}

- (nullable NSDictionary *)dictionaryFromObject:(id)obj {
    if ([obj isKindOfClass:[NSDictionary class]]) {
        return (NSDictionary *)obj;
    }
    if ([obj isKindOfClass:[NSString class]]) {
        NSString *str = (NSString *)obj;
        if (str.length == 0) {
            return nil;
        }
        return [str growingHelper_dictionaryObject];
    }
    return nil;
}

- (nullable NSString *)nonEmptyStringFromObject:(id)obj {
    if ([obj isKindOfClass:[NSString class]]) {
        NSString *str = (NSString *)obj;
        return str.length > 0 ? str : nil;
    }
    return nil;
}

- (nullable NSString *)safeTextFromObject:(id)obj {
    if ([obj isKindOfClass:[NSString class]]) {
        NSString *str = (NSString *)obj;
        return str.length > 0 ? str : nil;
    }
    if ([self isNumericNumber:obj]) {
        return [(NSNumber *)obj stringValue];
    }
    return nil;
}

/// 判断是否为数值型 NSNumber，排除 CFBoolean（YES/NO）避免误当作时间戳或下标。
- (BOOL)isNumericNumber:(id)obj {
    if (![obj isKindOfClass:[NSNumber class]]) {
        return NO;
    }
    return CFGetTypeID((__bridge CFTypeRef)obj) != CFBooleanGetTypeID();
}

- (long long)parseTimestampFromDict:(NSDictionary *)dict {
    id obj = dict[@"timestamp"];
    if ([self isNumericNumber:obj]) {
        long long ts = [(NSNumber *)obj longLongValue];
        return ts > 0 ? ts : 0;
    }
    if ([obj isKindOfClass:[NSString class]]) {
        long long ts = [(NSString *)obj longLongValue];
        return ts > 0 ? ts : 0;
    }
    return 0;
}

- (int)parseIndexFromDict:(NSDictionary *)dict {
    id obj = dict[@"index"];
    if ([self isNumericNumber:obj]) {
        int index = [(NSNumber *)obj intValue];
        return index > 0 ? index : -1;
    }
    if ([obj isKindOfClass:[NSString class]]) {
        int index = [(NSString *)obj intValue];
        return index > 0 ? index : -1;
    }
    return -1;
}

/// 提取合法自定义属性并统一转为字符串：布尔值格式化为 "true"/"false"，数值转字符串，忽略空值与嵌套对象。
- (nullable NSDictionary<NSString *, NSString *> *)safeAttributesFromObject:(id)obj {
    if (![obj isKindOfClass:[NSDictionary class]]) {
        return nil;
    }
    NSDictionary *dict = (NSDictionary *)obj;
    if (dict.count == 0) {
        return nil;
    }
    NSMutableDictionary<NSString *, NSString *> *safeAttributes = [NSMutableDictionary dictionaryWithCapacity:dict.count];
    for (id key in dict) {
        if (![key isKindOfClass:[NSString class]]) {
            continue;
        }
        id value = dict[key];
        if ([value isKindOfClass:[NSString class]]) {
            safeAttributes[(NSString *)key] = (NSString *)value;
        } else if ([value isKindOfClass:[NSNumber class]]) {
            if (CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) {
                safeAttributes[(NSString *)key] = ((NSNumber *)value).boolValue ? @"true" : @"false";
            } else {
                safeAttributes[(NSString *)key] = [(NSNumber *)value stringValue];
            }
        }
    }
    return safeAttributes.count > 0 ? [safeAttributes copy] : nil;
}

@end
