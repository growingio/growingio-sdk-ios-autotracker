//
//  DatabaseTest.m
//  GrowingAnalytics
//
//  Created by sheng on 2021/12/16.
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

#import "GrowingTrackerCore/Event/GrowingCustomEvent.h"
#import "GrowingTrackerCore/Event/GrowingVisitEvent.h"
#import "GrowingTrackerCore/FileStorage/GrowingFileStorage.h"
#import "InvocationHelper.h"
#import "Services/Database/FMDB/GrowingFMDB.h"
#import "Services/JSON/GrowingEventJSONDatabase.h"
#import "Services/JSON/GrowingEventJSONPersistence.h"

@interface JSONDatabaseTest : XCTestCase

@property (nonatomic, strong) NSString *path;

@end

@implementation JSONDatabaseTest

- (void)setUp {
    self.path = [GrowingFileStorage getTimingDatabasePath];
}

- (void)tearDown {
    // Put teardown code here. This method is called after the invocation of each test method in the class.
}

- (void)testDatabaseBuildRawEvents {
    NSData *raw = [GrowingEventJSONDatabase buildRawEventsFromEvents:@[self.customEventPersistence]];
    XCTAssertNotNil(raw);
}

- (void)testDatabasePersistence {
    GrowingCustomEvent *event = (GrowingCustomEvent *)(GrowingCustomEvent.builder.build);
    id persistence = [GrowingEventJSONDatabase persistenceEventWithEvent:event uuid:[NSUUID UUID].UUIDString];
    XCTAssertNotNil(persistence);
}

- (void)testDatabaseInstanceMethods {
    GrowingEventJSONDatabase *database = [GrowingEventJSONDatabase databaseWithPath:self.path error:nil];
    XCTAssertNotNil(database.db);

    // clean expired event if need
    XCTAssertEqual([database cleanExpiredEventIfNeeded:1], YES);

    // clear all events
    XCTAssertEqual(database.clearAllEvents, YES);

    NSInteger count = database.countOfEvents;

    // insert single event
    GrowingEventJSONPersistence *event = self.customEventPersistence;
    XCTAssertEqual([database insertEvent:event], YES);

    NSInteger count2 = database.countOfEvents;
    XCTAssertNotEqual(count, count2);

    // delete single event
    XCTAssertEqual([database deleteEvent:event.eventUUID], YES);

    NSMutableArray *events = [NSMutableArray array];
    NSMutableArray *keys = [NSMutableArray array];
    NSInteger insertCount = 3;
    for (int i = 0; i < insertCount; i++) {
        GrowingEventJSONPersistence *e = self.visitEventPersistence;  // GrowingEventSendPolicyInstant
        [events addObject:e];
        [keys addObject:e.eventUUID];
    }

    // clear all events
    XCTAssertEqual(database.clearAllEvents, YES);

    // insert events
    XCTAssertEqual([database insertEvents:events], YES);

    NSArray *array2 = [database getEventsByCount:insertCount limitSize:1000000 policy:GrowingEventSendPolicyInstant];
    XCTAssertEqual(array2.count, insertCount);

    // delete events
    XCTAssertEqual([database deleteEvents:keys], YES);

    // last error
    NSString *errorPath = @"errorPath";
    NSError *error = nil;
    GrowingEventJSONDatabase *errorDatabase = [GrowingEventJSONDatabase databaseWithPath:errorPath error:&error];
    if (error) {
        // 这里使用一个错误/无权限路径来实现 Database 初始化异常
        // 使用模拟器运行，实测不会因错误/无权限路径导致初始化异常，error 为 nil，不会进到这一步
        XCTAssertNotNil(errorDatabase.lastError);
    }
}

- (void)testBatchInsertKeepsEarlierRowsOnError {
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    GrowingEventJSONDatabase *database = [GrowingEventJSONDatabase databaseWithPath:path error:nil];
    XCTAssertNotNil(database.db);
    [database.db inDatabase:^(GrowingFMDatabase *db) {
        XCTAssertTrue([db executeUpdate:@"CREATE UNIQUE INDEX unique_event_key ON namedcachetable(key)"]);
    }];

    GrowingEventJSONPersistence *event = self.customEventPersistence;
    BOOL inserted = [database insertEvents:@[event, event]];
    XCTAssertFalse(inserted);
    XCTAssertEqual(database.countOfEvents, 1);
}

