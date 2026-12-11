import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/core/utils/launch_signal.dart';

void main() {
  test('preserves a link and activation token', () {
    final signal = LaunchSignal.decode(
      const LaunchSignal(
        link: 'lannexus://play?game=a',
        activationToken: 'token',
      ).encode(),
    );
    expect(signal.link, 'lannexus://play?game=a');
    expect(signal.activationToken, 'token');
  });

  test('accepts links from older senders', () {
    final signal = LaunchSignal.decode('lannexus://play?game=a');
    expect(signal.link, 'lannexus://play?game=a');
    expect(signal.activationToken, isNull);
  });

  test('ignores malformed fields', () {
    final signal = LaunchSignal.decode('{"link":7,"activationToken":false}');
    expect(signal.link, isNull);
    expect(signal.activationToken, isNull);
  });
}
