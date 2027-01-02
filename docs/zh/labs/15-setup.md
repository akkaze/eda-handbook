---
title: 环境搭建
description: 三条安装路线与逐条命令，装齐 Yosys、nextpnr、OpenROAD、KLayout 与 sky130 PDK，附目录约定、排错表和自检脚本。
---

# 环境搭建

后面两个实验要跑真实工具，所以先把环境装对。这一页的目标很具体：装完之后，你能在终端里敲出 `yosys -V`、`openroad -version` 并看到版本号，`$PDK_ROOT` 指向一个真实存在的 sky130 库目录。装环境是整本书里最容易放弃的一步，所以我们把路线、命令和排错都写全。

<figure markdown>
  ![开源 EDA 工具地图](../assets/figures/fig-tools.svg)
  <figcaption markdown="1">这一页要装的正是图里的全部工具：前端五个、后端六个、FPGA 三个。</figcaption>
</figure>

## 一、三条路线

| 路线 | 优点 | 代价 | 适合谁 |
| --- | --- | --- | --- |
| OSS CAD Suite 预编译包（推荐） | 一条命令装齐 yosys / nextpnr / openroad / verilator / klayout / gtkwave，版本之间互相匹配 | 二进制包，改不了源码；每个新终端要 `source` 一次 | 90% 的读者，尤其是第一次搭环境 |
| OpenROAD-flow-scripts（ORFS） | 附带 flow 脚本与 PDK 安装流程，`make` 一条命令跑完一个设计 | 首次构建耗时长、占空间大 | 想直接跑通 ASIC 流程、不想自己拼 Tcl（工具内嵌的脚本语言）的人 |
| 包管理器 / 源码编译 | 完全可控，能改源码、能装开发版 | 依赖多、版本冲突多，编译可能要一小时以上 | 要给工具提 PR、或需要在旧系统上定制的读者 |

本书的命令在三条路线上都能跑，但默认按 OSS CAD Suite 写。如果只做 FPGA 部分，前两条都行；如果要做实验一（一路跑到 GDS 版图文件），你需要第三条或第二条，因为要 OpenROAD（开源 ASIC 布局布线工具）与 PDK。

## 二、系统依赖

推荐 Ubuntu 22.04 LTS 或更新版本；Windows 用户用 WSL2（Windows Subsystem for Linux 2，Windows 上的 Linux 子系统）装同一个发行版即可。先装编译与运行依赖：

```bash
sudo apt update
sudo apt install -y build-essential clang bison flex libreadline-dev gawk \
  tcl-dev libffi-dev git graphviz xdot pkg-config python3 zlib1g-dev \
  libboost-system-dev libboost-python-dev libboost-filesystem-dev
# 这些包分四类用途：
#   build-essential / clang / bison / flex  → 编译器与语法分析器生成器（源码编译 Yosys 需要）
#   libreadline-dev / tcl-dev / libffi-dev  → Yosys 的命令行编辑、Tcl 脚本、外部调用
#   zlib1g-dev / libboost-*-dev             → 压缩库与 C++ 基础库（OpenROAD、nextpnr 依赖）
#   graphviz / xdot / pkg-config / python3  → 生成网表图、找库路径、跑脚本
```

装完不报错就是成功。如果某一行报 `Unable to locate package`，多半是发行版太旧，`libboost-python-dev` 在 22.04 之后的版本里可能叫 `libboost-python1.83-dev` 之类，按提示改成对应版本即可。

## 三、OSS CAD Suite（推荐）

