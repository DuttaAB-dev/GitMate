import 'dart:async';

import 'package:smart_git_client/services/terminal_session.dart';

/// Stands in for real shells, so widget tests never start processes.
class FakeTerminals {
  FakeTerminals({this.gate});

  /// Delays every start until it completes.
  final Future<void>? gate;
  final List<FakeTerminalProcess> started = [];

  Future<TerminalProcess> launch(TerminalLaunchSpec spec) async {
    if (gate != null) await gate;
    final process = FakeTerminalProcess(spec);
    started.add(process);
    return process;
  }
}

class FakeTerminalProcess implements TerminalProcess {
  FakeTerminalProcess(this.spec);

  final TerminalLaunchSpec spec;
  final StreamController<List<int>> _output = StreamController();
  final Completer<int> _exit = Completer();
  final StringBuffer input = StringBuffer();
  bool busy = false;

  @override
  String? currentDirectory;
  bool closed = false;

  void emit(List<int> bytes) => _output.add(bytes);
  void exit(int code) => _exit.complete(code);

  @override
  Stream<List<int>> get output => _output.stream;

  @override
  Future<int> get exitCode => _exit.future;

  @override
  bool get isBusy => busy && !closed;

  @override
  void write(String data) => input.write(data);

  @override
  void resize(int columns, int rows) {}

  @override
  Future<void> close() async => closed = true;
}
