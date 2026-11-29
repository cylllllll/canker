# Third-Party Notices

Canker 以 [MIT](LICENSE) 发布。

## qzz0518/Charker — MIT

Canker 基于 [Charker](https://github.com/qzz0518/Charker) 开发：

- `Packages/ChargerKit/Sources/A2687Protocol/` 与 `Packages/ChargerKit/Tests/A2687ProtocolTests/` 直接取自 Charker 的同名模块（未改动）。
- `BLEChargerLink.swift` 的会话流程、`AnkerAccountClient.swift` 的登录流程移植自 Charker 的 `ChargerSession` / `AnkerAccountClient`。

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

## 商标

Anker、Anker Prime 为 Anker Innovations 的商标。Canker 与其无关联、未获其背书。本仓库不包含 Anker 的商标图形、产品图片或 3D 模型。
