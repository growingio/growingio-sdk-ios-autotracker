//
//  ForceLoginTest.m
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

#import <XCTest/XCTest.h>

#import "GrowingEventNetworkService.h"
#import "GrowingServiceManager.h"
#import "GrowingTracker.h"
#import "GrowingTrackerCore/Database/GrowingEventDatabase.h"
#import "GrowingTrackerCore/Event/GrowingCustomEvent.h"
#import "GrowingTrackerCore/Event/GrowingEventChannel.h"
#import "GrowingTrackerCore/Event/GrowingEventManager.h"
#import "GrowingTrackerCore/Event/GrowingGeneralProps.h"
#import "GrowingTrackerCore/Event/Tools/GrowingPersistenceDataProvider.h"
#import "GrowingTrackerCore/GrowingRealTracker.h"
#import "GrowingTrackerCore/Manager/GrowingConfigurationManager.h"
#import "GrowingTrackerCore/Manager/GrowingForceLogin.h"
#import "GrowingTrackerCore/Manager/GrowingSession.h"
#import "GrowingTrackerCore/Thread/GrowingDispatchManager.h"
#import "GrowingTrackerCore/Utils/GrowingDeviceInfo.h"
#import "Services/Database/FMDB/GrowingFMDB.h"
#import "Services/JSON/GrowingEventJSONPersistence.h"
#import "Services/Protobuf/Proto/GrowingEvent.pbobjc.h"

@interface GrowingEventManager (ForceLoginTest)
- (void)writeToDatabaseWithEvent:(GrowingBaseEvent *)event forceLoginPending:(BOOL)forceLoginPending;
- (void)sendEventsInstantWithChannel:(GrowingEventChannel *)channel;
@end

@interface ForceLoginNetworkStub : NSObject <GrowingEventNetworkService>
+ (instancetype)sharedInstance;
@property (nonatomic, strong) NSMutableArray<id<GrowingRequestProtocol>> *requests;
@property (nonatomic, strong) NSMutableArray<dispatch_block_t> *pendingResponses;
@property (nonatomic, assign) BOOL holdResponses;
@property (nonatomic, assign) BOOL shouldFail;
@end

@implementation ForceLoginNetworkStub
+ (BOOL)singleton {
    return YES;
}

+ (instancetype)sharedInstance {
    static ForceLoginNetworkStub *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        instance = [self new];
        instance.requests = [NSMutableArray array];
        instance.pendingResponses = [NSMutableArray array];
    });
    return instance;
}

- (void)sendRequest:(id<GrowingRequestProtocol>)request
         completion:(void (^)(NSHTTPURLResponse *, NSData *, NSError *))callback {
    [self.requests addObject:request];
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:request.absoluteURL
                                                              statusCode:self.shouldFail ? 503 : 200
                                                             HTTPVersion:@"HTTP/1.1"
                                                            headerFields:nil];
    dispatch_block_t respond = ^{
        if (callback) callback(response, nil, nil);
    };
    if (self.holdResponses) {
        [self.pendingResponses addObject:respond];
    } else {
        respond();
    }
}
@end

@interface ForceLoginDatabaseSpy : GrowingEventDatabase
@property (nonatomic, assign) NSUInteger readCount;
@end

@implementation ForceLoginDatabaseSpy
- (NSArray<id<GrowingEventPersistenceProtocol>> *)getEventsByCount:(NSUInteger)count
                                                         limitSize:(NSUInteger)limitSize
                                                            policy:(NSUInteger)mask {
    self.readCount++;
    return @[];
}
- (NSUInteger)countOfEvents {
    return 0;
}
@end

@interface ForceLoginTest : XCTestCase
@property (nonatomic, strong) GrowingTrackConfiguration *savedConfiguration;
@property (nonatomic, copy) NSString *savedIdentifyDeviceId;
@property (nonatomic, assign) Class savedNetworkClass;
@property (nonatomic, strong) id savedNetworkInstance;
@end

@implementation ForceLoginTest

- (void)setUp {
    [self installNetworkStub];
    [GrowingDispatchManager
        dispatchInGrowingThread:^{
            self.savedConfiguration = GrowingConfigurationManager.sharedInstance.trackConfiguration;
            self.savedIdentifyDeviceId = [GrowingPersistenceDataProvider sharedInstance].identifyDeviceId;
            [[GrowingPersistenceDataProvider sharedInstance] setIdentifyDeviceId:nil];
            GrowingTrackConfiguration *config =
                [GrowingTrackConfiguration configurationWithAccountId:@"force-login-test"];
            config.dataSourceId = @"test";
            config.dataCollectionServerHost = @"https://force-login.example.com";
            config.useProtobuf = NO;
            config.dataCollectionEnabled = YES;
            GrowingConfigurationManager.sharedInstance.trackConfiguration = config;
            [GrowingForceLogin setup];
            [GrowingSession startSession];
            [ForceLoginNetworkStub.sharedInstance.requests removeAllObjects];
            [ForceLoginNetworkStub.sharedInstance.pendingResponses removeAllObjects];
            ForceLoginNetworkStub.sharedInstance.holdResponses = NO;
            ForceLoginNetworkStub.sharedInstance.shouldFail = NO;
        }
                  waitUntilDone:YES];
    [GrowingEventManager.sharedInstance configManager];
    [self waitForEventThread];
}

