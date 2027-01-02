---
title: "签核：交付清单与最后复核"
description: "Tapeout Checklist 的人工复核项、交给晶圆厂的交付清单、命令行跑一遍 DRC / LVS / STA、返工代价随阶段上升，以及 FPGA 为什么没有这条链。"
---

# 签核：交付清单与最后复核

工具全绿之后还有一遍人看的东西，因为工具只回答「规则有没有过」，不回答「交付是不是对的」：

- **版本号对齐**：RTL / 网表 / Liberty（单元时序与功耗模型）/ LEF（library exchange format，单元与工艺的抽象视图）/ rule deck（PDK 给的规则文件集）/ EDA 工具版本，全部记在交付记录里，缺一项就说不清这份 GDS 是哪套输入生成的；
- **RC tech file（提取用的工艺电学参数表）与 SPEF（standard parasitic exchange format，寄生参数的标准文本格式）**：tech file 与该工艺一致，SPEF 覆盖全部 corner、无 short、反标时没有 warning；
- **STA log**：没有 unconstrained path、没有异常 silence，SPEF 反标成功（log 里能看到读取的网数）；
- **IR / EM log**：没有遗漏的电源域，toggle rate（信号翻转率，功耗与 IR 计算的活动率输入）与 spec 相符（活动率填错，功耗与 IR 结论一起错）；
- **DRC waiver**：每一条都有 Foundry 的书面确认，与 waiver 文件一一对应；
- **LVS soft check**：结果与预期一致（soft check 会放行一些「已知可接受」的差异，放行的理由要写下来）；
- **特殊 IP 的 vendor checklist**：SRAM、PLL、IO、模拟模块各有自己的交付要求，逐条对照。

<figure markdown>
  ![DFM 与良率](../../assets/figures/signoff/signoff-08-dfm-yield.webp)
  <figcaption markdown="1">DFM 处理的是概率问题而不是规则问题：DRC 清零只代表不违规，不代表每一颗芯片都能用。</figcaption>
</figure>

- 四个良率杀手：天线效应、金属密度不足（CMP，chemical mechanical polishing，化学机械抛光不均）、窄缺口与窄线条（光刻断线）、密集通孔（电阻偏高、可靠性下降）。
- 三条补救：插二极管或跳线泄放电荷、加 dummy 金属（不接任何网络的填充图形）补齐密度、加宽关键线条并增加冗余通孔。
- 良率随缺陷密度与 die 面积下降——die 越大，良率越低。

<figure markdown>
  ![Tapeout Checklist：全绿之后的人工复核](../../assets/figures/signoff/signoff-13-tapeout-checklist.webp)
  <figcaption markdown="1">工具只查它知道的规则，封装、版本、交付对象与边界条件要靠人核对。</figcaption>
</figure>

- 清单含：GDSII 版本与 checksum、DRC/LVS 清零并归档、各 corner slack 全正、IR drop 与 EM 在预算内、天线与 XOR 逐项确认、电源地 pad 与封装引脚一致、金属密度与 fill 覆盖达标、LEC 通过，以及流片相关方书面确认。
- 核对重点：数据一致（同一套网表、寄生、约束）、corner 齐全（工艺电压温度与模式无遗漏）、可复现（脚本化、结果可追溯）。
- 交付清单：最终 GDSII、网表、约束、时序与物理验证报告、版图说明。

## 交付清单

签核通过后打包交给晶圆厂或下游团队，一份完整交付通常包含：

| 交付物 | 内容 | 备注 |
| --- | --- | --- |
| GDSII / OASIS | 完整版图 | 唯一的「物理真相」 |
| 门级网表 | `.v` | 与 GDS 一一对应，供 LVS 复核 |
| `.lib` / `.lef` | 时序模型与抽象视图 | 供上层集成使用 |
| SPEF | 寄生参数 | 供系统级 STA 复算 |
| SDC | 约束 | 与时序报告配套 |
| 报告集 | DRC/LVS/STA/IR/EM/antenna | 每份都要有工具版本与 corner |
| README / 版本记录 | 芯片名、工艺、面积、频率、已知问题 | 半年后你会感谢自己 |

