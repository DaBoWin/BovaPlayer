import 'package:flutter/material.dart';

/// BovaPlayer 唯一的品牌图标组件。
///
/// 品牌源文件与各平台 launcher icon 共用 `assets/icon_new.png`；页面标题使用
/// 文字 `BovaPlayer`，不在界面里重复嵌入多个不同风格的 Logo 版本。
class BovaBrandMark extends StatelessWidget {
  const BovaBrandMark({
    super.key,
    this.size = 36,
    this.semanticLabel = 'BovaPlayer',
  });

  final double size;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) => Image.asset(
        'assets/icon_new.png',
        width: size,
        height: size,
        fit: BoxFit.contain,
        semanticLabel: semanticLabel,
        filterQuality: FilterQuality.medium,
      );
}
