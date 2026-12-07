import 'package:bova_player_flutter/features/content_sources/services/es2020_downlevel.dart';
import 'package:bova_player_flutter/features/quark/services/wogg_builtin_plugin.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
      'transforms every optional access and nullish expression in long plugins',
      () {
    final source = List.generate(
      20,
      (index) => 'const field$index = object?.value$index ?? "default";',
    ).join('\n');
    final transformed = Es2020Downlevel.transform(source);
    expect(transformed, isNot(contains('?.')));
    expect(transformed, isNot(contains('??')));
    expect(transformed, contains('const field19 ='));
  });

  test('transforms nested template expressions while preserving template text',
      () {
    const source = r'''
const output = `literal ?. and ?? ${root?.code ?? `nested ${data?.value ?? "unknown"}`} ${pick({value: "}"})?.value}`;
const escaped = `\${leave?.unchanged}`;
''';
    final transformed = Es2020Downlevel.transform(source);
    expect(transformed, contains('literal ?. and ??'));
    expect(transformed, contains(r'`\${leave?.unchanged}`'));
    expect(transformed, isNot(contains('root?.code')));
    expect(transformed, isNot(contains('data?.value')));
    expect(transformed, isNot(contains('})?.value')));
  });

  test('keeps ordinary members and calls inside the optional guard', () {
    final transformed =
        Es2020Downlevel.transform('const result = object?.child.name();');
    expect(transformed, contains('?undefined:__o.child.name();'));
  });

  for (final plugin in builtinPanPlugins) {
    test('${plugin.id} contains no unconverted ES2020 operators', () {
      final transformed = Es2020Downlevel.transform(plugin.script);
      expect(transformed, isNot(contains('?.')));
      expect(transformed, isNot(contains('??')));
    });
  }
}