- (void)testDatabaseOpenFlagsAndDirectoryCreation {
    NSString *baseDir = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSString *nestedDir = [baseDir stringByAppendingPathComponent:@"com.growingio.event"];
    NSString *dbPath = [nestedDir stringByAppendingPathComponent:@"realtime.sqlite"];
    GrowingEventJSONDatabase *database = nil;
    @try {
        NSError *error = nil;
        database = [GrowingEventJSONDatabase databaseWithPath:dbPath error:&error];
        XCTAssertNil(error);
        XCTAssertNotNil(database.db);

        BOOL isDir = NO;
        BOOL exists = [[NSFileManager defaultManager] fileExistsAtPath:nestedDir isDirectory:&isDir];
        XCTAssertTrue(exists);
        XCTAssertTrue(isDir);

        int expectedFlags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX;
#ifdef SQLITE_OPEN_FILEPROTECTION_COMPLETEUNTILFIRSTUSERAUTHENTICATION
        expectedFlags |= SQLITE_OPEN_FILEPROTECTION_COMPLETEUNTILFIRSTUSERAUTHENTICATION;
#endif
        XCTAssertEqual(database.db.openFlags & expectedFlags, expectedFlags);

        NSNumber *excluded = nil;
        NSURL *dirURL = [NSURL fileURLWithPath:nestedDir];
        BOOL gotResource = [dirURL getResourceValue:&excluded forKey:NSURLIsExcludedFromBackupKey error:nil];
        XCTAssertTrue(gotResource);
        XCTAssertEqualObjects(excluded, @YES);
    } @finally {
        [database.db close];
        [[NSFileManager defaultManager] removeItemAtPath:baseDir error:nil];
    }
}

- (void)testExistingDirectoryUpdatesBackupExclusionAttribute {
    NSString *baseDir = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSString *nestedDir = [baseDir stringByAppendingPathComponent:@"com.growingio.event"];
    NSString *dbPath = [nestedDir stringByAppendingPathComponent:@"realtime.sqlite"];
    GrowingEventJSONDatabase *database = nil;
    @try {
        BOOL created = [[NSFileManager defaultManager] createDirectoryAtPath:nestedDir
                                                 withIntermediateDirectories:YES
                                                                  attributes:nil
                                                                       error:nil];
        XCTAssertTrue(created);

        NSURL *dirURL = [NSURL fileURLWithPath:nestedDir];
        BOOL setInitial = [dirURL setResourceValue:@NO forKey:NSURLIsExcludedFromBackupKey error:nil];
        XCTAssertTrue(setInitial);

        NSError *error = nil;
        database = [GrowingEventJSONDatabase databaseWithPath:dbPath error:&error];
        XCTAssertNil(error);
        XCTAssertNotNil(database.db);

        NSURL *verifyURL = [NSURL fileURLWithPath:nestedDir];
        NSNumber *excluded = nil;
        BOOL gotResource = [verifyURL getResourceValue:&excluded forKey:NSURLIsExcludedFromBackupKey error:nil];
        XCTAssertTrue(gotResource);
        XCTAssertEqualObjects(excluded, @YES);
    } @finally {
        [database.db close];
        [[NSFileManager defaultManager] removeItemAtPath:baseDir error:nil];
    }
}