- (void)tearDown {
    [GrowingDispatchManager
        dispatchInGrowingThread:^{
            [GrowingEventManager.sharedInstance flushDB];
            GrowingConfigurationManager.sharedInstance.trackConfiguration = self.savedConfiguration;
            [[GrowingPersistenceDataProvider sharedInstance] setIdentifyDeviceId:self.savedIdentifyDeviceId];
            [GrowingForceLogin setup];
        }
                  waitUntilDone:YES];
    [self restoreNetworkService];
}

- (void)testValidationPersistenceAndEventDeviceId {
    GrowingTrackConfiguration *config = GrowingConfigurationManager.sharedInstance.trackConfiguration;
    config.forceLogin = YES;
    [GrowingForceLogin setup];
    NSString *generatedId = [GrowingDeviceInfo currentDeviceInfo].deviceIDString;
    XCTAssertFalse([GrowingForceLogin canSend]);
    XCTAssertFalse([GrowingForceLogin identify:@""]);
    XCTAssertFalse([GrowingForceLogin canSend]);
    // 未解锁时事件使用自动生成的设备 ID
    XCTAssertEqualObjects([self builtDeviceId], generatedId);

    // 与 Web SDK 一致：不去除首尾空白
    XCTAssertTrue([GrowingForceLogin identify:@"  visitor-001  "]);
    XCTAssertTrue([GrowingForceLogin canSend]);
    XCTAssertEqualObjects([[GrowingRealTracker new] getDeviceId], @"  visitor-001  ");
    XCTAssertEqualObjects([self builtDeviceId], @"  visitor-001  ");

    XCTAssertFalse([GrowingForceLogin identify:@"visitor-002"]);
    XCTAssertEqualObjects([[GrowingRealTracker new] getDeviceId], @"  visitor-001  ");

    // 下次启动：重新锁定；getDeviceId 返回已持久化的访问用户 ID，但新事件写自动生成的设备 ID
    [GrowingForceLogin setup];
    XCTAssertFalse([GrowingForceLogin canSend]);
    XCTAssertEqualObjects([[GrowingRealTracker new] getDeviceId], @"  visitor-001  ");
    XCTAssertEqualObjects([self builtDeviceId], generatedId);

    // 关闭 forceLogin：不阻塞，事件沿用已持久化的访问用户 ID
    config.forceLogin = NO;
    XCTAssertTrue([GrowingForceLogin canSend]);
    XCTAssertFalse([GrowingForceLogin identify:@"visitor-003"]);
    XCTAssertEqualObjects([[GrowingRealTracker new] getDeviceId], @"  visitor-001  ");
    XCTAssertEqualObjects([self builtDeviceId], @"  visitor-001  ");
}

