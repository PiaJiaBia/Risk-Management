# 本地工作台 UI

在仓库根目录执行 `python3 -m http.server 8080 --bind 127.0.0.1 --directory web`，打开 http://127.0.0.1:8080 。无需前端构建或运行依赖。

`state.json` 是静态的未配置视图数据，不是后端 API 合同。运行时没有虚构行情或算法结果。调整草稿只保存在页面内，刷新页面即清除；生成订单按钮在交易服务接入前不可用。后端、行情、算法与数据库属于后续工作。

界面使用原生 HTML/CSS/JavaScript，浏览器测试通过拦截静态视图数据提供测试样本。测试数据仅验证呈现和交互，不定义交易或数学规则。

测试：在虚拟环境安装 `tests/e2e/requirements.txt`，运行 `python -m playwright install chromium`，然后从仓库根目录运行 `python -m unittest discover -s tests/e2e`。