- (void)testTransactionShortCircuitsWhenBeginTransactionFails {
    NSString *dbPath = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.sqlite", NSUUID.UUID.UUIDString]];
    GrowingEventJSONDatabase *database = nil;
    sqlite3 *lockerDB = NULL;
    @try {
        database = [GrowingEventJSONDatabase databaseWithPath:dbPath error:nil];
        XCTAssertNotNil(database.db);
        [database.db inDatabase:^(GrowingFMDatabase *db) {
            db.maxBusyRetryTimeInterval = 0;
        }];

        int rc = sqlite3_open_v2(dbPath.UTF8String, &lockerDB, SQLITE_OPEN_READWRITE, NULL);
        XCTAssertEqual(rc, SQLITE_OK);
        rc = sqlite3_exec(lockerDB, "BEGIN EXCLUSIVE TRANSACTION;", NULL, NULL, NULL);
        XCTAssertEqual(rc, SQLITE_OK);

        __block BOOL transactionBlockExecuted = NO;
        [database.db inTransaction:^(GrowingFMDatabase *db, BOOL *rollback) {
            transactionBlockExecuted = YES;
        }];
        XCTAssertFalse(transactionBlockExecuted);

        BOOL inserted = [database insertEvents:@[self.customEventPersistence]];
        XCTAssertFalse(inserted);
        XCTAssertNotNil(database.lastError);
    } @finally {
        if (lockerDB) {
            sqlite3_exec(lockerDB, "ROLLBACK;", NULL, NULL, NULL);
            sqlite3_close(lockerDB);
        }
        [database.db close];
        [[NSFileManager defaultManager] removeItemAtPath:dbPath error:nil];
    }
}

