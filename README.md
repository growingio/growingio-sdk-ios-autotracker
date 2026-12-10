GrowingIO Autotracker
======
![GrowingIO](https://www.growingio.com/vassets/images/home_v3/gio-logo-primary.svg)  
[![CI](https://github.com/growingio/growingio-sdk-ios-autotracker/workflows/CI/badge.svg)](https://github.com/growingio/growingio-sdk-ios-autotracker/actions)
[![codecov](https://codecov.io/gh/growingio/growingio-sdk-ios-autotracker/branch/master/graph/badge.svg?token=L8N62ZKPJI)](https://codecov.io/gh/growingio/growingio-sdk-ios-autotracker)
[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fgrowingio%2Fgrowingio-sdk-ios-autotracker%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/growingio/growingio-sdk-ios-autotracker)
[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fgrowingio%2Fgrowingio-sdk-ios-autotracker%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/growingio/growingio-sdk-ios-autotracker)
[![License](https://img.shields.io/github/license/growingio/growingio-sdk-ios-autotracker)](https://github.com/growingio/growingio-sdk-ios-autotracker/blob/master/LICENSE)

## GrowingIO简介
创立于 2015 年，GrowingIO 是国内领先的一站式数据增长引擎方案服务商，属 StartDT 奇点云集团旗下品牌。**以数据智能分析为核心，GrowingIO 通过构建客户数据平台，打造增长营销闭环**，帮助企业提升数据驱动能力，赋能商业决策、实现业务增长。   
GrowingIO 专注于零售、电商、保险、酒旅航司、教育、内容社区等行业，成立以来，累计服务超过 1500 家企业级客户，获得 LVMH 集团、百事、达能、老佛爷百货、戴尔、lululemon、美素佳儿、宜家、乐高、美的、海尔、安踏、汉光百货、中原地产、上汽集团、广汽蔚来、理想汽车、招商仁和人寿、飞鹤、红星美凯龙、东方航空、滴滴、新东方、喜茶、每日优鲜、奈雪的茶、永辉超市等客户的青睐。

## SDK 简介
**GrowingIO Autotracker** 具备自动采集基本的用户行为事件，比如访问和行为数据等。目前支持代码埋点、无埋点、可视化圈选、热图等功能。

## 集成

### Swift Package Manager

在 Xcode 中选择 **File > Add Package Dependencies...**，添加以下仓库地址：

```
https://github.com/growingio/growingio-sdk-ios-autotracker.git
```

按需选择 `GrowingAutotracker`（埋点 + 无埋点）或 `GrowingTracker`（纯埋点）product，可选模块对应的 product 请参见 [Package.swift](Package.swift)。

### XCFramework

从 [GitHub Releases](https://github.com/growingio/growingio-sdk-ios-autotracker/releases) 下载对应版本的 XCFramework 压缩包。

### CocoaPods

CocoaPods Trunk 已停止接受新版本，本仓库不再向 CocoaPods 发布新版本。已发布的历史版本不受影响；需要升级的项目请使用 Swift Package Manager 或 XCFramework。

更多集成说明请参见[集成文档](https://growingio.github.io/growingio-sdk-docs/docs/ios/Introduce)。

## License
```
Copyright (C) 2024 Beijing Yishu Technology Co., Ltd.

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

   http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
```
