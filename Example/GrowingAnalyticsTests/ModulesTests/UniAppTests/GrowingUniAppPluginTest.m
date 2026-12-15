//
//  GrowingUniAppPluginTest.m
//  GrowingAnalyticsTests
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

#import <XCTest/XCTest.h>
#import "GrowingAutotracker.h"
#import "GrowingTrackerCore/Event/Autotrack/GrowingAutotrackEventType.h"
#import "GrowingTrackerCore/Event/Autotrack/GrowingPageEvent.h"
#import "GrowingTrackerCore/Event/GrowingCustomEvent.h"
#import "GrowingTrackerCore/Event/GrowingLoginUserAttributesEvent.h"
#import "GrowingTrackerCore/Event/GrowingTrackEventType.h"
#import "GrowingTrackerCore/Event/Tools/GrowingPersistenceDataProvider.h"
#import "GrowingTrackerCore/Helpers/GrowingHelpers.h"
#import "GrowingTrackerCore/Manager/GrowingConfigurationManager.h"
#import "GrowingTrackerCore/Manager/GrowingSession.h"
#import "GrowingTrackerCore/Public/GrowingTrackConfiguration.h"
#import "GrowingTrackerCore/Thread/GrowingDispatchManager.h"
#import "GrowingTrackerCore/Utils/GrowingDeviceInfo.h"
#import "MockEventQueue.h"
#import "Modules/UniApp/Public/GrowingUniAppPlugin.h"
#import "Services/JSON/GrowingEventJSONPersistence.h"
#import "Services/Protobuf/GrowingEventProtobufPersistence.h"
#import "Services/Protobuf/Proto/GrowingEvent.pbobjc.h"

static NSString *const kTestBridgeEvent = @"__gio_unimp_bridge__";
static NSString *const kTestAppId = @"__UNI__834057E";
static NSString *const kTestOtherAppId = @"__UNI__OTHER01";

@interface GrowingUniAppPluginTest : XCTestCase

@property (nonatomic, strong) GrowingTrackConfiguration *savedConfiguration;

@end

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wnonnull"

@implementation GrowingUniAppPluginTest

+ (void)setUp {
    [super setUp];

    if (![GrowingAutotracker isInitializedSuccessfully]) {
        GrowingAutotrackConfiguration *configuration =
            [GrowingAutotrackConfiguration configurationWithAccountId:@"test"];
        configuration.dataSourceId = @"test";
        configuration.idMappingEnabled = YES;
        configuration.urlScheme = @"growing.xctest";
        [GrowingAutotracker startWithConfiguration:configuration launchOptions:nil];
    }
}

- (void)setUp {
    [super setUp];

    self.savedConfiguration = GrowingConfigurationManager.sharedInstance.trackConfiguration;

    GrowingTrackConfiguration *config = [GrowingTrackConfiguration configurationWithAccountId:@"test"];
    config.dataSourceId = @"test";
    config.dataCollectionEnabled = YES;
    config.idMappingEnabled = YES;
    config.urlScheme = @"growing.xctest";
    GrowingConfigurationManager.sharedInstance.trackConfiguration = config;

    [GrowingDispatchManager
        dispatchInGrowingThread:^{
            [[GrowingSession currentSession] setLoginUserId:nil userKey:nil];
        }
                  waitUntilDone:YES];

    [[GrowingUniAppPlugin sharedInstance] configureWithPermissions:nil];
    [MockEventQueue.sharedQueue cleanQueue];
    [self drainGrowingThread];
}

- (void)tearDown {
    [[GrowingUniAppPlugin sharedInstance] configureWithPermissions:nil];
    if (self.savedConfiguration) {
        GrowingConfigurationManager.sharedInstance.trackConfiguration = self.savedConfiguration;
    }
    [GrowingDispatchManager
        dispatchInGrowingThread:^{
            [[GrowingSession currentSession] setLoginUserId:nil userKey:nil];
        }
                  waitUntilDone:YES];
    [MockEventQueue.sharedQueue cleanQueue];
    [self drainGrowingThread];

    [super tearDown];
}

#pragma mark - Helpers

- (void)drainGrowingThread {
    [GrowingDispatchManager
        dispatchInGrowingThread:^{
        }
                  waitUntilDone:YES];
}

- (NSString *)envelopeStringWithType:(NSString *)messageType data:(id)data {
    NSMutableDictionary *envelope = [NSMutableDictionary dictionary];
    if (messageType) {
        envelope[@"messageType"] = messageType;
    }
    if (data) {
        envelope[@"data"] = data;
    }
    return [envelope growingHelper_jsonString];
}

- (NSString *)dispatchEventEnvelopeWithEventDict:(NSDictionary *)eventDict {
    NSString *eventJson = [eventDict growingHelper_jsonString];
    return [self envelopeStringWithType:@"dispatchEvent" data:eventJson];
}

#pragma mark - Whitelist & Filtering

- (void)testDefaultWhitelistRejectsAllEvents {
    NSString *payload = [self dispatchEventEnvelopeWithEventDict:@{
        @"eventType": @"PAGE",
        @"timestamp": @1700000000123LL,
        @"path": @"/pages/index/index",
    }];

    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:payload];
    [self drainGrowingThread];

    XCTAssertEqual([MockEventQueue.sharedQueue eventCountFor:GrowingEventTypePage], 0);
}

