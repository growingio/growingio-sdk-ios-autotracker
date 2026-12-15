//
//  GrowingUniAppViewElementEvent.h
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

#import "GrowingTrackerCore/Event/Autotrack/GrowingViewElementEvent.h"

NS_ASSUME_NONNULL_BEGIN

@class GrowingUniAppViewElementBuilder;

/// UniMP 桥接元素交互事件（VIEW_CLICK / VIEW_CHANGE），扩展 hyperlink 与 query 字段。
@interface GrowingUniAppViewElementEvent : GrowingViewElementEvent

@property (nonatomic, copy, readonly, nullable) NSString *hyperlink;
@property (nonatomic, copy, readonly, nullable) NSString *query;

+ (GrowingUniAppViewElementBuilder *)builder;

@end

@interface GrowingUniAppViewElementBuilder : GrowingViewElementBuilder

@property (nonatomic, copy, readonly, nullable) NSString *hyperlink;
@property (nonatomic, copy, readonly, nullable) NSString *query;

- (GrowingUniAppViewElementBuilder * (^)(NSString *_Nullable value))setQuery;
- (GrowingUniAppViewElementBuilder * (^)(NSString *_Nullable value))setHyperlink;

- (GrowingUniAppViewElementBuilder * (^)(NSString *value))setEventType;
- (GrowingUniAppViewElementBuilder * (^)(NSString *value))setPath;
- (GrowingUniAppViewElementBuilder * (^)(NSString *_Nullable value))setTextValue;
- (GrowingUniAppViewElementBuilder * (^)(NSString *value))setXpath;
- (GrowingUniAppViewElementBuilder * (^)(NSString *_Nullable value))setXcontent;
- (GrowingUniAppViewElementBuilder * (^)(int value))setIndex;
- (GrowingUniAppViewElementBuilder * (^)(NSString *value))setDomain;
- (GrowingUniAppViewElementBuilder * (^)(long long value))setTimestamp;
- (GrowingUniAppViewElementBuilder * (^)(GrowingEventScene value))setScene;
- (GrowingUniAppViewElementBuilder * (^)(NSDictionary<NSString *, NSObject *> *_Nullable value))setAttributes;

@end

NS_ASSUME_NONNULL_END
