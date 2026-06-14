// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_manager/chat_store.dart';
import 'package:ai_manager/main.dart';

class _FakeChatStore extends ChatStore {
  @override
  Future<ChatStoreSnapshot?> load() async => null;

  @override
  Future<void> save(ChatStoreSnapshot snapshot) async {}
}

void main() {
  testWidgets('Prompt screen renders input and send button', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 960);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MyApp(chatStore: _FakeChatStore()));
    await tester.pump();

    expect(find.text('AI Manager'), findsOneWidget);
    expect(find.text('Новый чат 1'), findsWidgets);
    expect(find.text('Новый чат'), findsOneWidget);
    expect(find.text('Введите промт'), findsOneWidget);
    expect(find.text('Отправить'), findsOneWidget);
    expect(find.text('Задания'), findsOneWidget);
    expect(find.text('Добавить задание'), findsOneWidget);
    expect(find.textContaining('Model:'), findsOneWidget);
    expect(find.byIcon(Icons.delete_sweep_outlined), findsOneWidget);
    expect(find.byIcon(Icons.history_outlined), findsOneWidget);
    expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
  });
}