- (void)testConfigureWithPermissionsCopiesMutableDictionaryAndNilClears {
    NSMutableDictionary<NSString *, NSNumber *> *mutablePermissions =
        [NSMutableDictionary dictionaryWithObject:@YES forKey:kTestAppId];
    [[GrowingUniAppPlugin sharedInstance] configureWithPermissions:mutablePermissions];

    // 外部修改原可变字典不应影响已保存的白名单副本
    mutablePermissions[kTestOtherAppId] = @YES;
    mutablePermissions[kTestAppId] = @NO;

    NSString *pagePayload = [self dispatchEventEnvelopeWithEventDict:@{
        @"eventType": @"PAGE",
        @"timestamp": @1700000000100LL,
        @"path": @"/pages/home/index",
    }];

    // kTestOtherAppId 不在副本中，应被拦截
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestOtherAppId event:kTestBridgeEvent data:pagePayload];
    // kTestAppId 在副本中且仍为 @YES，身份写入应生效
    NSString *userPayload = [self envelopeStringWithType:@"setNativeUserId" data:@"copied-user"];
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:userPayload];
    [self drainGrowingThread];

    XCTAssertEqual([MockEventQueue.sharedQueue eventCountFor:GrowingEventTypePage], 0);
    XCTAssertEqualObjects([GrowingSession currentSession].loginUserId, @"copied-user");

    // 传 nil 清空白名单
    [[GrowingUniAppPlugin sharedInstance] configureWithPermissions:nil];
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:pagePayload];
    [self drainGrowingThread];

    XCTAssertEqual([MockEventQueue.sharedQueue eventCountFor:GrowingEventTypePage], 0);
}

- (void)testNonBridgeEventNameIsSilentlyIgnored {
    [[GrowingUniAppPlugin sharedInstance] configureWithPermissions:@{kTestAppId: @YES}];

    NSString *payload = [self dispatchEventEnvelopeWithEventDict:@{
        @"eventType": @"PAGE",
        @"timestamp": @1700000000100LL,
        @"path": @"/pages/home/index",
    }];

    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:@"custom_host_event" data:payload];
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:@"" data:payload];
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:nil data:payload];
    [self drainGrowingThread];

    XCTAssertEqual([MockEventQueue.sharedQueue eventCountFor:GrowingEventTypePage], 0);
}

#pragma mark - Five Event Types & Domain Override

- (void)testPageEventFieldsDomainOverrideAndScene {
    [[GrowingUniAppPlugin sharedInstance] configureWithPermissions:@{kTestAppId: @NO}];

    long long ts = 1700000001234LL;
    NSString *payload = [self dispatchEventEnvelopeWithEventDict:@{
        @"eventType": @"PAGE",
        @"timestamp": @(ts),
        @"domain": @"spoofed.evil.domain",
        @"path": @"/pages/detail/index",
        @"query": @"id=42&from=home",
        @"title": @"商品详情",
        @"referralPage": @"/pages/list/index",
        @"protocolType": @"unimp",
    }];

    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:payload];
    [self drainGrowingThread];

    NSArray<GrowingBaseEvent *> *events = [MockEventQueue.sharedQueue eventsFor:GrowingEventTypePage];
    XCTAssertEqual(events.count, 1);

    GrowingBaseEvent *event = events.firstObject;
    XCTAssertEqual(event.scene, GrowingEventSceneUniApp);
    XCTAssertEqualObjects(event.domain, kTestAppId);
    XCTAssertEqual(event.timestamp, ts);

    NSDictionary *dict = event.toDictionary;
    XCTAssertEqualObjects(dict[@"eventType"], @"PAGE");
    XCTAssertEqualObjects(dict[@"domain"], kTestAppId);
    XCTAssertEqualObjects(dict[@"timestamp"], @(ts));
    XCTAssertEqualObjects(dict[@"path"], @"/pages/detail/index");
    XCTAssertEqualObjects(dict[@"query"], @"id=42&from=home");
    XCTAssertEqualObjects(dict[@"title"], @"商品详情");
    XCTAssertEqualObjects(dict[@"referralPage"], @"/pages/list/index");
    XCTAssertEqualObjects(dict[@"protocolType"], @"unimp");
    XCTAssertNil(dict[@"pageShowTimestamp"]);
}

- (void)testCustomEventWithPageContextAndWithoutPageContext {
    [[GrowingUniAppPlugin sharedInstance] configureWithPermissions:@{kTestAppId: @NO}];

    long long ts1 = 1700000002000LL;
    NSString *withPagePayload = [self dispatchEventEnvelopeWithEventDict:@{
        @"eventType": @"CUSTOM",
        @"timestamp": @(ts1),
        @"domain": @"spoofed.domain",
        @"eventName": @"add_to_cart",
        @"path": @"/pages/detail/index",
        @"referralPage": @"/pages/list/index",
        @"query": @"sku=100",
        @"attributes": @{@"price": @"99", @"count": @2},
    }];

    // onLaunch 阶段尚无当前页（无 path / query）必须正常入队
    long long ts2 = 1700000002500LL;
    NSString *withoutPagePayload = [self dispatchEventEnvelopeWithEventDict:@{
        @"eventType": @"CUSTOM",
        @"timestamp": @(ts2),
        @"domain": @"spoofed.domain",
        @"eventName": @"unimp_launch",
        @"attributes": @{@"source": @"cold"},
    }];

    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:withPagePayload];
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:withoutPagePayload];
    [self drainGrowingThread];

    NSArray<GrowingBaseEvent *> *events = [MockEventQueue.sharedQueue eventsFor:GrowingEventTypeCustom];
    XCTAssertEqual(events.count, 2);

    GrowingBaseEvent *first = events[0];
    XCTAssertEqual(first.scene, GrowingEventSceneUniApp);
    XCTAssertEqualObjects(first.domain, kTestAppId);
    XCTAssertEqual(first.timestamp, ts1);
    NSDictionary *firstDict = first.toDictionary;
    XCTAssertEqualObjects(firstDict[@"eventName"], @"add_to_cart");
    XCTAssertEqualObjects(firstDict[@"path"], @"/pages/detail/index");
    XCTAssertEqualObjects(firstDict[@"referralPage"], @"/pages/list/index");
    XCTAssertEqualObjects(firstDict[@"query"], @"sku=100");
    XCTAssertEqualObjects(firstDict[@"attributes"][@"price"], @"99");
    XCTAssertEqualObjects(firstDict[@"attributes"][@"count"], @"2");
    XCTAssertNil(firstDict[@"pageShowTimestamp"]);

    GrowingBaseEvent *second = events[1];
    XCTAssertEqual(second.scene, GrowingEventSceneUniApp);
    XCTAssertEqualObjects(second.domain, kTestAppId);
    XCTAssertEqual(second.timestamp, ts2);
    NSDictionary *secondDict = second.toDictionary;
    XCTAssertEqualObjects(secondDict[@"eventName"], @"unimp_launch");
    XCTAssertNil(secondDict[@"path"]);
    XCTAssertNil(secondDict[@"query"]);
    XCTAssertEqualObjects(secondDict[@"attributes"][@"source"], @"cold");
}

