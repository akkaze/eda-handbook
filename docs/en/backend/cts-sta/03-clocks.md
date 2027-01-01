---
title: "Gating, clock trees, and slack"
description: "What clock gating saves and what it costs, the buffers, fanout and skew of a clock tree, and the two slack checks that turn into a top frequency."
---

# Gating, clock trees, and slack

The clock toggles more than any other net in the design, so both power saving and speed limits start there. This page covers gating, the tree, and slack.

## Clock gating: the saving and its price

The clock is the most frequently switching network on the chip, and we said earlier it often accounts for 20%–40% of dynamic power. Gating turns that switching off on demand: an enable signal decides whether the clock reaches the downstream registers at all.

<figure markdown>
  ![How clock gating works](../../assets/figures/clock/clock-gating-01-principle.webp)
  <figcaption markdown="1">On the left, an ungated flip-flop: the clock keeps switching even when the data does not change.</figcaption>
</figure>

- On the right, an AND gate controlled by EN sits in the clock path; while EN is low the clock stalls and the flip-flop stops switching.
- The bottom line states the essence — an enable signal controls whether the clock is delivered downstream, and the gated-off branch stops producing dynamic switching power.

<figure markdown>
  ![Where the saving comes from](../../assets/figures/clock/clock-gating-02-power.webp)
  <figcaption markdown="1">In $P=\alpha C V^2 f$ the term $\alpha$ is the switching activity: ungated, the clock tree and the flip-flop clock pins switch every cycle, so $\alpha\approx 1$; gated off, the disabled branch goes to $\alpha\to 0$.</figcaption>
</figure>

- The three bands below scope the effect — the clock tree network and the flip-flop clock pins can be eliminated directly, while the data path is unaffected
- the last line stresses that the saving follows the capacitance of the gated-off part and the fraction of time it is off, not the number of gating cells.

<figure markdown>
  ![The timing impact of gating](../../assets/figures/clock/clock-gating-03-timing-impact.webp)
  <figcaption markdown="1">The gating cell is itself a delay source on the clock path: gating adds $t_{\text{gote}}$, but the branches now diverge from one common gating point, so skew actually shrinks.</figcaption>
</figure>

- The table splits the effects: setup keeps its margin, hold must be re-checked, and skew goes down.

!!! warning "The timing risk of the enable signal"
    A gating cell wires EN straight into the clock path, so an EN that changes near an active clock edge can chop the output into a half pulse and the downstream flip-flops capture a clock that is too narrow. That is why an integrated clock gating cell (ICG) latches EN while the clock is low: the enable must meet setup and hold like any data signal, and CTS still has to place the gating cell at the right point of the tree without adding skew.

## The clock tree: buffers, fanout, and skew

What CTS really does is build a tree out of buffers, so start by looking at the buffer itself.

<figure markdown>
  ![A buffer: a circuit that amplifies drive](../../assets/figures/clock/clock-tree-01-buffer-basics.webp)
  <figcaption markdown="1">A buffer is "one input, several in-phase outputs": the output keeps the input's phase while the drive current is amplified.</figcaption>
</figure>

- Top right compares driving one load with driving four — the larger the fanout, the more drive strength is needed.
- The middle shows hierarchical buffer insertion splitting a high-fanout net into stages of growing drive, and the bottom timeline compares a short and a long branch, whose arrival difference is skew.

<figure markdown>
  ![Multi-level branching: from one long chain to a tree](../../assets/figures/clock/clock-tree-02-fanout-tree.webp)
  <figcaption markdown="1">A long chain asked to drive many loads is rewritten as a layered tree: the root buffer drives only a few buffers in the next layer, each of which drives a further layer, so the load is divided stage by stage and every stage keeps a steep edge.</figcaption>
</figure>

- That is where the name "clock tree" comes from — not one wire, but a tree.

<figure markdown>
  ![Skew: making all flip-flops see the clock at nearly the same time](../../assets/figures/clock/clock-tree-03-skew.webp)
  <figcaption markdown="1">Before insertion, each branch runs on its own fabric wire, path lengths differ, and arrival times scatter; after a BUFG is inserted the branches start from one buffer with symmetric paths and arrivals close up.</figcaption>
</figure>

- The timeline in the middle puts the two cases side by side, the formula is $\text{skew}=t_{\text{capture}}-t_{\text{launch}}$, and the footnote notes that the smaller the skew, the more of the timing budget can be left for data.

<figure markdown>
  ![Clock skew in STA: propagated mode](../../assets/figures/clock/clock-tree-04-propagated-skew.webp)
  <figcaption markdown="1">After CTS, STA must switch to propagated mode; the table below compares it with ideal mode.</figcaption>
</figure>

- The clock edge is no longer assumed ideal but traced from the clock source through real buffers and wire delay to each flip-flop's clock pin, so $\text{skew}=t_{\text{clk,capture}}-t_{\text{clk,launch}}$ comes from actual arrival times.
- The comparison table below lists the difference between ideal and propagated modes — the first assumes the clock arrives instantly and counts only logic delay, the second folds the clock network's own delay into setup and hold.

## Slack: margin, two checks, and the top frequency

<figure markdown>
  ![The definition of slack](../../assets/figures/sta/slack-01-definition.webp)
  <figcaption markdown="1">Slack is written as the difference between two times: when the data actually arrives (arrival) and when it is required to arrive (required).</figcaption>
</figure>

- The card breaks each side into its components, and the $\text{slack}=\text{required}-\text{arrival}$ at the bottom is the starting point for everything else — positive means margin, negative means violation.

<figure markdown>
  ![Two checks, two slacks](../../assets/figures/sta/slack-02-setup-hold.webp)
  <figcaption markdown="1">The setup and hold checks, each with its own formula pointing the other way.</figcaption>
</figure>

- Setup uses the slowest path: $\text{slack}_{\text{setup}}=\text{required}_{\text{setup}}-\text{arrival}_{\max}$, negative meaning the data cannot settle before the capture edge.
- Hold uses the fastest path: $\text{slack}_{\text{hold}}=\text{arrival}_{\min}-\text{required}_{\text{hold}}$, negative meaning the new value comes too early while the old one is not yet held.
- The two formulas point in opposite directions, which is why a timing model must supply both max_delay and min_delay.

<figure markdown>
  ![What the sign of slack means](../../assets/figures/sta/slack-03-positive-negative.webp)
  <figcaption markdown="1">The same slack number reads differently depending on sign and size: a large positive value is comfortable margin, a value close to zero means the path is already at the limit, and a negative value is a violation that the reporting tool will list first.</figcaption>
</figure>

- Before deciding to fix anything, decide which band it falls in.

<figure markdown>
  ![From slack to the top frequency](../../assets/figures/sta/slack-04-fmax.webp)
  <figcaption markdown="1">Four paths compared by slack, with the worst one settling the design's fmax.</figcaption>
</figure>

- The most negative of the four paths laid out by slack is the critical path (path C here).
- Substituting it into $T_{\min}=T_{\text{clk}}-\text{slack}_{\text{setup}}$ gives $T_{\min}=T_{\text{clk}}+0.3\ \text{ns}$, and $f_{\max}=1/T_{\min}$ then gives the frequency of the whole design.
- A design's fmax is decided by its single worst path.

## Next

Once timing converges, positions, the clock tree, and buffers are fixed, and all that remains is drawing these connections as metal. This is also the step that can overturn earlier conclusions: parasitics introduced by routing change every slack, see [3.4 Routing](../routing/01-problem.md).
