import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_git_client/services/window_channel.dart';

void main() {
  test('gitWindowControlsChannel matches native Linux runner registration', () {
    final runnerSource = File('linux/runner/my_application.cc')
        .readAsStringSync();
    expect(
      runnerSource,
      contains('"${gitWindowControlsChannel.name}"'),
      reason:
          'lib/services/window_channel.dart must match the channel name '
          'registered in linux/runner/my_application.cc',
    );
  });
}