- (void)testViewClickAndViewChangeEvents {
    [[GrowingUniAppPlugin sharedInstance] configureWithPermissions:@{kTestAppId: @NO}];

    long long clickTs = 1700000003000LL;
    NSString *clickPayload = [self dispatchEventEnvelopeWithEventDict:@{
        @"eventType": @"VIEW_CLICK",
        @"timestamp": @(clickTs),
        @"domain": @"fake.click.domain",
        @"path": @"/pages/home/index",
        @"query": @"tab=hot",
        @"xpath": @"/view[0]/button[2]",
        @"textValue": @"立即购买",
        @"index": @3,
        @"hyperlink": @"https://example.com/item/3",
    }];

    long long changeTs = 1700000003500LL;
    NSString *changePayload = [self dispatchEventEnvelopeWithEventDict:@{
        @"eventType": @"VIEW_CHANGE",
        @"timestamp": @(changeTs),
        @"domain": @"fake.change.domain",
        @"path": @"/pages/search/index",
        @"query": @"from=bar",
        @"xpath": @"/view[0]/input[0]",
        @"textValue": @"growingio",
    }];

    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:clickPayload];
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:changePayload];
    [self drainGrowingThread];

    NSArray<GrowingBaseEvent *> *clickEvents = [MockEventQueue.sharedQueue eventsFor:GrowingEventTypeViewClick];
    XCTAssertEqual(clickEvents.count, 1);
    GrowingBaseEvent *clickEvent = clickEvents.firstObject;
    XCTAssertEqual(clickEvent.scene, GrowingEventSceneUniApp);
    XCTAssertEqualObjects(clickEvent.domain, kTestAppId);
    XCTAssertEqual(clickEvent.timestamp, clickTs);
    NSDictionary *clickDict = clickEvent.toDictionary;
    XCTAssertEqualObjects(clickDict[@"eventType"], @"VIEW_CLICK");
    XCTAssertEqualObjects(clickDict[@"path"], @"/pages/home/index");
    XCTAssertEqualObjects(clickDict[@"query"], @"tab=hot");
    XCTAssertEqualObjects(clickDict[@"xpath"], @"/view[0]/button[2]");
    XCTAssertEqualObjects(clickDict[@"textValue"], @"立即购买");
    // 跨平台 scene=UniApp 不应像原生那样 index+1
    XCTAssertEqualObjects(clickDict[@"index"], @3);
    XCTAssertEqualObjects(clickDict[@"hyperlink"], @"https://example.com/item/3");
    XCTAssertNil(clickDict[@"pageShowTimestamp"]);

    NSArray<GrowingBaseEvent *> *changeEvents = [MockEventQueue.sharedQueue eventsFor:GrowingEventTypeViewChange];
    XCTAssertEqual(changeEvents.count, 1);
    GrowingBaseEvent *changeEvent = changeEvents.firstObject;
    XCTAssertEqual(changeEvent.scene, GrowingEventSceneUniApp);
    XCTAssertEqualObjects(changeEvent.domain, kTestAppId);
    XCTAssertEqual(changeEvent.timestamp, changeTs);
    NSDictionary *changeDict = changeEvent.toDictionary;
    XCTAssertEqualObjects(changeDict[@"eventType"], @"VIEW_CHANGE");
    XCTAssertEqualObjects(changeDict[@"path"], @"/pages/search/index");
    XCTAssertEqualObjects(changeDict[@"query"], @"from=bar");
    XCTAssertEqualObjects(changeDict[@"xpath"], @"/view[0]/input[0]");
    XCTAssertEqualObjects(changeDict[@"textValue"], @"growingio");
    XCTAssertNil(changeDict[@"pageShowTimestamp"]);
}

#pragma mark - Identity Permissions & Passthrough

- (void)testIdentityWritePermissionDeniedBlocksIdentityOpsAndLoginUserAttributes {
    [[GrowingUniAppPlugin sharedInstance] configureWithPermissions:@{kTestAppId: @NO}];

    // 先由宿主设置身份，确认客体在无权限时无法修改或清空
    [GrowingDispatchManager
        dispatchInGrowingThread:^{
            [[GrowingSession currentSession] setLoginUserId:@"host-user" userKey:@"email"];
        }
                  waitUntilDone:YES];

    NSString *setUidPayload = [self envelopeStringWithType:@"setNativeUserId" data:@"guest-user"];
    NSString *setUidKeyPayload =
        [self envelopeStringWithType:@"setNativeUserIdAndUserKey"
                                data:[@{@"userId": @"guest-user-2", @"userKey": @"phone"} growingHelper_jsonString]];
    NSString *clearUidPayload = [self envelopeStringWithType:@"clearNativeUserId" data:@""];
    NSString *userAttrsPayload = [self dispatchEventEnvelopeWithEventDict:@{
        @"eventType": @"LOGIN_USER_ATTRIBUTES",
        @"timestamp": @1700000004000LL,
        @"attributes": @{@"vip": @"gold"},
    }];
    NSString *pagePayload = [self dispatchEventEnvelopeWithEventDict:@{
        @"eventType": @"PAGE",
        @"timestamp": @1700000004100LL,
        @"path": @"/pages/allowed/index",
    }];

    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:setUidPayload];
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:setUidKeyPayload];
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:clearUidPayload];
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:userAttrsPayload];
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:pagePayload];
    [self drainGrowingThread];

    XCTAssertEqualObjects([GrowingSession currentSession].loginUserId, @"host-user");
    XCTAssertEqualObjects([GrowingSession currentSession].loginUserKey, @"email");
    XCTAssertEqual([MockEventQueue.sharedQueue eventCountFor:GrowingEventTypeLoginUserAttributes], 0);
    // 普通事件不受 allowIdentityWrite == NO 影响
    XCTAssertEqual([MockEventQueue.sharedQueue eventCountFor:GrowingEventTypePage], 1);
}

