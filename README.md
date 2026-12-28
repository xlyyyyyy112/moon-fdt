# MoonFDT

用 MoonBit 读取和写入扁平设备树，离线应用二进制设备树补丁，并检查合并前后的差异。库的编解码和叠加逻辑可在 JS、Wasm GC 等 MoonBit 后端使用。命令行在 Node.js 上运行。

## 安装库

在已有 MoonBit 项目中执行 `moon add xlyyyyyy112/moon-fdt@0.1.0`。以下仓库示例使用 moonc 1.0.0-rc3 和 Node.js，运行前可用 `moon version --all` 查看工具链。

## 构建和运行

在 MoonBit 1.0 RC 工具链和 Node.js 环境中执行：

```sh
moon build --target js
node _build/js/debug/build/cmd/fdt/fdt.js --help
```

在安装 `device-tree-compiler` 的 Linux 或 WSL 中运行样例：

```sh
dtc -@ -I dts -O dtb -o base.dtb tests/fixtures/base.dts
dtc -@ -I dts -O dtb -o first.dtbo tests/fixtures/first.dts
dtc -@ -I dts -O dtb -o second.dtbo tests/fixtures/second.dts
node _build/js/debug/build/cmd/fdt/fdt.js overlay base.dtb merged.dtb first.dtbo second.dtbo
node _build/js/debug/build/cmd/fdt/fdt.js get merged.dtb /bus/sensor@20 threshold cells
node _build/js/debug/build/cmd/fdt/fdt.js diff base.dtb merged.dtb
```

`get` 输出 `[42]`。第二份补丁用第一份补丁引入的符号找到设备。CLI 生成新文件时使用独占创建，若目标已经存在会退出。

## 适用场景

板卡配置交付前，可以在 CI 中比较两份二进制设备树，用 JSON 规则复查设备地址、属性值和资源引用，再用 `apply` 重放已审查的差异。同属 MoonBit 生态的 [dtbscope](https://mooncakes.io/docs/noweizongqing/dtbscope@0.3.1) 提供 DTS 编译、DTB 检查和 overlay 能力。MoonFDT 的主要使用路径是合并后的配置审计与差异复核。

## 库接口

从 GitHub 下载源码后，用 `moon check` 对照生成的 `pkg.generated.mbti` 查看公开接口。主要接口包括：

- `decode` 和 `encode` 读取和写入设备树，保留原始属性字节、启动 CPU 编号及保留内存表。
- `apply_overlay` 返回一棵新树，可以叠加多个补丁。失败时调用方仍可访问原来的两棵树。
- `diff` 输出稳定排序的节点和属性差异。比较 DTB 元数据时也可使用 `Tree::json`。
- `Tree::resolve_alias`、`Tree::compatible_nodes` 和 `Tree::phandles` 支持定位设备。
- `Tree::regions`、`Tree::ranges` 和 `Tree::translate` 用于读取常见总线的地址和长度。

## 合并结果核验

`check` 输出常见格式与引用问题，`links` 展示时钟、复位、电源域等资源依赖。`verify` 用显式 JSON 检查合同验收硬件变化，可参考 [样例检查合同](tests/fixtures/contract.json)。
`inspect` 和 `import` 提供保留原始属性及元数据的 JSON 往返。`diff` 的输出可以通过 `apply` 重放，重放前会逐项核对旧值。
`dts` 导出属性字节不变的 DTS 文本。导入文本时使用 `dtc`，传递启动 CPU 编号可使用 `dtc -b`。

## 互操作测试

```sh
moon fmt --check
moon test --target js --deny-warn
moon test --target wasm-gc --deny-warn
moon build --target js --deny-warn
python3 -B scripts/interop.py
python3 -B scripts/interop.py --qemu
python3 -B scripts/wire_cases.py
python3 -B scripts/overlay_cases.py
```

互操作脚本从 DTS 生成样本，用 `fdtoverlay` 计算预期结果，比较两套工具得到的树、属性字节与保留内存表。`--qemu` 另从 `qemu-system-riscv64` 导出 virt 设备树。

## 基准实验

`python3 -B scripts/benchmark.py` 生成多种规模的设备树，对比 MoonFDT 与 `fdtoverlay` 的合并结果及命令端到端耗时。[本地结果](benchmark-results.json) 包含进程启动和文件读写。

## 兼容范围

- DTB 编码输出 v17。读取 v17 及符合 v17 兼容布局的后续版本。输入深度限制为 256 层，CLI 单个文件限制为 64 MiB。
- 覆盖编译后的 DTBO 分片、按路径或 phandle 定位、外部和本地引用重定位，以及跨补丁符号。DTS 文本编译由 `dtc` 提供。
- 地址转换接口支持每个地址或长度字段最多两个 32 位单元。其他地址格式的属性可作为原始字节访问。
- `memory` 报告 DTB 中可确定的静态内存区间，遇到启用且只有 `size` 的动态预留项时返回节点路径。若节点同时提供 `reg` 和 `size`，以 `reg` 为准。

项目采用 Apache-2.0。协议资料见 [Devicetree 规范](https://devicetree-org.github.io/devicetree-specification/)，互操作参照 [DTC 工具集](https://qemu.googlesource.com/dtc/)。