- (void)testDatabaseEventIO {
    GrowingEventJSONDatabase *database = [GrowingEventJSONDatabase databaseWithPath:self.path error:nil];
    XCTAssertNotNil(database.db);

    // clear all events
    XCTAssertEqual(database.clearAllEvents, YES);

    GrowingCustomEvent *event = (GrowingCustomEvent *)(GrowingCustomEvent.builder.setEventName(@"custom")
                                                           .setAttributes(@{@"key": @"value"})
                                                           .setPlatform(@"platform")
                                                           .setPlatformVersion(@"20")
                                                           .setDeviceId([NSUUID UUID].UUIDString)
                                                           .setUserId(@"userId")
                                                           .setSessionId([NSUUID UUID].UUIDString)
                                                           .setTimestamp(1638857558209)
                                                           .setDomain(@"com.bundle.id")
                                                           .setUrlScheme(@"growing.xxxxxx")
                                                           .setAppState(GrowingAppStateForeground)
                                                           .setEventSequenceId(999)
                                                           .setNetworkState(@"5G")
                                                           .setScreenHeight(1334)
                                                           .setScreenWidth(750)
                                                           .setDeviceBrand(@"device brand")
                                                           .setDeviceModel(@"device model")
                                                           .setDeviceType(@"device type")
                                                           .setAppVersion(@"3.0.0")
                                                           .setAppName(@"Example")
                                                           .setLanguage(@"zh-Hans-CN")
                                                           .setLatitude(30.11)
                                                           .setLongitude(32.22)
                                                           .setSdkVersion(@"3.3.3")
                                                           .setUserKey(@"iPhone")
                                                           .setDataSourceId(@"1234567890")
                                                           .setTimezoneOffset(@"-480")
                                                           .build);
    NSString *uuid = [NSUUID UUID].UUIDString;
    GrowingEventJSONPersistence *persistenceIn = [GrowingEventJSONPersistence persistenceEventWithEvent:event
                                                                                                   uuid:uuid];
    // insert
    XCTAssertEqual([database insertEvent:persistenceIn], YES);

    NSInteger insertCount = 1;
    NSArray *array = [database
        getEventsByCount:5
               limitSize:1000000
                  policy:GrowingEventSendPolicyInstant | GrowingEventSendPolicyMobileData |
                         GrowingEventSendPolicyWiFi];  // 避免多线程情况下，刚好还有其他事件产生入库，这里数值设定大一点
    XCTAssertGreaterThanOrEqual(array.count, insertCount);

    GrowingEventJSONPersistence *persistenceOut;
    for (GrowingEventJSONPersistence *p in array) {
        if ([p.eventUUID isEqualToString:uuid]) {
            persistenceOut = p;
            break;
        }
    }
    XCTAssertNotNil(persistenceOut);

    NSDictionary *jsonObject = persistenceOut.toJSONObject;
    XCTAssertEqualObjects(event.platform ?: @"", jsonObject[@"platform"]);
    XCTAssertEqualObjects(event.platformVersion ?: @"", jsonObject[@"platformVersion"]);
    XCTAssertEqualObjects(event.deviceId ?: @"", jsonObject[@"deviceId"]);
    XCTAssertEqualObjects(event.userId ?: @"", jsonObject[@"userId"]);
    XCTAssertEqualObjects(event.sessionId ?: @"", jsonObject[@"sessionId"]);
    XCTAssertEqualObjects(event.eventType ?: @"", jsonObject[@"eventType"]);
    XCTAssertEqual(event.timestamp, ((NSNumber *)(jsonObject[@"timestamp"])).longLongValue);
    XCTAssertEqualObjects(event.domain ?: @"", jsonObject[@"domain"]);
    XCTAssertEqualObjects(event.urlScheme ?: @"", jsonObject[@"urlScheme"]);
    XCTAssertEqualObjects((event.appState == GrowingAppStateForeground ? @"FOREGROUND" : @"BACKGROUND"),
                          jsonObject[@"appState"]);
    XCTAssertEqual(event.eventSequenceId, ((NSNumber *)(jsonObject[@"eventSequenceId"])).longLongValue);
    // 3.2.0
    XCTAssertEqualObjects(event.networkState ?: @"", jsonObject[@"networkState"]);
    XCTAssertEqual(event.screenHeight, ((NSNumber *)(jsonObject[@"screenHeight"])).intValue);
    XCTAssertEqual(event.screenWidth, ((NSNumber *)(jsonObject[@"screenWidth"])).intValue);
    XCTAssertEqualObjects(event.deviceBrand ?: @"", jsonObject[@"deviceBrand"]);
    XCTAssertEqualObjects(event.deviceModel ?: @"", jsonObject[@"deviceModel"]);
    XCTAssertEqualObjects(event.deviceType ?: @"", jsonObject[@"deviceType"]);
    XCTAssertEqualObjects(event.appVersion ?: @"", jsonObject[@"appVersion"]);
    XCTAssertEqualObjects(event.appName ?: @"", jsonObject[@"appName"]);
    XCTAssertEqualObjects(event.language ?: @"", jsonObject[@"language"]);
    XCTAssertEqual(event.latitude, ((NSNumber *)(jsonObject[@"latitude"])).doubleValue);
    XCTAssertEqual(event.longitude, ((NSNumber *)(jsonObject[@"longitude"])).doubleValue);
    XCTAssertEqualObjects(event.sdkVersion ?: @"", jsonObject[@"sdkVersion"]);
    // 3.3.0
    XCTAssertEqualObjects(event.userKey ?: @"", jsonObject[@"userKey"]);
    // 3.5.0
    XCTAssertEqualObjects(event.dataSourceId ?: @"", jsonObject[@"dataSourceId"]);
    // CUSTOM
    XCTAssertEqualObjects(event.eventName ?: @"", jsonObject[@"eventName"]);
    XCTAssertEqualObjects(event.attributes ?: @{}, jsonObject[@"attributes"]);
    // 4.0.0
    XCTAssertEqualObjects(event.timezoneOffset ?: @"", jsonObject[@"timezoneOffset"]);
}

- (GrowingEventJSONPersistence *)customEventPersistence {
    GrowingCustomEvent *event = (GrowingCustomEvent *)(GrowingCustomEvent.builder.setSdkVersion(@"4.0.0").build);
    return [GrowingEventJSONPersistence persistenceEventWithEvent:event uuid:[NSUUID UUID].UUIDString];
}

- (GrowingEventJSONPersistence *)visitEventPersistence {
    GrowingVisitEvent *event = (GrowingVisitEvent *)(GrowingVisitEvent.builder.setSdkVersion(@"4.0.0").build);
    return [GrowingEventJSONPersistence persistenceEventWithEvent:event uuid:[NSUUID UUID].UUIDString];
}

@end