- (void)testIdentityPassthroughWhenAllowed {
    [[GrowingUniAppPlugin sharedInstance] configureWithPermissions:@{kTestAppId: @YES}];

    // 1. setNativeUserId
    NSString *setUidPayload = [self envelopeStringWithType:@"setNativeUserId" data:@"user-123"];
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:setUidPayload];
    [self drainGrowingThread];
    XCTAssertEqualObjects([GrowingSession currentSession].loginUserId, @"user-123");
    XCTAssertNil([GrowingSession currentSession].loginUserKey);

    // 2. setNativeUserIdAndUserKey (含 userKey)
    NSString *setUidKeyPayload =
        [self envelopeStringWithType:@"setNativeUserIdAndUserKey"
                                data:[@{@"userId": @"user-456", @"userKey": @"phone"} growingHelper_jsonString]];
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:setUidKeyPayload];
    [self drainGrowingThread];
    XCTAssertEqualObjects([GrowingSession currentSession].loginUserId, @"user-456");
    XCTAssertEqualObjects([GrowingSession currentSession].loginUserKey, @"phone");

    // 3. setNativeUserIdAndUserKey (客体缺省 userKey 时传空串 ""，应视为清空/未设置 userKey)
    NSString *emptyKeyPayload =
        [self envelopeStringWithType:@"setNativeUserIdAndUserKey"
                                data:[@{@"userId": @"user-456", @"userKey": @""} growingHelper_jsonString]];
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:emptyKeyPayload];
    [self drainGrowingThread];
    XCTAssertEqualObjects([GrowingSession currentSession].loginUserId, @"user-456");
    XCTAssertNil([GrowingSession currentSession].loginUserKey);

    // 4. LOGIN_USER_ATTRIBUTES 允许写入，保留宿主 bundleID 作为 domain（不被 spoofed.domain 或 appId 覆写）
    long long attrTs = 1700000005000LL;
    NSString *userAttrsPayload = [self dispatchEventEnvelopeWithEventDict:@{
        @"eventType": @"LOGIN_USER_ATTRIBUTES",
        @"timestamp": @(attrTs),
        @"domain": @"spoofed.domain",
        @"attributes": @{@"tier": @"vip", @"level": @5},
    }];
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:userAttrsPayload];
    [self drainGrowingThread];

    NSArray<GrowingBaseEvent *> *attrEvents =
        [MockEventQueue.sharedQueue eventsFor:GrowingEventTypeLoginUserAttributes];
    XCTAssertEqual(attrEvents.count, 1);
    GrowingBaseEvent *attrEvent = attrEvents.firstObject;
    XCTAssertEqual(attrEvent.scene, GrowingEventSceneUniApp);
    XCTAssertEqualObjects(attrEvent.domain, [GrowingDeviceInfo currentDeviceInfo].bundleID);
    XCTAssertEqual(attrEvent.timestamp, attrTs);
    XCTAssertEqualObjects(attrEvent.attributes[@"tier"], @"vip");
    XCTAssertEqualObjects(attrEvent.attributes[@"level"], @"5");

    // 5. clearNativeUserId 清除 userId 与 userKey
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:setUidKeyPayload];
    NSString *clearPayload = [self envelopeStringWithType:@"clearNativeUserId" data:@""];
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:clearPayload];
    [self drainGrowingThread];
    XCTAssertNil([GrowingSession currentSession].loginUserId);
    XCTAssertNil([GrowingSession currentSession].loginUserKey);
}

- (void)testIdMappingDisabledIgnoresUserKey {
    GrowingConfigurationManager.sharedInstance.trackConfiguration.idMappingEnabled = NO;
    [[GrowingUniAppPlugin sharedInstance] configureWithPermissions:@{kTestAppId: @YES}];

    NSString *payload =
        [self envelopeStringWithType:@"setNativeUserIdAndUserKey"
                                data:[@{@"userId": @"user-789", @"userKey": @"phone"} growingHelper_jsonString]];
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:payload];
    [self drainGrowingThread];

    XCTAssertEqualObjects([GrowingSession currentSession].loginUserId, @"user-789");
    XCTAssertNil([GrowingSession currentSession].loginUserKey);
}

#pragma mark - Envelope Compatibility (NSString & NSDictionary)

