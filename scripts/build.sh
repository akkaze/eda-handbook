#!/usr/bin/env bash
# 生成双语插图，然后构建站点。中文在根路径，英文在 /en/。
# 插图一律由 figures/*.typ 用 Typst 编译（节点图 fletcher，几何图 cetz）。
# 用法：scripts/build.sh            生成插图 + 构建站点
#       scripts/build.sh --figures  只生成插图
set -euo pipefail
cd "$(dirname "$0")/.."

MKDOCS="${MKDOCS:-mkdocs}"
TYPST="${TYPST:-typst}"

mkdir -p docs/zh/assets/figures docs/en/assets/figures

# 增量编译：SVG 比它自己、公共模块与本地 import 都新就跳过。
# 想强制重编某张：touch figures/<name>.typ；全量重编：FORCE=1 scripts/build.sh
built=0
skipped=0
for f in figures/*.typ; do
  name="$(basename "$f" .typ)"
  # style.typ 与 schematic.typ 是公共模块（只有函数，没有页面内容），不单独出图
  [ "$name" = "style" ] && continue
  [ "$name" = "schematic" ] && continue

  out="docs/zh/assets/figures/${name}.svg"
  stale=0
  if [ "${FORCE:-0}" = "1" ] || [ ! -f "$out" ] || [ ! -f "docs/en/assets/figures/${name}.svg" ]; then
    stale=1
  else
    deps=("$f" figures/style.typ figures/schematic.typ)
    while IFS= read -r imp; do
      [ -f "figures/$imp" ] && deps+=("figures/$imp")
    done < <(sed -n 's/^#import "\([^"]*\)".*/\1/p' "$f")
    for d in "${deps[@]}"; do
      if [ "$d" -nt "$out" ]; then stale=1; break; fi
    done
  fi

  if [ "$stale" = "1" ]; then
    "$TYPST" compile --root . "$f" "$out"
    cp "$out" "docs/en/assets/figures/${name}.svg"
    built=$((built + 1))
  else
    skipped=$((skipped + 1))
  fi
done
echo "插图：编译 ${built} 张，跳过 ${skipped} 张"

if [ "${1:-}" = "--figures" ]; then
  echo "插图已生成：docs/zh/assets/figures, docs/en/assets/figures"
  exit 0
fi

"$MKDOCS" build --clean