- (void)testTrackerIdentifyUpdatesStateSynchronouslyWhileGrowingThreadBusy {
    GrowingConfigurationManager.sharedInstance.trackConfiguration.forceLogin = YES;
    [GrowingForceLogin setup];

    NSString *path = [self newDatabasePath];
    GrowingEventDatabase *db = [GrowingEventDatabase databaseWithPath:path isProtobuf:NO];
    GrowingBaseEvent *pendingEvent = [self eventWithName:@"pendingSync" deviceId:@"generated-device"];
    GrowingEventChannel *channel = [GrowingEventChannel eventChannelWithName:@"Track"
                                                                  eventTypes:@[pendingEvent.eventType]
                                                             isRealtimeEvent:YES];
    channel.persistenceType = GrowingEventPersistenceTypeJSON;
    channel.db = db;

    GrowingEventManager *manager = GrowingEventManager.sharedInstance;
    NSArray *savedChannels = [manager valueForKey:@"allEventChannels"];
    NSDictionary *savedChannelMap = [manager valueForKey:@"currentEventChannelMap"];
    [GrowingDispatchManager
        dispatchInGrowingThread:^{
            [manager setValue:@[channel] forKey:@"allEventChannels"];
            [manager setValue:@{pendingEvent.eventType: channel} forKey:@"currentEventChannelMap"];
            [manager writeToDatabaseWithEvent:pendingEvent forceLoginPending:YES];
        }
                  waitUntilDone:YES];

    dispatch_semaphore_t enteredGrowingThread = dispatch_semaphore_create(0);
    dispatch_semaphore_t releaseGrowingThread = dispatch_semaphore_create(0);
    [GrowingDispatchManager dispatchInGrowingThread:^{
        dispatch_semaphore_signal(enteredGrowingThread);
        dispatch_semaphore_wait(releaseGrowingThread, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
    }];
    XCTAssertEqual(dispatch_semaphore_wait(enteredGrowingThread, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)),
                   0);

    // GrowingThread 被阻塞期间，公开 identify 接口仍应同步更新设备 ID 与阻塞状态
    GrowingTracker *tracker = [[GrowingTracker alloc] initWithTarget:[GrowingRealTracker new]];
    [tracker identify:@"sync-visitor"];
    XCTAssertTrue([GrowingForceLogin canSend]);
    XCTAssertEqualObjects([tracker getDeviceId], @"sync-visitor");
    XCTAssertEqualObjects([self builtDeviceId], @"sync-visitor");

    [tracker identify:@"ignored-second-visitor"];
    XCTAssertEqualObjects([tracker getDeviceId], @"sync-visitor");
    XCTAssertEqual(ForceLoginNetworkStub.sharedInstance.requests.count, 0);

    dispatch_semaphore_signal(releaseGrowingThread);
    [self waitForEventThread];

    XCTAssertEqual(ForceLoginNetworkStub.sharedInstance.requests.count, 1);
    XCTAssertEqualObjects([self deviceIdsInRequest:ForceLoginNetworkStub.sharedInstance.requests.lastObject],
                          @{@"pendingSync": @"sync-visitor"});

    [GrowingDispatchManager
        dispatchInGrowingThread:^{
            [manager setValue:savedChannels forKey:@"allEventChannels"];
            [manager setValue:savedChannelMap forKey:@"currentEventChannelMap"];
        }
                  waitUntilDone:YES];
}

- (void)testIdentifyTruncatesOverlongIdOnCharacterBoundary {
    GrowingConfigurationManager.sharedInstance.trackConfiguration.forceLogin = YES;
    [GrowingForceLogin setup];
    NSString *overlongId = [@"" stringByPaddingToLength:1001 withString:@"x" startingAtIndex:0];
    XCTAssertTrue([GrowingForceLogin identify:overlongId]);
    XCTAssertEqual([[GrowingRealTracker new] getDeviceId].length, 1000);

    // 第 1000 个 UTF-16 单元落在 emoji 代理对中间时，在 emoji 之前截断
    [GrowingForceLogin setup];
    NSString *emojiId = [[@"" stringByPaddingToLength:999 withString:@"x"
                                      startingAtIndex:0] stringByAppendingString:@"😀y"];
    XCTAssertTrue([GrowingForceLogin identify:emojiId]);
    XCTAssertEqualObjects([[GrowingRealTracker new] getDeviceId],
                          [@"" stringByPaddingToLength:999 withString:@"x" startingAtIndex:0]);
}

- (void)testLockedModeBlocksBatchReadAndNetwork {
    GrowingConfigurationManager.sharedInstance.trackConfiguration.forceLogin = YES;
    [GrowingForceLogin setup];
    ForceLoginDatabaseSpy *db = [ForceLoginDatabaseSpy new];
    GrowingEventChannel *channel = [GrowingEventChannel eventChannelWithName:@"Track"
                                                                  eventTypes:nil
                                                             isRealtimeEvent:YES];
    channel.db = db;
    GrowingEventManager *manager = [GrowingEventManager new];
    [manager setValue:@[channel] forKey:@"allEventChannels"];

    [manager sendAllChannelEvents];
    [self waitForEventThread];
    XCTAssertEqual(db.readCount, 0);
    XCTAssertEqual(ForceLoginNetworkStub.sharedInstance.requests.count, 0);
    XCTAssertFalse(channel.isUploading);
}