- (void)testEnvelopeSupportsNSStringAndNSDictionaryCombinations {
    [[GrowingUniAppPlugin sharedInstance] configureWithPermissions:@{kTestAppId: @YES}];

    // 1. 外层 NSDictionary + 内层 NSDictionary
    NSDictionary *dictEnvelopeDictData = @{
        @"messageType": @"dispatchEvent",
        @"data": @{
            @"eventType": @"CUSTOM",
            @"timestamp": @1700000006001LL,
            @"eventName": @"dict_dict_event",
        },
    };
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:dictEnvelopeDictData];

    // 2. 外层 NSDictionary + 内层 JSON NSString
    NSDictionary *dictEnvelopeStringData = @{
        @"messageType": @"dispatchEvent",
        @"data": [@{
            @"eventType": @"CUSTOM",
            @"timestamp": @1700000006002LL,
            @"eventName": @"dict_string_event",
        } growingHelper_jsonString],
    };
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:dictEnvelopeStringData];

    // 3. 外层 JSON NSString + 内层嵌套对象
    NSString *stringEnvelopeNestedObj = [@{
        @"messageType": @"dispatchEvent",
        @"data": @{
            @"eventType": @"CUSTOM",
            @"timestamp": @1700000006003LL,
            @"eventName": @"string_obj_event",
        },
    } growingHelper_jsonString];
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:stringEnvelopeNestedObj];

    // 4. 外层 NSDictionary + 身份操作内层 NSDictionary
    NSDictionary *identityDictPayload = @{
        @"messageType": @"setNativeUserIdAndUserKey",
        @"data": @{@"userId": @"dict-user", @"userKey": @"openid"},
    };
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:identityDictPayload];

    [self drainGrowingThread];

    NSArray<GrowingBaseEvent *> *events = [MockEventQueue.sharedQueue eventsFor:GrowingEventTypeCustom];
    XCTAssertEqual(events.count, 3);
    XCTAssertEqualObjects(((GrowingCustomEvent *)events[0]).eventName, @"dict_dict_event");
    XCTAssertEqualObjects(((GrowingCustomEvent *)events[1]).eventName, @"dict_string_event");
    XCTAssertEqualObjects(((GrowingCustomEvent *)events[2]).eventName, @"string_obj_event");
    XCTAssertEqualObjects([GrowingSession currentSession].loginUserId, @"dict-user");
    XCTAssertEqualObjects([GrowingSession currentSession].loginUserKey, @"openid");
}

#pragma mark - SDK State & Edge Cases

