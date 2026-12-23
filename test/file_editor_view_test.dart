import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_git_client/state/git_controller.dart';
import 'package:smart_git_client/ui/widgets/file_editor_view.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

/// The text editor's scrollbar and context menu.
void main() {
  // Flutter only adds its own scrollbar and toolbar this way on desktop.
  final linux = TargetPlatformVariant.only(TargetPlatform.linux);
  final longText = List.generate(300, (i) => 'line $i').join('\n');

  Future<FileEditorState> pumpEditor(
    WidgetTester tester, {
    required String text,
    bool wordWrap = false,
  }) async {
    EditableText.debugDeterministicCursor = true;
    addTearDown(() => EditableText.debugDeterministicCursor = false);
    final controller = GitController();
    addTearDown(controller.dispose);
    controller.setEditorSettings(EditorSettings(wordWrap: wordWrap));
    final editor = FileEditorState(workingCopyRoot: '/r', relPath: 'a.txt')
      ..openMissingFile(text);
    addTearDown(editor.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ContextMenuHost(
          child: Scaffold(
            body: FileEditorView(controller: controller, editor: editor),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return editor;
  }

  final field = find.byKey(const Key('file_editor_text_field'));

  ScrollPosition textScroll(WidgetTester tester) => tester
      .state<ScrollableState>(
        find.descendant(of: field, matching: find.byType(Scrollable)),
      )
      .position;

  Future<void> rightClick(WidgetTester tester) async {
    await tester.tapAt(
      tester.getTopLeft(field) + const Offset(30, 20),
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
  }

  for (final wrap in [false, true]) {
    testWidgets('one vertical scrollbar, word wrap: $wrap', (tester) async {
      await pumpEditor(tester, text: longText, wordWrap: wrap);
      // None of Flutter's, except the horizontal one for long lines.
      final flutterBars = find.descendant(
        of: find.byType(FileEditorView),
        matching: find.bySubtype<RawScrollbar>(),
      );
      expect(
        tester
            .widgetList<RawScrollbar>(flutterBars)
            .where((b) => b.controller?.position.axis != Axis.horizontal),
        isEmpty,
      );
      // The editor's own is at the right edge, against the minimap.
      final bar = tester.getRect(find.byKey(const Key('editor_scrollbar')));
      final map = tester.getRect(find.byKey(const Key('editor_minimap')));
      final view = tester.getRect(find.byType(FileEditorView));
      expect(bar.right, view.right);
      expect(bar.left, map.right);
      expect((bar.top, bar.bottom), (map.top, map.bottom));

      final drag = await tester.startGesture(
        bar.topCenter + const Offset(0, 10),
        kind: PointerDeviceKind.mouse,
      );
      for (var i = 0; i < 4; i++) {
        await drag.moveBy(const Offset(0, 30));
        await tester.pump();
      }
      await drag.up();
      await tester.pumpAndSettle();
      expect(textScroll(tester).pixels, greaterThan(0));
    }, variant: linux);
  }

  testWidgets('right-click opens the app context menu', (tester) async {
    await pumpEditor(tester, text: 'one two');
    await rightClick(tester);
    expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
    expect(
      tester
          .widgetList<ContextMenuItem>(find.byType(ContextMenuItem))
          .map((i) => (i.label, i.onPressed != null)),
      // Nothing is selected, so there is nothing to cut or copy.
      [('Cut', false), ('Copy', false), ('Paste', true), ('Select All', true)],
    );

    // A second right-click moves the menu rather than closing it.
    await rightClick(tester);
    expect(find.byType(ContextMenuItem), findsNWidgets(4));
  }, variant: linux);

  testWidgets('the selection stays visible while the menu is open', (
    tester,
  ) async {
    final editor = await pumpEditor(tester, text: 'one two');
    editor.text.selection = const TextSelection(baseOffset: 0, extentOffset: 3);
    await tester.pump();
    await rightClick(tester);
    // The mouse that right-clicked moves over an item.
    await tester.sendEventToBinding(
      PointerHoverEvent(
        kind: PointerDeviceKind.mouse,
        device: 1,
        position: tester.getCenter(
          find.widgetWithText(ContextMenuItem, 'Copy'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The text field only paints its selection while it has the focus.
    final text = tester.state<EditableTextState>(find.byType(EditableText));
    expect(text.widget.focusNode.hasFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(ContextMenuItem), findsNothing);
    expect(editor.text.selection.end, 3);
  }, variant: linux);

  testWidgets('context menu commands act on the text', (tester) async {
    String? clipboard;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        switch (call.method) {
          case 'Clipboard.setData':
            clipboard = (call.arguments as Map)['text'] as String?;
          case 'Clipboard.getData':
            return {'text': clipboard};
          case 'Clipboard.hasStrings':
            return {'value': clipboard != null};
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final editor = await pumpEditor(tester, text: 'one two');
    Future<void> choose(String label) async {
      await rightClick(tester);
      await tester.tap(find.widgetWithText(ContextMenuItem, label));
      await tester.pumpAndSettle();
      expect(find.byType(ContextMenuItem), findsNothing);
    }

    const word = TextSelection(baseOffset: 0, extentOffset: 3);
    editor.text.selection = word;
    await tester.pump();
    await choose('Copy');
    expect(clipboard, 'one');
    expect(editor.text.text, 'one two');

    editor.text.selection = word;
    await tester.pump();
    await choose('Cut');
    expect(clipboard, 'one');
    expect(editor.text.text, ' two');

    await choose('Select All');
    expect(
      editor.text.selection,
      const TextSelection(baseOffset: 0, extentOffset: 4),
    );
    await choose('Paste');
    expect(editor.text.text, 'one');
  }, variant: linux);
}