- (void)testConfirmedDeviceIdPersistsAcrossUploadFailureAndRestartForJSONAndProtobuf {
    for (NSNumber *useProtobuf in @[@NO, @YES]) {
        BOOL isProtobuf = useProtobuf.boolValue;
        NSString *visitorId = isProtobuf ? @"visitor-protobuf" : @"visitor-json";
        [GrowingDispatchManager
            dispatchInGrowingThread:^{
                GrowingTrackConfiguration *config = GrowingConfigurationManager.sharedInstance.trackConfiguration;
                config.forceLogin = YES;
                config.dataCollectionEnabled = NO;
                config.useProtobuf = isProtobuf;
                [GrowingForceLogin setup];
                [ForceLoginNetworkStub.sharedInstance.requests removeAllObjects];
                [ForceLoginNetworkStub.sharedInstance.pendingResponses removeAllObjects];
                ForceLoginNetworkStub.sharedInstance.holdResponses = YES;
                ForceLoginNetworkStub.sharedInstance.shouldFail = YES;
            }
                      waitUntilDone:YES];

        NSString *path = [self newDatabasePath];
        GrowingEventDatabase *db = [GrowingEventDatabase databaseWithPath:path isProtobuf:isProtobuf];
        db.autoFlushCount = NSUIntegerMax;
        GrowingBaseEvent *cachedEvent = [self eventWithName:@"cached" deviceId:@"previous-visitor"];
        [db setEvent:[db persistenceEventWithEvent:cachedEvent uuid:@"cached"] forKey:@"cached"];
        XCTAssertTrue([db flush]);

        GrowingBaseEvent *pendingEvent = [self eventWithName:@"pending" deviceId:@"generated-device"];
        GrowingEventChannel *channel = [GrowingEventChannel eventChannelWithName:@"Track"
                                                                      eventTypes:@[pendingEvent.eventType]
                                                                 isRealtimeEvent:NO];
        channel.persistenceType = isProtobuf ? GrowingEventPersistenceTypeProtobuf : GrowingEventPersistenceTypeJSON;
        channel.db = db;
        GrowingEventManager *manager = GrowingEventManager.sharedInstance;
        NSString *dbSlot = isProtobuf ? @"timingEventDB_PB" : @"timingEventDB";
        GrowingEventDatabase *savedDB = [manager valueForKey:dbSlot];
        NSArray *savedChannels = [manager valueForKey:@"allEventChannels"];
        NSDictionary *savedChannelMap = [manager valueForKey:@"currentEventChannelMap"];

        [GrowingDispatchManager
            dispatchInGrowingThread:^{
                [manager setValue:db forKey:dbSlot];
                [manager setValue:@[channel] forKey:@"allEventChannels"];
                [manager setValue:@{pendingEvent.eventType: channel} forKey:@"currentEventChannelMap"];
                [manager writeToDatabaseWithEvent:pendingEvent forceLoginPending:YES];
                [manager sendAllChannelEvents];
            }
                      waitUntilDone:YES];
        XCTAssertEqual(ForceLoginNetworkStub.sharedInstance.requests.count, 0);
        XCTAssertEqual(db.countOfEvents, 2);
        NSDictionary *stored = @{@"cached": @"previous-visitor", @"pending": @"generated-device"};
        XCTAssertEqualObjects([self deviceIdsInDatabase:db], stored);
        XCTAssertEqualObjects([self pendingFlagsInDatabase:db], (@{@"cached": @NO, @"pending": @YES}));

        GrowingTracker *tracker = [[GrowingTracker alloc] initWithTarget:[GrowingRealTracker new]];
        [GrowingDispatchManager
            dispatchInGrowingThread:^{
                GrowingBaseEvent *bufferedEvent = [self eventWithName:@"buffered" deviceId:@"generated-device"];
                [manager writeToDatabaseWithEvent:bufferedEvent forceLoginPending:YES];
                [tracker identify:visitorId];
            }
                      waitUntilDone:YES];
        [self completePendingUploads];

        NSDictionary *expected = @{@"cached": @"previous-visitor", @"pending": visitorId, @"buffered": visitorId};
        XCTAssertEqual(ForceLoginNetworkStub.sharedInstance.requests.count, 1);
        XCTAssertEqualObjects([self deviceIdsInRequest:ForceLoginNetworkStub.sharedInstance.requests.firstObject],
                              expected);
        XCTAssertEqualObjects([self deviceIdsInDatabase:db], expected);
        XCTAssertEqualObjects([self pendingFlagsInDatabase:db], (@{@"cached": @NO, @"pending": @NO, @"buffered": @NO}));

        // 本次启动重试仍使用已落盘的 ID。
        [manager sendAllChannelEvents];
        [self waitForEventThread];
        [self completePendingUploads];
        XCTAssertEqual(ForceLoginNetworkStub.sharedInstance.requests.count, 2);
        XCTAssertEqualObjects([self deviceIdsInRequest:ForceLoginNetworkStub.sharedInstance.requests.lastObject],
                              expected);

        // 重开数据库并以另一个 ID 解锁。只有本次新建的待确认事件使用新 ID。
        GrowingEventDatabase *reopened = [GrowingEventDatabase databaseWithPath:path isProtobuf:isProtobuf];
        reopened.autoFlushCount = NSUIntegerMax;
        [GrowingDispatchManager
            dispatchInGrowingThread:^{
                [GrowingForceLogin setup];
                channel.db = reopened;
                [manager setValue:reopened forKey:dbSlot];
                GrowingBaseEvent *nextEvent = [self eventWithName:@"next" deviceId:@"generated-device"];
                [manager writeToDatabaseWithEvent:nextEvent forceLoginPending:YES];
                [manager sendAllChannelEvents];
            }
                      waitUntilDone:YES];
        XCTAssertEqual(ForceLoginNetworkStub.sharedInstance.requests.count, 2);
        ForceLoginNetworkStub.sharedInstance.shouldFail = NO;
        [tracker identify:@"next-visitor"];
        [self waitForEventThread];
        [self completePendingUploads];
        NSMutableDictionary *expectedAfterRestart = [expected mutableCopy];
        expectedAfterRestart[@"next"] = @"next-visitor";
        XCTAssertEqual(ForceLoginNetworkStub.sharedInstance.requests.count, 3);
        XCTAssertEqualObjects([self deviceIdsInRequest:ForceLoginNetworkStub.sharedInstance.requests.lastObject],
                              expectedAfterRestart);
        XCTAssertEqual(reopened.countOfEvents, 0);

        [GrowingDispatchManager
            dispatchInGrowingThread:^{
                [manager setValue:savedDB forKey:dbSlot];
                [manager setValue:savedChannels forKey:@"allEventChannels"];
                [manager setValue:savedChannelMap forKey:@"currentEventChannelMap"];
            }
                      waitUntilDone:YES];
    }
}