- (void)testDataCollectionDisabledOrUninitializedDropsSilently {
    [[GrowingUniAppPlugin sharedInstance] configureWithPermissions:@{kTestAppId: @YES}];

    NSString *pagePayload = [self dispatchEventEnvelopeWithEventDict:@{
        @"eventType": @"PAGE",
        @"timestamp": @1700000007000LL,
        @"path": @"/pages/blocked/index",
    }];
    NSString *userAttrsPayload = [self dispatchEventEnvelopeWithEventDict:@{
        @"eventType": @"LOGIN_USER_ATTRIBUTES",
        @"timestamp": @1700000007001LL,
        @"attributes": @{@"vip": @"gold"},
    }];
    NSString *setUidPayload = [self envelopeStringWithType:@"setNativeUserId" data:@"user-while-disabled"];
    NSString *setUidKeyPayload =
        [self envelopeStringWithType:@"setNativeUserIdAndUserKey"
                                data:[@{@"userId": @"user-while-disabled-2", @"userKey": @"phone"} growingHelper_jsonString]];
    NSString *clearUidPayload = [self envelopeStringWithType:@"clearNativeUserId" data:@""];

    // dataCollectionEnabled == NO：拦截 dispatchEvent，但不拦截身份变更操作
    GrowingConfigurationManager.sharedInstance.trackConfiguration.dataCollectionEnabled = NO;
    XCTAssertNoThrow([[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId
                                                                  event:kTestBridgeEvent
                                                                   data:pagePayload]);
    XCTAssertNoThrow([[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId
                                                                  event:kTestBridgeEvent
                                                                   data:userAttrsPayload]);
    XCTAssertNoThrow([[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId
                                                                  event:kTestBridgeEvent
                                                                   data:setUidPayload]);
    [self drainGrowingThread];

    XCTAssertEqual([MockEventQueue.sharedQueue eventCountFor:GrowingEventTypePage], 0);
    XCTAssertEqual([MockEventQueue.sharedQueue eventCountFor:GrowingEventTypeLoginUserAttributes], 0);
    XCTAssertEqualObjects([GrowingSession currentSession].loginUserId, @"user-while-disabled");

    XCTAssertNoThrow([[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId
                                                                  event:kTestBridgeEvent
                                                                   data:setUidKeyPayload]);
    [self drainGrowingThread];
    XCTAssertEqualObjects([GrowingSession currentSession].loginUserId, @"user-while-disabled-2");
    XCTAssertEqualObjects([GrowingSession currentSession].loginUserKey, @"phone");

    XCTAssertNoThrow([[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId
                                                                  event:kTestBridgeEvent
                                                                   data:clearUidPayload]);
    [self drainGrowingThread];
    XCTAssertNil([GrowingSession currentSession].loginUserId);
    XCTAssertNil([GrowingSession currentSession].loginUserKey);

    // 模拟 SDK 未初始化（trackConfiguration == nil）：事件与身份操作均静默丢弃
    GrowingConfigurationManager.sharedInstance.trackConfiguration = nil;
    XCTAssertNoThrow([[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId
                                                                  event:kTestBridgeEvent
                                                                   data:pagePayload]);
    XCTAssertNoThrow([[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId
                                                                  event:kTestBridgeEvent
                                                                   data:setUidPayload]);
    [self drainGrowingThread];

    XCTAssertEqual([MockEventQueue.sharedQueue eventCountFor:GrowingEventTypePage], 0);
    XCTAssertNil([GrowingSession currentSession].loginUserId);
}

- (void)testMalformedInputsDoNotCrash {
    [[GrowingUniAppPlugin sharedInstance] configureWithPermissions:@{kTestAppId: @YES}];

    NSArray *malformedPayloads = @[
        @"",
        @"{not valid json",
        @"[]",
        @"123",
        @123,
        @[@"array"],
        [NSNull null],
        @{},
        @{@"messageType": @123, @"data": @"{}"},
        @{@"messageType": @"unknownType", @"data": @"{}"},
        @{@"messageType": @"dispatchEvent", @"data": @"not json"},
        @{@"messageType": @"dispatchEvent", @"data": [NSNull null]},
        @{@"messageType": @"dispatchEvent", @"data": @{@"eventType": @"UNKNOWN"}},
        // 缺少必填字段
        @{@"messageType": @"dispatchEvent", @"data": @{@"eventType": @"PAGE", @"timestamp": @YES}},
        @{@"messageType": @"dispatchEvent", @"data": @{@"eventType": @"CUSTOM", @"eventName": @"   "}},
        @{@"messageType": @"dispatchEvent", @"data": @{@"eventType": @"VIEW_CLICK", @"path": @"/p"}},
        @{@"messageType": @"dispatchEvent", @"data": @{@"eventType": @"VIEW_CHANGE", @"xpath": @"/x"}},
        @{@"messageType": @"dispatchEvent", @"data": @{@"eventType": @"LOGIN_USER_ATTRIBUTES", @"attributes": @{}}},
        // 身份畸形输入
        @{@"messageType": @"setNativeUserId", @"data": [NSNull null]},
        @{@"messageType": @"setNativeUserId", @"data": @""},
        @{@"messageType": @"setNativeUserIdAndUserKey", @"data": @"not json"},
        @{@"messageType": @"setNativeUserIdAndUserKey", @"data": @{@"userId": @"", @"userKey": @"phone"}},
    ];

    for (id payload in malformedPayloads) {
        XCTAssertNoThrow([[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId
                                                                      event:kTestBridgeEvent
                                                                       data:payload]);
    }
    XCTAssertNoThrow([[GrowingUniAppPlugin sharedInstance] onUniMPEvent:nil event:kTestBridgeEvent data:@"{}"]);
    XCTAssertNoThrow([[GrowingUniAppPlugin sharedInstance] onUniMPEvent:@"" event:kTestBridgeEvent data:@"{}"]);
    XCTAssertNoThrow([[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:nil]);
    [self drainGrowingThread];

    XCTAssertEqual(MockEventQueue.sharedQueue.eventCount, 0);
    XCTAssertNil([GrowingSession currentSession].loginUserId);

    // attributes 中含 NSNull / 嵌套对象，以及 timestamp/index 为布尔值，也不应崩溃
    NSDictionary *edgeCustom = @{
        @"messageType": @"dispatchEvent",
        @"data": @{
            @"eventType": @"CUSTOM",
            @"timestamp": @YES,
            @"eventName": @"resilient_event",
            @"attributes": @{
                @"ok": @"yes",
                @"nullVal": [NSNull null],
                @"nested": @{@"a": @"b"},
            },
        },
    };
    XCTAssertNoThrow([[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId
                                                                  event:kTestBridgeEvent
                                                                   data:edgeCustom]);
    [self drainGrowingThread];

    NSArray<GrowingBaseEvent *> *events = [MockEventQueue.sharedQueue eventsFor:GrowingEventTypeCustom];
    XCTAssertEqual(events.count, 1);
    GrowingBaseEvent *event = events.firstObject;
    XCTAssertGreaterThan(event.timestamp, 1000000000000LL);
    XCTAssertEqualObjects(event.attributes[@"ok"], @"yes");
    XCTAssertNil(event.attributes[@"nullVal"]);
    XCTAssertNil(event.attributes[@"nested"]);
}

#pragma mark - JSON & Protobuf Serialization

- (void)testJSONAndProtobufSerializationForAllFiveEventTypes {
    [[GrowingUniAppPlugin sharedInstance] configureWithPermissions:@{kTestAppId: @YES}];

    NSArray<NSDictionary *> *eventDicts = @[
        @{
            @"eventType": @"PAGE",
            @"timestamp": @1700000010001LL,
            @"path": @"/pages/pb/index",
            @"query": @"k=1",
            @"title": @"PB Page",
            @"referralPage": @"/pages/prev/index",
            @"protocolType": @"unimp",
        },
        @{
            @"eventType": @"CUSTOM",
            @"timestamp": @1700000010002LL,
            @"eventName": @"pb_custom",
            @"path": @"/pages/pb/index",
            @"referralPage": @"/pages/prev/index",
            @"query": @"k=1",
            @"attributes": @{@"env": @"test"},
        },
        @{
            @"eventType": @"VIEW_CLICK",
            @"timestamp": @1700000010003LL,
            @"path": @"/pages/pb/index",
            @"query": @"k=1",
            @"xpath": @"/view[0]/btn[1]",
            @"textValue": @"Tap",
            @"index": @2,
            @"hyperlink": @"https://example.com",
        },
        @{
            @"eventType": @"VIEW_CHANGE",
            @"timestamp": @1700000010004LL,
            @"path": @"/pages/pb/index",
            @"query": @"k=1",
            @"xpath": @"/view[0]/input[1]",
            @"textValue": @"hello",
        },
        @{
            @"eventType": @"LOGIN_USER_ATTRIBUTES",
            @"timestamp": @1700000010005LL,
            @"attributes": @{@"role": @"admin"},
        },
    ];

    for (NSDictionary *eventDict in eventDicts) {
        NSString *payload = [self dispatchEventEnvelopeWithEventDict:eventDict];
        [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:payload];
    }
    [self drainGrowingThread];

    NSArray<GrowingBaseEvent *> *captured = @[
        [MockEventQueue.sharedQueue lastEventFor:GrowingEventTypePage],
        [MockEventQueue.sharedQueue lastEventFor:GrowingEventTypeCustom],
        [MockEventQueue.sharedQueue lastEventFor:GrowingEventTypeViewClick],
        [MockEventQueue.sharedQueue lastEventFor:GrowingEventTypeViewChange],
        [MockEventQueue.sharedQueue lastEventFor:GrowingEventTypeLoginUserAttributes],
    ];
    XCTAssertEqual(captured.count, 5);

    NSMutableArray<GrowingEventJSONPersistence *> *jsonPersistences = [NSMutableArray array];
    NSMutableArray<GrowingEventProtobufPersistence *> *pbPersistences = [NSMutableArray array];
    NSString *hostBundleID = [GrowingDeviceInfo currentDeviceInfo].bundleID;

    for (GrowingBaseEvent *event in captured) {
        XCTAssertNotNil(event);
        XCTAssertEqual(event.scene, GrowingEventSceneUniApp);
        NSString *expectedDomain =
            [event.eventType isEqualToString:GrowingEventTypeLoginUserAttributes] ? hostBundleID : kTestAppId;
        XCTAssertEqualObjects(event.domain, expectedDomain);

        // JSON 持久化与反序列化
        GrowingEventJSONPersistence *jsonPersistence =
            [GrowingEventJSONPersistence persistenceEventWithEvent:event uuid:NSUUID.UUID.UUIDString];
        XCTAssertNotNil(jsonPersistence.data);
        NSDictionary *jsonObject = jsonPersistence.toJSONObject;
        XCTAssertTrue([jsonObject isKindOfClass:[NSDictionary class]]);
        XCTAssertEqualObjects(jsonObject[@"domain"], expectedDomain);
        XCTAssertEqualObjects(jsonObject[@"eventType"], event.eventType);
        XCTAssertNil(jsonObject[@"pageShowTimestamp"]);
        [jsonPersistences addObject:jsonPersistence];

        // Protobuf 持久化与反序列化
        GrowingEventProtobufPersistence *pbPersistence =
            [GrowingEventProtobufPersistence persistenceEventWithEvent:event uuid:NSUUID.UUID.UUIDString];
        XCTAssertNotNil(pbPersistence.data);
        NSError *pbError = nil;
        GrowingPBEventV3Dto *dto = [GrowingPBEventV3Dto parseFromData:pbPersistence.data error:&pbError];
        XCTAssertNil(pbError);
        XCTAssertNotNil(dto);
        XCTAssertEqualObjects(dto.domain, expectedDomain);
        XCTAssertEqual(dto.timestamp, event.timestamp);
        [pbPersistences addObject:pbPersistence];
    }

    // 校验 5 类事件各自的 Protobuf 专属字段
    GrowingPBEventV3Dto *pageDto = [GrowingPBEventV3Dto parseFromData:pbPersistences[0].data error:nil];
    XCTAssertEqual(pageDto.eventType, GrowingPBEventType_Page);
    XCTAssertEqualObjects(pageDto.path, @"/pages/pb/index");
    XCTAssertEqualObjects(pageDto.query, @"k=1");
    XCTAssertEqualObjects(pageDto.title, @"PB Page");
    XCTAssertEqualObjects(pageDto.referralPage, @"/pages/prev/index");
    XCTAssertEqualObjects(pageDto.protocolType, @"unimp");

    GrowingPBEventV3Dto *customDto = [GrowingPBEventV3Dto parseFromData:pbPersistences[1].data error:nil];
    XCTAssertEqual(customDto.eventType, GrowingPBEventType_Custom);
    XCTAssertEqualObjects(customDto.eventName, @"pb_custom");
    XCTAssertEqualObjects(customDto.path, @"/pages/pb/index");
    XCTAssertEqualObjects(customDto.referralPage, @"/pages/prev/index");
    XCTAssertEqualObjects(customDto.query, @"k=1");
    XCTAssertEqualObjects(customDto.attributes[@"env"], @"test");

    GrowingPBEventV3Dto *clickDto = [GrowingPBEventV3Dto parseFromData:pbPersistences[2].data error:nil];
    XCTAssertEqual(clickDto.eventType, GrowingPBEventType_ViewClick);
    XCTAssertEqualObjects(clickDto.path, @"/pages/pb/index");
    XCTAssertEqualObjects(clickDto.query, @"k=1");
    XCTAssertEqualObjects(clickDto.xpath, @"/view[0]/btn[1]");
    XCTAssertEqualObjects(clickDto.textValue, @"Tap");
    XCTAssertEqual(clickDto.index, 2);
    XCTAssertEqualObjects(clickDto.hyperlink, @"https://example.com");

    GrowingPBEventV3Dto *changeDto = [GrowingPBEventV3Dto parseFromData:pbPersistences[3].data error:nil];
    XCTAssertEqual(changeDto.eventType, GrowingPBEventType_ViewChange);
    XCTAssertEqualObjects(changeDto.path, @"/pages/pb/index");
    XCTAssertEqualObjects(changeDto.query, @"k=1");
    XCTAssertEqualObjects(changeDto.xpath, @"/view[0]/input[1]");
    XCTAssertEqualObjects(changeDto.textValue, @"hello");

    GrowingPBEventV3Dto *userAttrDto = [GrowingPBEventV3Dto parseFromData:pbPersistences[4].data error:nil];
    XCTAssertEqual(userAttrDto.eventType, GrowingPBEventType_LoginUserAttributes);
    XCTAssertEqualObjects(userAttrDto.attributes[@"role"], @"admin");

    // 批量组装上报包均有效
    NSData *rawJsonData = [GrowingEventJSONPersistence buildRawEventsFromEvents:jsonPersistences];
    XCTAssertGreaterThan(rawJsonData.length, 0);
    id parsedJsonArray = [NSJSONSerialization JSONObjectWithData:rawJsonData options:0 error:nil];
    XCTAssertTrue([parsedJsonArray isKindOfClass:[NSArray class]]);
    XCTAssertEqual(((NSArray *)parsedJsonArray).count, 5);

    NSData *rawPbData = [GrowingEventProtobufPersistence buildRawEventsFromEvents:pbPersistences];
    XCTAssertGreaterThan(rawPbData.length, 0);
    NSError *listError = nil;
    GrowingPBEventV3List *pbList = [GrowingPBEventV3List parseFromData:rawPbData error:&listError];
    XCTAssertNil(listError);
    XCTAssertEqual(pbList.valuesArray_Count, 5);
}

#pragma mark - Legacy API Compatibility

- (void)testLegacyTrackPageEventBackwardCompatibility {
    // 未配置 UniMP 白名单时，旧 API trackPageEvent:attributes: 仍应保持原有行为
    [[GrowingUniAppPlugin sharedInstance] configureWithPermissions:nil];
    [[GrowingUniAppPlugin sharedInstance] trackPageEvent:@"/legacy/page" attributes:@{@"from": @"uniapp"}];
    [self drainGrowingThread];

    NSArray<GrowingBaseEvent *> *events = [MockEventQueue.sharedQueue eventsFor:GrowingEventTypePage];
    XCTAssertEqual(events.count, 1);
    GrowingPageEvent *event = (GrowingPageEvent *)events.firstObject;
    XCTAssertEqual(event.scene, GrowingEventSceneUniApp);
    XCTAssertEqualObjects(event.path, @"/legacy/page");
    XCTAssertEqualObjects(event.attributes[@"from"], @"uniapp");
}

- (void)testDefaultProtocolTypeAndBooleanAttributes {
    [[GrowingUniAppPlugin sharedInstance] configureWithPermissions:@{kTestAppId: @YES}];

    NSDictionary *pageEnvelope = @{
        @"messageType": @"dispatchEvent",
        @"data": @{
            @"eventType": @"PAGE",
            @"timestamp": @1700000009001LL,
            @"path": @"/pages/default-proto/index",
        },
    };
    NSDictionary *customEnvelope = @{
        @"messageType": @"dispatchEvent",
        @"data": @{
            @"eventType": @"CUSTOM",
            @"timestamp": @1700000009002LL,
            @"eventName": @"bool_attr_event",
            @"attributes": @{
                @"vip": @YES,
                @"trial": @NO,
                @"count": @3,
            },
        },
    };

    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:pageEnvelope];
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:customEnvelope];
    [self drainGrowingThread];

    NSArray<GrowingBaseEvent *> *pages = [MockEventQueue.sharedQueue eventsFor:GrowingEventTypePage];
    XCTAssertEqual(pages.count, 1);
    XCTAssertEqualObjects(pages.firstObject.toDictionary[@"protocolType"], @"unimp");

    NSArray<GrowingBaseEvent *> *customs = [MockEventQueue.sharedQueue eventsFor:GrowingEventTypeCustom];
    XCTAssertEqual(customs.count, 1);
    NSDictionary *attrs = customs.firstObject.toDictionary[@"attributes"];
    XCTAssertEqualObjects(attrs[@"vip"], @"true");
    XCTAssertEqualObjects(attrs[@"trial"], @"false");
    XCTAssertEqualObjects(attrs[@"count"], @"3");
}

- (void)testBoundaryFieldsAndInvalidTimestampFallback {
    [[GrowingUniAppPlugin sharedInstance] configureWithPermissions:@{kTestAppId: @NO}];

    // 1. PAGE: protocolType 为空串时回退为 "unimp"，负数 timestamp 回退当前时间
    NSDictionary *pageEnvelope = @{
        @"messageType": @"dispatchEvent",
        @"data": @{
            @"eventType": @"PAGE",
            @"timestamp": @(-1),
            @"path": @"/pages/empty-proto/index",
            @"protocolType": @"",
        },
    };

    // 2. CUSTOM: referralPage 为空串时不写入，非数字字符串 timestamp 回退当前时间
    NSDictionary *customEnvelope = @{
        @"messageType": @"dispatchEvent",
        @"data": @{
            @"eventType": @"CUSTOM",
            @"timestamp": @"abc",
            @"eventName": @"empty_referral_event",
            @"referralPage": @"",
        },
    };

    // 3. VIEW_CLICK: index 为 0 时不写入
    NSDictionary *clickEnvelope = @{
        @"messageType": @"dispatchEvent",
        @"data": @{
            @"eventType": @"VIEW_CLICK",
            @"timestamp": @1700000009100LL,
            @"path": @"/pages/click/index",
            @"xpath": @"/view[0]/btn[0]",
            @"index": @0,
        },
    };

    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:pageEnvelope];
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:customEnvelope];
    [[GrowingUniAppPlugin sharedInstance] onUniMPEvent:kTestAppId event:kTestBridgeEvent data:clickEnvelope];
    [self drainGrowingThread];

    NSArray<GrowingBaseEvent *> *pages = [MockEventQueue.sharedQueue eventsFor:GrowingEventTypePage];
    XCTAssertEqual(pages.count, 1);
    XCTAssertEqualObjects(pages.firstObject.toDictionary[@"protocolType"], @"unimp");
    XCTAssertGreaterThan(pages.firstObject.timestamp, 1000000000000LL);

    NSArray<GrowingBaseEvent *> *customs = [MockEventQueue.sharedQueue eventsFor:GrowingEventTypeCustom];
    XCTAssertEqual(customs.count, 1);
    XCTAssertNil(customs.firstObject.toDictionary[@"referralPage"]);
    XCTAssertGreaterThan(customs.firstObject.timestamp, 1000000000000LL);

    NSArray<GrowingBaseEvent *> *clicks = [MockEventQueue.sharedQueue eventsFor:GrowingEventTypeViewClick];
    XCTAssertEqual(clicks.count, 1);
    XCTAssertNil(clicks.firstObject.toDictionary[@"index"]);
}

@end

#pragma clang diagnostic pop
