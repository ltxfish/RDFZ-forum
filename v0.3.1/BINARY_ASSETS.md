# 0.3.1 未上传的二进制文件

上传通道只收文本，以下文件在 RDFZ-Forum-0.3.1-source.zip 里，放回同路径即可构建：

- assets/campus.jpg
- android/app/src/main/res/mipmap-*/forum.png（5 个尺寸）
- android/gradle/wrapper/gradle-wrapper.jar（也可 `gradle wrapper` 重新生成）
- test/goldens/rebuild/*.png（可 `flutter test --update-goldens` 重新生成）
- 签名 keystore 不放仓库；没有它时 release 构建会用新 debug key，装前需卸载旧版。