- (void)testConfirmationFailureRollsBackAndBlocksUploadUntilRetry {
    GrowingConfigurationManager.sharedInstance.trackConfiguration.forceLogin = YES;
    ForceLoginNetworkStub.sharedInstance.shouldFail = YES;
    NSString *path = [self newDatabasePath];
    GrowingEventDatabase *db = [GrowingEventDatabase databaseWithPath:path isProtobuf:NO];
    db.autoFlushCount = NSUIntegerMax;
    for (NSString *name in @[@"first", @"second"]) {
        [self storePendingEventWithName:name inDatabase:db];
    }
    XCTAssertTrue([db flush]);

    GrowingFMDatabase *sql = [GrowingFMDatabase databaseWithPath:path];
    XCTAssertTrue([sql open]);
    XCTAssertTrue([sql executeUpdate:@"CREATE TRIGGER fail_confirmation BEFORE UPDATE OF value ON namedcachetable "
                                     @"WHEN old.key = 'second' BEGIN SELECT RAISE(ABORT, 'write failed'); END"]);

    GrowingEventChannel *channel = [GrowingEventChannel eventChannelWithName:@"Track"
                                                                  eventTypes:nil
                                                             isRealtimeEvent:YES];
    channel.db = db;
    GrowingEventChannel *otherChannel = [GrowingEventChannel eventChannelWithName:@"Autotrack"
                                                                       eventTypes:nil
                                                                  isRealtimeEvent:NO];
    otherChannel.db = [GrowingEventDatabase databaseWithPath:[self newDatabasePath] isProtobuf:NO];
    [self storePendingEventWithName:@"other" inDatabase:otherChannel.db];
    GrowingEventManager *manager = [GrowingEventManager new];
    [manager setValue:@[otherChannel, channel] forKey:@"allEventChannels"];
    [GrowingDispatchManager
        dispatchInGrowingThread:^{
            XCTAssertTrue([GrowingForceLogin identify:@"visitor-A"]);
            [manager sendAllChannelEvents];
        }
                  waitUntilDone:YES];

    // 单通道确认失败仅回滚并阻塞该异常通道，不连坐其他正常通道
    XCTAssertEqual(ForceLoginNetworkStub.sharedInstance.requests.count, 1);
    XCTAssertEqualObjects([self deviceIdsInRequest:ForceLoginNetworkStub.sharedInstance.requests.firstObject],
                          @{@"other": @"visitor-A"});
    XCTAssertEqualObjects([self deviceIdsInDatabase:otherChannel.db], (@{@"other": @"visitor-A"}));
    XCTAssertEqualObjects([self deviceIdsInDatabase:db],
                          (@{@"first": @"generated-device", @"second": @"generated-device"}));
    XCTAssertEqualObjects([self pendingFlagsInDatabase:db], (@{@"first": @YES, @"second": @YES}));

    // identify 之后新构建的事件已直接携带确认后的 ID，不带待确认标志
    GrowingBaseBuilder *lateBuilder = GrowingCustomEvent.builder.setEventName(@"lateAfterIdentify");
    [lateBuilder readPropertyInTrackThread];
    GrowingBaseEvent *lateEvent = lateBuilder.setSessionId(@"test-session").build;
    [db setEvent:[db persistenceEventWithEvent:lateEvent uuid:@"lateAfterIdentify"] forKey:@"lateAfterIdentify"];
    XCTAssertTrue([db flush]);
    XCTAssertEqualObjects([self deviceIdsInDatabase:db][@"lateAfterIdentify"], @"visitor-A");
    XCTAssertEqualObjects([self pendingFlagsInDatabase:db][@"lateAfterIdentify"], @NO);

    XCTAssertTrue([sql executeUpdate:@"DROP TRIGGER fail_confirmation"]);
    [sql close];
    [GrowingDispatchManager
        dispatchInGrowingThread:^{
            XCTAssertFalse([GrowingForceLogin identify:@"visitor-B"]);
            [manager sendEventsInstantWithChannel:channel];
        }
                  waitUntilDone:YES];
    NSDictionary *expected = @{
        @"first": @"visitor-A",
        @"second": @"visitor-A",
        @"lateAfterIdentify": @"visitor-A"
    };
    XCTAssertEqual(ForceLoginNetworkStub.sharedInstance.requests.count, 2);
    XCTAssertEqualObjects([self deviceIdsInRequest:ForceLoginNetworkStub.sharedInstance.requests.lastObject], expected);
    XCTAssertEqualObjects([self deviceIdsInDatabase:db], expected);
    XCTAssertFalse([[self pendingFlagsInDatabase:db].allValues containsObject:@YES]);
}

