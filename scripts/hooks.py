"""页面加载优化：给所有 <img> 加上懒加载与异步解码。

图比文字重得多，一页往往有五六张 150–220 KB 的 WebP；
不懒加载时浏览器会一次性把整页图全部取下来，首屏因此变慢。
"""

import re

_IMG = re.compile(r"<img (?![^>]*\bloading=)")


def on_page_content(html, page, config, files):
    return _IMG.sub('<img loading="lazy" decoding="async" ', html)
