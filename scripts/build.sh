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

for f in figures/*.typ; do
  name="$(basename "$f" .typ)"
  # style.typ 与 schematic.typ 是公共模块（只有函数，没有页面内容），不单独出图
  [ "$name" = "style" ] && continue
  [ "$name" = "schematic" ] && continue
  "$TYPST" compile --root . "$f" "docs/zh/assets/figures/${name}.svg"
  cp "docs/zh/assets/figures/${name}.svg" "docs/en/assets/figures/${name}.svg"
done

if [ "${1:-}" = "--figures" ]; then
  echo "插图已生成：docs/zh/assets/figures, docs/en/assets/figures"
  exit 0
fi

"$MKDOCS" build --clean