从 GitHub 的 [YosysHQ/oss-cad-suite-build](https://github.com/YosysHQ/oss-cad-suite-build/releases) 下载对应平台的压缩包，Linux x86_64 的文件名形如 `oss-cad-suite-linux-x64-<日期>.tgz`：

```bash
mkdir -p ~/eda/tools && cd ~/eda/tools
# 把下载到的压缩包放到当前目录，然后解压（解压后是一个 oss-cad-suite/ 目录，约几个 GB）
tar -xzf oss-cad-suite-linux-x64-*.tgz

# 激活环境：把工具目录加进 PATH，并设置好 Tcl/Python 相关变量
source ~/eda/tools/oss-cad-suite/environment
# 想让新终端自动生效，追加到 shell 配置里
echo 'source ~/eda/tools/oss-cad-suite/environment' >> ~/.bashrc
```

然后逐条确认版本。命令能打印出版本号，就说明这一套工具可用：

```bash
yosys -V              # 期望：Yosys 0.4x 或 0.5x（版本号随发布变化）
nextpnr-ice40 --version   # 期望：打印 nextpnr 版本，并说明支持的架构
openroad -version     # 期望：OpenROAD v2.x 或更新
verilator --version   # 期望：Verilator 5.x
klayout -v            # 期望：KLayout 0.2x
gtkwave --version     # 期望：GTKWave 3.3.x（看波形用）
```

## 四、sky130 PDK

PDK（process design kit，工艺设计套件）是后端流程的“器件真相”：LEF 给出单元的形状与引脚位置，Liberty 给出时序与功耗模型，GDS 给出几何。开源可用的两个主流 PDK 是 sky130（SkyWater 的 130 nm 开源工艺）与 gf180，本书用 sky130。

```bash
mkdir -p ~/eda/pdk && cd ~/eda/pdk

# 方式 A：直接用 open_pdks 打包好的库（体积大，几个 GB，需要耐心）
git clone --depth 1 https://github.com/google/skywater-pdk
# 注意：google/skywater-pdk 是"源库仓库"，要变成 sky130A/ 这棵目录树还需要 open_pdks 构建；
# 很多发行版/教程直接分发构建好的 sky130A 目录，效果一样

# 方式 B（推荐）：让 ORFS 代劳，它会把 open_pdks 与 sky130 一起装到它的目录下
cd ~/eda/designs
git clone --depth 1 https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts
cd OpenROAD-flow-scripts
make pdk          # 下载并构建 PDK；首次执行会花很久，中途中断就重跑
```

设置两个环境变量，然后验证目录结构：

```bash
export PDK_ROOT=$HOME/eda/pdk      # 指向"包含 sky130A/ 的那一层目录"
export PDK=sky130hd                # PDK 变体名，ORFS 里叫 platform 名（sky130 的高密度库）

# 验证：下面三个目录都应该存在
ls $PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lib/   # 期望：sky130_fd_sc_hd__tt_025C_1v80.lib 等
ls $PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lef/   # 期望：sky130_fd_sc_hd.lef 与 __nom.tlef
ls $PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/gds/   # 期望：各标准单元的 .gds
```

!!! warning "PDK 的路径约定别猜"
    `PDK_ROOT` 指向的是**上一层**：实际文件在 `$PDK_ROOT/sky130A/libs.ref/...`。很多“找不到 .lib”的报错都是因为把它指到了 `sky130A` 里面，或者指到了 clone 下来的仓库根目录。另外 `PDK=sky130hd` 与目录名 `sky130A` 不是一回事：前者是 ORFS 的库变体名，后者是 open_pdks 的输出目录。

## 五、目录约定

本书假定你把所有东西放在 `~/eda/` 下，这样命令里的路径可以照抄：

```bash
tree -L 2 ~/eda
# 期望看到类似下面的结构（tools 与 pdk 的下一层按你的安装方式略有不同）
# ~/eda
# ├── tools
# │   └── oss-cad-suite
# ├── pdk
# │   ├── sky130A
# │   └── sky130B
# ├── designs
# │   └── OpenROAD-flow-scripts
# └── labs
#     └── and_or
```

实验的产物一律放进 `~/eda/labs/and_or/`，与工具、PDK 分开，删库重装工具时不会连带删掉你的实验记录。

## 六、常见问题

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| `yosys: command not found` | 没 `source environment`，或新开的终端没继承 PATH | 重新 `source ~/eda/tools/oss-cad-suite/environment`；确认已写进 `~/.bashrc` |
| `ImportError` / python 版本冲突 | conda 或 pyenv 的 python 抢在了 oss-cad-suite 前面 | 新终端里先 `source environment`，不要同时 `conda activate`；或 `which python3` 确认指向 |
| `Error: cannot open liberty file` | `PDK_ROOT` 未设置或指错层级 | 用 `echo $PDK_ROOT` 与 `ls $PDK_ROOT/sky130A` 双向确认 |
| OpenROAD 被系统杀掉（OOM，out of memory，内存耗尽） | WSL2 默认内存上限约为宿主的一半（$M_{\max} \approx 0.5\,M_{\text{host}}$），大设计会吃满 | 在 Windows 用户目录建 `.wslconfig`，写 `[wsl2]` 与 `memory=16GB`，然后 `wsl --shutdown` 重启 |
| `--gui` 或 KLayout（开源版图查看与编辑工具）打不开窗口 | 没有图形服务器 | Windows 11 用 WSLg（默认可用）；Windows 10 装 VcXsrv 并 `export DISPLAY=:0` |
| 源码编译报缺少 `libboost` | 系统库版本与工具要求不匹配 | 优先用 OSS CAD Suite 预编译包；确实要编译就按目标项目的 README 对齐 Ubuntu 版本 |

!!! tip "把环境变量集中到一个文件"
    与其记四条 `export`，不如建一个 `~/eda/env.sh`：里面写 `source ~/eda/tools/oss-cad-suite/environment`、`export PDK_ROOT=...`、`export PDK=...`。之后每个新终端只敲 `. ~/eda/env.sh` 一句，实验一与实验二的所有命令就都能照抄。

## 七、自检脚本

把下面整段复制进终端（或存成 `~/eda/check.sh` 再 `bash ~/eda/check.sh`），它会依次打印各工具版本并给出 OK：

```bash
#!/usr/bin/env bash
# EDA 环境自检：打印版本 + 检查 PDK 目录，最后打印 OK
set -u
echo "== 工具版本 =="
yosys -V                 || echo "  !! yosys 缺失"
nextpnr-ice40 --version  || echo "  !! nextpnr-ice40 缺失"
openroad -version        || echo "  !! openroad 缺失"
verilator --version      || echo "  !! verilator 缺失"
iverilog -V 2>&1 | head -1 || echo "  !! iverilog 缺失"
klayout -v               || echo "  !! klayout 缺失"

echo "== PDK =="
echo "PDK_ROOT=${PDK_ROOT:-<未设置>}"
if [ -d "${PDK_ROOT:-/nonexistent}/sky130A/libs.ref" ]; then
  echo "  sky130A 库目录存在"
else
  echo "  !! 未找到 \$PDK_ROOT/sky130A/libs.ref"
fi

echo "== 结果 =="
echo OK
```

如果每一行都打印出版本号、PDK 那一段显示“存在”，你就有资格进入下一个实验了。**注意 `source environment` 只对当前终端有效**，新开一个窗口后自检脚本报 `command not found` 属于正常现象，重新 source 即可。

## 下一步

环境就绪。去 [5.2 实验一：4 行 RTL 跑到 GDS](16-lab-rtl2gds.md) 把那个 `and_or` 一路做到版图，看看你的机器上究竟会生成哪些文件。
