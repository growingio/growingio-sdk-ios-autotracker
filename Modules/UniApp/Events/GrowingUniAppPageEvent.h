//
//  GrowingUniAppPageEvent.h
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

#import "GrowingTrackerCore/Event/Autotrack/GrowingPageEvent.h"

NS_ASSUME_NONNULL_BEGIN

@class GrowingUniAppPageBuilder;

/// UniMP 桥接页面事件，扩展 protocolType 与 query 字段。
@interface GrowingUniAppPageEvent : GrowingPageEvent

@property (nonatomic, copy, readonly, nullable) NSString *protocolType;
@property (nonatomic, copy, readonly, nullable) NSString *query;

+ (GrowingUniAppPageBuilder *)builder;

@end

@interface GrowingUniAppPageBuilder : GrowingPageBuilder

@property (nonatomic, copy, readonly, nullable) NSString *protocolType;
@property (nonatomic, copy, readonly, nullable) NSString *query;

- (GrowingUniAppPageBuilder * (^)(NSString *_Nullable value))setQuery;
- (GrowingUniAppPageBuilder * (^)(NSString *_Nullable value))setProtocolType;

- (GrowingUniAppPageBuilder * (^)(NSString *value))setPath;
- (GrowingUniAppPageBuilder * (^)(NSString *value))setOrientation;
- (GrowingUniAppPageBuilder * (^)(NSString *_Nullable value))setTitle;
- (GrowingUniAppPageBuilder * (^)(NSString *_Nullable value))setReferralPage;
- (GrowingUniAppPageBuilder * (^)(NSDictionary<NSString *, NSObject *> *_Nullable value))setAttributes;
- (GrowingUniAppPageBuilder * (^)(long long value))setTimestamp;
- (GrowingUniAppPageBuilder * (^)(NSString *value))setDomain;
- (GrowingUniAppPageBuilder * (^)(GrowingEventScene value))setScene;

@end

NS_ASSUME_NONNULL_END