## 跑一遍签核
```bash
# 1. DRC：用 KLayout 批处理跑规则脚本；期望最后打印 "no errors" 或违例数为 0
#    规则文件路径随 PDK 版本变化，先用 ls 确认
klayout -b -r "$PDK_ROOT/sky130A/libs.tech/klayout/drc/sky130A.lydrc" \
        -rd input=layout.gds -rd report=drc.lyrdb

# 2. LVS：版图提取网表 vs 源网表；期望输出 "Circuits match uniquely"
#    两个 .spice 文件与 setup 脚本的名字按你的导出方式替换
netgen -batch lvs "layout.spice and_or" "netlist.spice and_or" \
       "$PDK_ROOT/sky130A/libs.tech/netgen/sky130A_setup.tcl" lvs.rpt

# 3. signoff STA：读 SPEF 后再报一次，脚本里含多 corner 与 OCV 设置
sta signoff.tcl     # 期望最后打印 worst slack >= 0 且 TNS = 0

# 4. 存档：把每份报告与工具版本一起留下
openroad -version > reports/tool_versions.txt

```

真实流程里这三步由脚本串联，参数从配置文件读入；上面把关键参数显式写出来，一是方便你替换，二是让你看清「签核依赖哪些输入」。

## 返工越晚越贵

同一个错误，在不同阶段发现的代价完全不同：布局阶段改一行脚本，几秒钟重跑；布线阶段可能要重跑几小时；流片之后要改掩膜，代价从「工时」变成「金钱 + 数月」；芯片回来才发现，代价是整批报废。

这就是为什么签核流程要独立于 PnR（place and route，布局布线）工具，且不允许「我觉得应该没问题」。

!!! warning "签核不是走过场"
    把签核当成「最后点一下按钮」是项目里最常见的失误。签核报告必须有人读：违例是被修掉了，还是被 waive（豁免）掉了？waive 的理由有没有写进版本记录？这两件事决定了一颗芯片是「通过签核」还是「看起来通过签核」。

<figure markdown>
  ![后端时间都花在哪](../../assets/figures/flow/flow-03-time-share.webp)
  <figcaption markdown="1">后端时间的大头在布局布线与时序收敛，签核占比小却最容易返工。</figcaption>
</figure>

- 示意占比：布局与布线 35%、时序优化与收敛 25%、物理验证（DRC/LVS）18%、寄生提取与仿真 14%、功耗与完整性签核 8%。
- 前两项合计六成——所以「跑得快」和「改得动」比「签核脚本多」更值钱（数字随项目与工艺变化，只作量级参考）。

## FPGA 与 nextpnr：没有这条链

把上面十五项搬到 FPGA 上，会有一大半无处落脚：布线资源出厂时已经固定并预先表征，所以没有「每设计不同的几何」，也就没有 PEX（parasitic extraction，寄生提取）；没有掩膜，所以没有 DRC/LVS/GDSII；没有自建电源网格，所以没有 IR/EM。

nextpnr 意义上的「签核」只剩三件事：

1. **时序收敛**：`--freq` 指定的频率下 setup/hold 干净，报告里没有负 slack；
2. **资源与拥塞**：逻辑/寄存器/BRAM（block RAM，FPGA 内嵌的存储块）/DSP 不溢出，布线没有未布通的网络，拥塞报告没有异常；
3. **比特流生成**：`icepack`（iCE40）或 `ecppack`（ECP5）把布线结果打成可烧录的比特流，这一步相当于「交付」。

这条岔路本身值得单独走一遍，见 [4.1 FPGA 与 ASIC](../../fpga/fpga-basics/01-inside.md)。

## 下一步

这份清单里有两项值得单独展开：把几何变成电学模型的那一步，见 [3.6 寄生提取（PEX）](../17-pex.md)；决定签核 STA 里那些 derate 从哪来的，见 [3.7 OCV：片上变异](../18-ocv.md)。
