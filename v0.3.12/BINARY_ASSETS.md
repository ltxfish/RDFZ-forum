> 以下内容为原版技术档案。离线测试版的实际使用和构建方式请查看 README.md。

# 0.3.3 构建素材与来源

v0.3.3 文本源码从 v0.3.2 发展；以下必需既有资源从仓库内历史 `rdfz-full.zip`（v0.3.1）恢复，保持原相对路径，不替换新代码：

- `assets/campus.jpg`
- `android/app/src/main/res/mipmap-*/forum.png`（5 个密度）
- `android/gradlew`、`android/gradlew.bat`
- `android/gradle/wrapper/gradle-wrapper.jar`

这些资源与新的 v0.3.3 源码一并构建，不再解压历史 ZIP 作为项目。旧的 golden 参考图不能用于证明当前视觉回归；如需要重新建立 golden，应在固定字体与环境下由开发者明确审阅。签名 keystore 绝不放在仓库；只有选择明确标记的 CI preview 才生成一次性签名。这里未引入外部学校图片或新学校徽记。