- (void)testDisablingForceLoginConfirmsLeftoverPendingEvents {
    GrowingTrackConfiguration *config = GrowingConfigurationManager.sharedInstance.trackConfiguration;
    config.forceLogin = YES;
    [GrowingForceLogin setup];
    XCTAssertTrue([GrowingForceLogin identify:@"persisted-visitor"]);

    // 模拟下一次启动仍开启 forceLogin，产生待确认事件但未 identify 即退出
    [GrowingForceLogin setup];
    NSString *path = [self newDatabasePath];
    GrowingEventDatabase *db = [GrowingEventDatabase databaseWithPath:path isProtobuf:NO];
    [self storePendingEventWithName:@"leftover" inDatabase:db];
    XCTAssertTrue([db flush]);

    // 之后发版关闭 forceLogin：补发时统一在库内确认设备 ID 并清除待确认标志
    config.forceLogin = NO;
    ForceLoginNetworkStub.sharedInstance.shouldFail = YES;
    GrowingEventDatabase *reopened = [GrowingEventDatabase databaseWithPath:path isProtobuf:NO];
    GrowingEventChannel *channel = [GrowingEventChannel eventChannelWithName:@"Track"
                                                                  eventTypes:nil
                                                             isRealtimeEvent:YES];
    channel.db = reopened;
    GrowingEventManager *manager = [GrowingEventManager new];
    [manager setValue:@[channel] forKey:@"allEventChannels"];
    [manager sendAllChannelEvents];
    [self waitForEventThread];

    XCTAssertEqual(ForceLoginNetworkStub.sharedInstance.requests.count, 1);
    XCTAssertEqualObjects([self deviceIdsInRequest:ForceLoginNetworkStub.sharedInstance.requests.lastObject],
                          @{@"leftover": @"persisted-visitor"});
    XCTAssertEqualObjects([self deviceIdsInDatabase:reopened], @{@"leftover": @"persisted-visitor"});
    XCTAssertEqualObjects([self pendingFlagsInDatabase:reopened], @{@"leftover": @NO});
}

- (void)testReentrantIdentifyDuringDynamicGeneralPropsConfirmsCurrentEvent {
    GrowingConfigurationManager.sharedInstance.trackConfiguration.forceLogin = YES;
    [GrowingForceLogin setup];

    NSString *path = [self newDatabasePath];
    GrowingEventDatabase *db = [GrowingEventDatabase databaseWithPath:path isProtobuf:NO];
    [self storePendingEventWithName:@"earlierPending" inDatabase:db];
    XCTAssertTrue([db flush]);

    NSString *eventType = GrowingCustomEvent.builder.eventType;
    GrowingEventChannel *channel = [GrowingEventChannel eventChannelWithName:@"Track"
                                                                  eventTypes:@[eventType]
                                                             isRealtimeEvent:YES];
    channel.persistenceType = GrowingEventPersistenceTypeJSON;
    channel.db = db;

    GrowingEventManager *manager = GrowingEventManager.sharedInstance;
    NSArray *savedChannels = [manager valueForKey:@"allEventChannels"];
    NSDictionary *savedChannelMap = [manager valueForKey:@"currentEventChannelMap"];
    GrowingSession *session = [GrowingSession currentSession];
    NSString *savedSessionId = session.sessionId;
    BOOL savedSentVisit = session.isSentVisitAfterRefreshSessionId;

    GrowingTracker *tracker = [[GrowingTracker alloc] initWithTarget:[GrowingRealTracker new]];
    [GrowingDispatchManager
        dispatchInGrowingThread:^{
            [manager setValue:@[channel] forKey:@"allEventChannels"];
            [manager setValue:@{eventType: channel} forKey:@"currentEventChannelMap"];
            [session setValue:@"test-session" forKey:@"sessionId"];
            [session setValue:@YES forKey:@"sentVisitAfterRefreshSessionId"];
            [[GrowingGeneralProps sharedInstance] setDynamicGeneralPropsGenerator:^NSDictionary<NSString *, id> * {
                [tracker identify:@"reentrant-visitor"];
                return @{@"source": @"dynamic"};
            }];
        }
                  waitUntilDone:YES];

    [manager postEventBuilder:GrowingCustomEvent.builder.setEventName(@"reentrantEvent")];
    [manager sendAllChannelEvents];
    [self waitForEventThread];

    NSMutableDictionary<NSString *, NSString *> *uploaded = [NSMutableDictionary dictionary];
    for (id<GrowingRequestProtocol> request in ForceLoginNetworkStub.sharedInstance.requests) {
        [uploaded addEntriesFromDictionary:[self deviceIdsInRequest:request]];
    }
    NSDictionary *expected = @{
        @"earlierPending": @"reentrant-visitor",
        @"reentrantEvent": @"reentrant-visitor",
    };
    XCTAssertEqualObjects(uploaded, expected);
    XCTAssertEqual(db.countOfEvents, 0);

    [GrowingDispatchManager
        dispatchInGrowingThread:^{
            [[GrowingGeneralProps sharedInstance] setDynamicGeneralPropsGenerator:nil];
            [session setValue:savedSessionId forKey:@"sessionId"];
            [session setValue:@(savedSentVisit) forKey:@"sentVisitAfterRefreshSessionId"];
            [manager setValue:savedChannels forKey:@"allEventChannels"];
            [manager setValue:savedChannelMap forKey:@"currentEventChannelMap"];
        }
                  waitUntilDone:YES];
}

