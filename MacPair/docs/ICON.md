# MacPair 图标

设计：深蓝圆角体块，三枚相连的蓝青节点组成连续环路，表达从双机到多设备协作。保留大轮廓和留白，以便在 Dock 和应用列表中辨认。

源图：`Resources/BrandIcon.png`；构建脚本生成标准尺寸 `.iconset`，再用系统 `iconutil` 编译成 `AppIcon.icns`。图标同时用于上手页、侧栏和 README。

生成方式：内置 image_gen（imagegen 技能），无参考图。提示词摘要："Polished macOS icon for MacPair; deep navy rounded ceramic squircle; three connected cyan and cobalt nodes in a triangular network; generous negative space; readable silhouette; no text or watermark; transparent corner margins."

不将 SF Symbols 字形嵌入自有图标素材；产品内的系统图标仍由系统绘制。
