#!/usr/bin/env bash
# 生成双语插图，然后构建站点。中文在根路径，英文在 /en/。
# 用法：scripts/build.sh            渲染插图 + 构建站点
#       scripts/build.sh --figures  只渲染插图
set -euo pipefail
cd "$(dirname "$0")/.."

MKDOCS="${MKDOCS:-mkdocs}"
PYTHON="${PYTHON:-python3}"

mkdir -p docs/zh/assets/figures docs/en/assets/figures

# 结构图由 scripts/make_figures.py 手写坐标生成；
# fig-setup-hold.svg 是手绘波形，直接复制。
"$PYTHON" scripts/make_figures.py

for f in figures/*.svg; do
  [ -e "$f" ] || continue
  name="$(basename "$f")"
  cp "$f" "docs/zh/assets/figures/${name}"
  cp "$f" "docs/en/assets/figures/${name}"
done

if [ "${1:-}" = "--figures" ]; then
  echo "插图已生成：docs/zh/assets/figures, docs/en/assets/figures"
  exit 0
fi

"$MKDOCS" build --clean
