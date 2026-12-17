import 'package:flutter_test/flutter_test.dart';
import 'package:yinliu_flutter/updates.dart';

void main() {
  test('Release tags compare numerically against the installed version', () {
    expect(compareVersions('v1.1.10', '1.1.2'), 1);
    expect(compareVersions('v1.1.1', '1.1.2'), -1);
    expect(compareVersions('v1.1.2', '1.1.2'), 0);
    expect(compareVersions('draft-1.1.2', '1.1.2'), isNull);
  });
}
