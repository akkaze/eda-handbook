# EDA 入门手册 · An EDA Handbook

从一行 RTL 到一块芯片：面向中文读者的 EDA（电子设计自动化）全流程教程与概念手册，全部示例可在开源工具链（Yosys / OpenROAD / nextpnr 等）上跑通。

站点：<https://akkaze.github.io/eda-handbook/>

## 这本书讲什么

- **第一部分 · 认识 EDA**：EDA 在自动化什么、七阶段流程、开源工具版图；
- **第二部分 · 前端**：RTL 可综合子集、仿真与验证、逻辑综合（AIG 与工艺映射）、形式等价检查；
- **第三部分 · 后端**：工艺库与 PDK、布局规划与布局、时钟树与时序分析、布线、签核；
- **第四部分 · FPGA**：LUT 与可配置互连、用 nextpnr 走完整流程；
- **第五部分 · 动手实验**：环境搭建、四行 RTL 跑到 GDS、读时序报告并修违例；
- **第六部分 · 概念手册**：网表、Liberty、slack、CPPR、HPWL、DRC、LVS 等词条的图文速查。

全书共 17 篇正文，中文在根路径，英文在 `/en/`。

## 本地构建

需要 Python 3.9+ 与 [Typst](https://typst.app/) 0.13+（插图由 Typst 编译，首次会联网拉取 `fletcher` 与 `cetz` 包）。

```bash
pip install -r requirements.txt          # 或 uv pip install -r requirements.txt
scripts/build.sh                          # 生成插图 + 构建站点到 site/
scripts/build.sh --figures                # 只重新生成插图
mkdocs serve                              # 本地预览 http://127.0.0.1:8000
```

插图全部是 `figures/*.typ`：节点-连线类图用 [fletcher](https://typst.app/universe/package/fletcher)，波形、包围盒这类自由几何用 [CeTZ](https://typst.app/universe/package/cetz)，公共配色与组件在 `figures/style.typ`。`scripts/build.sh` 把编译出的 SVG 复制到 `docs/zh/assets/figures` 与 `docs/en/assets/figures`；SVG 一并提交，因此 CI 只需要跑 `mkdocs build`。

## 目录结构

```
docs/
  assets/            共用的样式、字体、MathJax 配置
  zh/                中文（站点根路径）
    index.md
    intro/ frontend/ backend/ fpga/ labs/
    concepts.md
    assets/figures/  由 figures/*.typ 编译而来
  en/                英文（/en/）
figures/
  style.typ          配色与卡片/面板/箭头组件
  fig-*.typ          每张图一个文件
scripts/build.sh     Typst 编译 + mkdocs 构建
mkdocs.yml           导航与主题配置（双语 i18n）
```

## 许可

- 正文：[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/deed.zh)
- 代码示例：[MIT](https://opensource.org/licenses/MIT)

## English

An EDA handbook in Chinese and English: what EDA automates, the full RTL-to-GDSII flow, the FPGA path, three hands-on labs, and a concept manual. Built with MkDocs Material; run `scripts/build.sh` then `mkdocs serve`.