- (void)testOldTableGetsForceLoginPendingColumn {
    NSString *path = [self newDatabasePath];
    // 老版本 SDK 创建的表：没有 forceLoginPending 列
    GrowingFMDatabase *oldDB = [GrowingFMDatabase databaseWithPath:path];
    XCTAssertTrue([oldDB open]);
    XCTAssertTrue([oldDB executeUpdate:@"CREATE TABLE namedcachetable(id INTEGER PRIMARY KEY, name TEXT, key TEXT, "
                                       @"value TEXT, createAt INTEGER NOT NULL, type TEXT, sdkVersion TEXT, "
                                       @"policy INTEGER);"]);
    GrowingBaseEvent *event = [self eventWithName:@"legacy" deviceId:@"legacy-device"];
    id<GrowingEventPersistenceProtocol> legacy = [GrowingEventJSONPersistence persistenceEventWithEvent:event
                                                                                                   uuid:@"legacy"];
    // 变参调用先赋值，避免逗号被 XCTAssert 宏拆成多个参数
    BOOL inserted = [oldDB executeUpdate:
                               @"INSERT INTO namedcachetable(key,value,createAt,type,sdkVersion,policy) "
                               @"values(?,?,?,?,?,?)",
                               legacy.eventUUID,
                               legacy.data,
                               @((long long)([NSDate date].timeIntervalSince1970 * 1000)),
                               legacy.eventType,
                               legacy.sdkVersion,
                               @(legacy.policy)];
    XCTAssertTrue(inserted);
    XCTAssertFalse([oldDB columnExists:@"forceLoginPending" inTableWithName:@"namedcachetable"]);
    [oldDB close];

    GrowingEventDatabase *db = [GrowingEventDatabase databaseWithPath:path isProtobuf:NO];
    XCTAssertEqualObjects([self pendingFlagsInDatabase:db], @{@"legacy": @NO});
    GrowingFMDatabase *checkDB = [GrowingFMDatabase databaseWithPath:path];
    XCTAssertTrue([checkDB open]);
    XCTAssertTrue([checkDB columnExists:@"forceLoginPending" inTableWithName:@"namedcachetable"]);
    [checkDB close];
}

- (NSMutableDictionary *)cachedServiceInstances {
    return [GrowingServiceManager.sharedInstance valueForKey:@"allServiceInstanceDict"];
}

- (void)installNetworkStub {
    [GrowingServiceManager.sharedInstance registerAllServices];
    self.savedNetworkClass =
        [GrowingServiceManager.sharedInstance serviceImplClass:@protocol(GrowingEventNetworkService)];
    NSMutableDictionary *instances = [self cachedServiceInstances];
    self.savedNetworkInstance = instances[NSStringFromProtocol(@protocol(GrowingEventNetworkService))];
    instances[NSStringFromProtocol(@protocol(GrowingEventNetworkService))] = ForceLoginNetworkStub.sharedInstance;
    [GrowingServiceManager.sharedInstance registerService:@protocol(GrowingEventNetworkService)
                                                implClass:ForceLoginNetworkStub.class];
}

- (void)restoreNetworkService {
    NSMutableDictionary *instances = [self cachedServiceInstances];
    if (self.savedNetworkInstance) {
        instances[NSStringFromProtocol(@protocol(GrowingEventNetworkService))] = self.savedNetworkInstance;
    } else {
        [instances removeObjectForKey:NSStringFromProtocol(@protocol(GrowingEventNetworkService))];
    }
    if (self.savedNetworkClass) {
        [GrowingServiceManager.sharedInstance registerService:@protocol(GrowingEventNetworkService)
                                                    implClass:self.savedNetworkClass];
    }
}

