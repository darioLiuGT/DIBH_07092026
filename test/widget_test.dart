import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dibh_demo/dibh_demo.dart';

const MethodChannel _pathProviderChannel = MethodChannel(
  'plugins.flutter.io/path_provider',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDirectory;

  setUp(() async {
    tempDirectory = await Directory.systemTemp.createTemp('dibh_widget_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pathProviderChannel, (
          MethodCall methodCall,
        ) async {
          return tempDirectory.path;
        });
    await CurrentUserStore.clear();
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pathProviderChannel, null);
    if (await tempDirectory.exists()) {
      await tempDirectory.delete(recursive: true);
    }
  });

  testWidgets('shows the registration page fields', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: UserRegistrationPage()));
    await tester.pump();

    expect(find.text('Create the Participant Profile'), findsOneWidget);
    expect(find.text('Participant Information'), findsOneWidget);
    expect(find.text('User name'), findsOneWidget);
    expect(find.text('Registration / participant ID'), findsOneWidget);
    expect(find.text('Continue to Questionnaire'), findsOneWidget);
  });
}
