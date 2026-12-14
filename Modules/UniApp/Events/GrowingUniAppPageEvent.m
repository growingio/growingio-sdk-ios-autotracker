//
//  GrowingUniAppPageEvent.m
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

#import "Modules/UniApp/Events/GrowingUniAppPageEvent.h"

@implementation GrowingUniAppPageEvent

- (instancetype)initWithBuilder:(GrowingBaseBuilder *)builder {
    if (self = [super initWithBuilder:builder]) {
        GrowingUniAppPageBuilder *subBuilder = (GrowingUniAppPageBuilder *)builder;
        _query = subBuilder.query;
        _protocolType = subBuilder.protocolType;
    }
    return self;
}

+ (GrowingUniAppPageBuilder *)builder {
    return [[GrowingUniAppPageBuilder alloc] init];
}

- (NSDictionary *)toDictionary {
    NSMutableDictionary *dataDictM = [NSMutableDictionary dictionaryWithDictionary:[super toDictionary]];
    dataDictM[@"query"] = self.query;
    dataDictM[@"protocolType"] = self.protocolType;
    return [dataDictM copy];
}

@end

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wincomplete-implementation"

@implementation GrowingUniAppPageBuilder

- (GrowingUniAppPageBuilder * (^)(NSString *_Nullable value))setQuery {
    return ^(NSString *_Nullable value) {
        self->_query = [value copy];
        return self;
    };
}

- (GrowingUniAppPageBuilder * (^)(NSString *_Nullable value))setProtocolType {
    return ^(NSString *_Nullable value) {
        self->_protocolType = [value copy];
        return self;
    };
}

- (GrowingBaseEvent *)build {
    return [[GrowingUniAppPageEvent alloc] initWithBuilder:self];
}

@end

#pragma clang diagnostic pop
