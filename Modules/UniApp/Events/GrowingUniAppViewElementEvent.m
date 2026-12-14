//
//  GrowingUniAppViewElementEvent.m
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

#import "Modules/UniApp/Events/GrowingUniAppViewElementEvent.h"

@implementation GrowingUniAppViewElementEvent

- (instancetype)initWithBuilder:(GrowingBaseBuilder *)builder {
    if (self = [super initWithBuilder:builder]) {
        GrowingUniAppViewElementBuilder *subBuilder = (GrowingUniAppViewElementBuilder *)builder;
        _query = subBuilder.query;
        _hyperlink = subBuilder.hyperlink;
    }
    return self;
}

+ (GrowingUniAppViewElementBuilder *)builder {
    return [[GrowingUniAppViewElementBuilder alloc] init];
}

- (NSDictionary *)toDictionary {
    NSMutableDictionary *dataDictM = [NSMutableDictionary dictionaryWithDictionary:[super toDictionary]];
    dataDictM[@"query"] = self.query;
    dataDictM[@"hyperlink"] = self.hyperlink;
    return [dataDictM copy];
}

@end

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wincomplete-implementation"

@implementation GrowingUniAppViewElementBuilder

- (GrowingUniAppViewElementBuilder * (^)(NSString *_Nullable value))setQuery {
    return ^(NSString *_Nullable value) {
        self->_query = [value copy];
        return self;
    };
}

- (GrowingUniAppViewElementBuilder * (^)(NSString *_Nullable value))setHyperlink {
    return ^(NSString *_Nullable value) {
        self->_hyperlink = [value copy];
        return self;
    };
}

- (GrowingBaseEvent *)build {
    return [[GrowingUniAppViewElementEvent alloc] initWithBuilder:self];
}

@end

#pragma clang diagnostic pop
