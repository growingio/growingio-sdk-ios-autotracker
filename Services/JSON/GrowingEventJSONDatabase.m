//
//  GrowingEventJSONDatabase.m
//  GrowingAnalytics
//
//  Created by YoloMao on 2023/8/7.
//  Copyright (C) 2023 Beijing Yishu Technology Co., Ltd.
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

#import "Services/JSON/GrowingEventJSONDatabase.h"
#import "Services/Database/FMDB/GrowingFMDB.h"
#import "Services/Database/GrowingEventFMDatabase+Private.h"
#import "Services/JSON/GrowingEventJSONPersistence.h"

GrowingService(GrowingEventDatabaseService, GrowingEventJSONDatabase)

@implementation GrowingEventJSONDatabase

#pragma mark - Init

+ (Class)persistenceClass {
    return GrowingEventJSONPersistence.class;
}

#pragma mark - Private Methods

- (BOOL)initDB {
    NSString *sqlInit =
        @"CREATE TABLE IF NOT EXISTS namedcachetable("
        @"id INTEGER PRIMARY KEY,"
        @"name TEXT,"
        @"key TEXT,"
        @"value TEXT,"
        @"createAt INTEGER NOT NULL,"
        @"type TEXT,"
        @"sdkVersion TEXT,"
        @"policy INTEGER,"
        @"forceLoginPending INTEGER DEFAULT 0 NOT NULL);";
    NSString *sqlCreateIndex = @"CREATE INDEX IF NOT EXISTS namedcachetable_key ON namedcachetable (key);";
    return [self initDB:sqlInit createIndex:sqlCreateIndex];
}

- (id)eventDataFromResultSet:(GrowingFMResultSet *)set {
    return [set stringForColumn:@"value"];
}

@end
