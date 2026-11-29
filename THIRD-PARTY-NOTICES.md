# Third-Party Notices

Canker 以 [MIT](LICENSE) 发布。

## qzz0518/Charker — MIT

Canker 基于 [Charker](https://github.com/qzz0518/Charker) 开发：

- `Packages/ChargerKit/Sources/A2687Protocol/` 与 `Packages/ChargerKit/Tests/A2687ProtocolTests/` 直接取自 Charker 的同名模块（未改动）。
- `EnergyHistory.swift`、`CoverTransferSession.swift` 及其测试取自 Charker（仅把界面文字改为英文、修正一个依赖当前日期的测试）。
- `BLEChargerLink.swift` 的会话流程与屏保推送适配、`AnkerAccountClient.swift` 的登录流程移植自 Charker 的 `ChargerSession` / `CoverTransferAdapter` / `AnkerAccountClient`。
- 首页的产品模型同 Charker，见下文「产品 3D 模型与贴图」。

```
MIT License

Copyright (c) 2026 qzz0518

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

以下是 Charker 自身引用、且随上述代码一并带入本项目的上游来源（原文转载自 Charker 的 THIRD-PARTY-NOTICES.md）：

### flip-dots/SolixBLE — MIT

固定提交 `bb2d39822458108f2f98232195b83c489d4531b5`。

`Tests/A2687ProtocolTests/Fixtures.swift` 中的协商报文取自该仓库 `tests/const.py` 的
`NEGOTIATION_RESPONSES_PRIME`（作者用自己的 Anker Prime 160W 录制），仅作为测试向量使用。

```
MIT License

Copyright (c) 2025 Harvey Lelliott

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### Hyper-Beast/Anker_Prime_160W_WebBLE — 无显式许可证

固定提交 `ad4355d8ea7630070059637f84c4ad245ac601b0`。

**只引用协议事实**（GATT UUID、opcode 语义、TLV 类型前缀、线材/充电协议编码表、
端口结构布局）。未复制其 JavaScript、HTML、图片或任何 UI 资产。

### atc1441/Anker_Prime_BLE_hacking — 无显式许可证

固定提交 `7d0d5a0cb2ae37f66d0be2f4af4ff53dd405e962`。

目标设备是 A1340 移动电源，协议与 A2687 无关。仅作为「Anker Prime 家族存在多代加密行为」
的背景，未使用其任何内容。


### thomluther/anker-solix-api — MIT

固定提交 `daa6e3a4f1c7c3234c9ebabd7ab5c9312cd48009`。

仅引用账号区域、HTTP 接口与 MQTT 凭据结构等协议事实；未复制其 Python 实现。

```
MIT License

Copyright (c) 2024 thomluther

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## 产品 3D 模型与贴图（App/Canker/Model3D/Assets/）— 不在 MIT 许可范围内

与 Charker 相同，首页使用 Anker 官方的 A2687 产品模型：

- `A2687.usdz`：由 Charker 仓库中的 `Resources/Model3D/A2687.glb` 经 `Scripts/glb2usdz` 转换而来（解码 Draco、重命名屏幕与玻璃节点、打包贴图）。
- `A2687.hdr`：Charker 仓库中的同名环境光照贴图。
- `decal-*.png`：从同一模型中导出的印刷贴花（带透明通道）。

Charker 注明这些文件来自 Anker 官方商品页（anker.com/products/a2687），版权归 Anker Innovations 所有，
在非官方伴侣应用中仅用于标识和展示其对应的实体产品。本项目与 Anker 无关联、未获其背书。
这些文件**不受本项目 MIT 许可证覆盖**；如需再分发或用于其他用途，请自行取得权利人许可。

## 模型转换工具的依赖（仅用于 `Scripts/glb2usdz`，不随应用分发）

`Scripts/glb2usdz/Sources/CharkerDraco/` 取自 Charker（MIT），它本身改编自 GLTFKit2 的 Draco 示例插件。

### GLTFKit2 0.5.15 — MIT

Copyright (c) 2021 Warren Moore

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.

`Sources/CharkerDraco/CharkerDraco.mm` 的解码适配器基于 GLTFKit2 仓库中的
MIT-licensed `SampleDracoPlugin.mm`，并缩减为产品模型使用的三角网格路径。

### DracoSwift 1.5.7 / Google Draco — Apache License 2.0

DracoSwift 采用与 Google Draco 相同的 Apache License 2.0。本应用使用其原生
XCFramework 解码 `KHR_draco_mesh_compression`，不再分发网页端 Draco 解码器。
完整 Apache License 2.0 文本位于
`Resources/Licenses/Draco-Apache-2.0.txt`，并随 App 一同分发。

Copyright 2016 The Draco Authors

Licensed under the Apache License, Version 2.0 (the "License"); you may not use
this file except in compliance with the License. You may obtain a copy of the
License at:

https://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software distributed
under the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR
CONDITIONS OF ANY KIND, either express or implied. See the License for the
specific language governing permissions and limitations under the License.

## 商标

Anker、Anker Prime 为 Anker Innovations 的商标。Canker 与其无关联、未获其背书。产品 3D 模型及其贴图属于 Anker，见上文。
