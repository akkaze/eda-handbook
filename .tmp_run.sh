#!/usr/bin/env bash
cd /home/zhengankun/tmp/eda-tutorial || exit 1
export PATH="/home/zhengankun/.local/bin:/home/zhengankun/.cargo/bin:/usr/local/bin:/usr/bin:/bin"
rm -f .tmp_conv6.py .tmp_cp.sh .last.png
bash scripts/build.sh > /tmp/b7.log 2>&1
echo "build exit=$?"
grep -E "WARNING|ERROR|built in" /tmp/b7.log | head -20
python3.10 /tmp/check-links.py
echo "--- png ---"
find docs -name "*.png" | head -3
echo "--- counts ---"
for d in routing place reticle; do
  echo "$d zh=$(ls docs/zh/assets/figures/$d | wc -l) en=$(ls docs/en/assets/figures/$d | wc -l)"
done