- (void)waitForEventThread {
    [GrowingDispatchManager
        dispatchInGrowingThread:^{
        }
                  waitUntilDone:YES];
}

- (GrowingBaseEvent *)eventWithName:(NSString *)eventName deviceId:(NSString *)deviceId {
    return GrowingCustomEvent.builder.setEventName(eventName)
        .setDataSourceId(@"test")
        .setDeviceId(deviceId)
        .setSessionId(@"test-session")
        .setSdkVersion(@"4.14.0")
        .build;
}

- (NSString *)newDatabasePath {
    NSString *path = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString
                                           stringWithFormat:@"force-login-%@/events.sqlite", NSUUID.UUID.UUIDString]];
    XCTAssertTrue([[NSFileManager defaultManager] createDirectoryAtPath:path.stringByDeletingLastPathComponent
                                            withIntermediateDirectories:YES
                                                             attributes:nil
                                                                  error:nil]);
    return path;
}

- (void)storePendingEventWithName:(NSString *)name inDatabase:(GrowingEventDatabase *)db {
    GrowingBaseEvent *event = [self eventWithName:name deviceId:@"generated-device"];
    id<GrowingEventPersistenceProtocol> persistence = [db persistenceEventWithEvent:event uuid:name];
    persistence.forceLoginPending = YES;
    [db setEvent:persistence forKey:name];
}

/// eventName -> deviceId
- (NSDictionary<NSString *, NSString *> *)deviceIdsInRequest:(id<GrowingRequestProtocol>)request {
    XCTAssertNotNil(request);
    if (!request) {
        return nil;
    }
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    if (GrowingConfigurationManager.sharedInstance.trackConfiguration.useProtobuf) {
        GrowingPBEventV3List *list = [GrowingPBEventV3List parseFromData:request.events error:nil];
        XCTAssertNotNil(list);
        for (GrowingPBEventV3Dto *event in list.valuesArray) {
            XCTAssertEqualObjects(event.sessionId, @"test-session");
            result[event.eventName] = event.deviceId;
        }
    } else {
        NSArray *events = [NSJSONSerialization JSONObjectWithData:request.events options:0 error:nil];
        for (NSDictionary *event in events) {
            XCTAssertEqualObjects(event[@"sessionId"], @"test-session");
            result[event[@"eventName"]] = event[@"deviceId"];
        }
    }
    return result;
}

- (NSString *)builtDeviceId {
    GrowingBaseBuilder *builder = GrowingCustomEvent.builder.setEventName(@"forced");
    [builder readPropertyInTrackThread];
    return builder.build.deviceId;
}

/// eventName -> forceLoginPending（直接读取数据库列，验证真实落盘标志）
- (NSDictionary<NSString *, NSNumber *> *)pendingFlagsInDatabase:(GrowingEventDatabase *)db {
    NSMutableDictionary<NSString *, NSString *> *namesByUUID = [NSMutableDictionary dictionary];
    for (id<GrowingEventPersistenceProtocol> event in [db getEventsByCount:10 limitSize:100000 policy:~0UL]) {
        NSDictionary *jsonObject = event.toJSONObject;
        if (event.eventUUID && jsonObject[@"eventName"]) {
            namesByUUID[event.eventUUID] = jsonObject[@"eventName"];
        }
    }
    GrowingFMDatabaseQueue *queue = [[db valueForKey:@"db"] valueForKey:@"db"];
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    [queue inDatabase:^(GrowingFMDatabase *sqlDB) {
        GrowingFMResultSet *set = [sqlDB executeQuery:@"SELECT key, forceLoginPending FROM namedcachetable"];
        while ([set next]) {
            NSString *name = namesByUUID[[set stringForColumn:@"key"]];
            if (name) {
                result[name] = @([set intForColumn:@"forceLoginPending"] == 1);
            }
        }
        [set close];
    }];
    return result;
}

/// eventName -> deviceId
- (NSDictionary<NSString *, NSString *> *)deviceIdsInDatabase:(GrowingEventDatabase *)db {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    for (id<GrowingEventPersistenceProtocol> event in [db getEventsByCount:10 limitSize:100000 policy:~0UL]) {
        NSDictionary *jsonObject = event.toJSONObject;
        result[jsonObject[@"eventName"]] = jsonObject[@"deviceId"];
    }
    return result;
}

- (void)completePendingUploads {
    while (ForceLoginNetworkStub.sharedInstance.pendingResponses.count) {
        dispatch_block_t response = ForceLoginNetworkStub.sharedInstance.pendingResponses.firstObject;
        [ForceLoginNetworkStub.sharedInstance.pendingResponses removeObjectAtIndex:0];
        response();
        [self waitForEventThread];
    }
}

@end
