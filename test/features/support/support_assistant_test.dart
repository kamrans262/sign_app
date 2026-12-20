import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:sign2digital/features/support/data/support_chat_session.dart';
import 'package:sign2digital/features/support/data/support_ai_prompt_catalog.dart';
import 'package:sign2digital/core/theme/app_colors.dart';
import 'package:sign2digital/core/widgets/sign2digital_dashboard_header.dart';
import 'package:sign2digital/features/support/data/support_assistant_repository.dart';
import 'package:sign2digital/features/support/presentation/widgets/support_assistant_sheet.dart';

class _AssistantFake implements SupportAssistantRepository {
  int questions = 0, progressReads = 0;
  @override
  Future<AssistantAnswer> ask({required String message,
      required String screen, required List<AssistantTurn> history}) async {
    questions++;
    return const AssistantAnswer(answer: 'Open Help & Support to file a ticket.',
        screen: 'support');
  }

  @override
  Future<GettingStartedProgress> progress() async {
    progressReads++;
    return const GettingStartedProgress(
      eligible: true, completed: {'company': true, 'client': false,
        'job': false, 'quote': false});
  }
}

class _FormattedAssistantFake extends _AssistantFake {
  @override
  Future<AssistantAnswer> ask({required String message,
      required String screen, required List<AssistantTurn> history}) async =>
    const AssistantAnswer(answer: '**Open Settings.**', screen: 'settings');
}

void main() {
  setUp(SupportChatSession.clear);

  test('Quote voice sample does not suggest a deposit field', () {
    expect(SupportAiPromptCatalog.forModule('quotes')?.prompt,
        isNot(contains('deposit')));
  });
  testWidgets('Dashboard header replaces profile avatar with primary support icon',
      (tester) async {
    var opened = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: Sign2DigitalDashboardHeader(onSupportTap: () => opened++))));
    await tester.pump();
    expect(find.byKey(const Key('dashboard-support-button')), findsOneWidget);
    expect(find.byIcon(Icons.support_agent_outlined), findsOneWidget);
    expect(find.byType(CircleAvatar), findsNothing);
    await tester.tap(find.byKey(const Key('dashboard-support-button')));
    expect(opened, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AI Support uses primary teal, prompts, and a working link',
      (tester) async {
    final fake = _AssistantFake();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SupportAssistantSheet(
        repository: fake, screen: 'home'))));
    await tester.pump();
    expect(find.text('AI Support'), findsOneWidget);
    final chat = find.descendant(
      of: find.byKey(const Key('support-chat')),
      matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(
      find.byKey(const Key('support-question-0')), 100,
      scrollable: chat);
    expect(find.byKey(const Key('support-question-0')), findsOneWidget);
    expect(find.byKey(const Key('support-guide-preview')), findsNothing);
    expect(find.text('Getting Started'), findsNothing);
    final send = tester.widget<IconButton>(
      find.byKey(const Key('support-send')));
    expect(send.style?.backgroundColor?.resolve({}), AppColors.primary);
    await tester.enterText(find.byKey(const Key('support-input')),
        'How do I create a quote for an existing job?');
    await tester.tap(find.byKey(const Key('support-send')));
    await tester.pumpAndSettle();
    expect(fake.questions, 1);
    expect(find.textContaining('Open Help & Support to file a ticket.'),
        findsOneWidget);
    expect(find.byKey(const Key('support-open-support')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Both chat turns can be copied and old markup renders plainly',
      (tester) async {
    final fake = _FormattedAssistantFake();
    final copied = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance
        .defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform, null));
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: SupportAssistantSheet(repository: fake, screen: 'home'))));
    await tester.enterText(find.byKey(const Key('support-input')), 'How do I change language?');
    await tester.tap(find.byKey(const Key('support-send')));
    await tester.pumpAndSettle();
    expect(find.text('Open Settings.'), findsOneWidget);
    expect(find.text('**Open Settings.**'), findsNothing);
    await Scrollable.ensureVisible(
      tester.element(find.byKey(const Key('support-copy-user-0'))),
      alignment: 0.5, duration: Duration.zero);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('support-copy-user-0')));
    await tester.pump();
    expect(copied.last, 'How do I change language?');
    await Scrollable.ensureVisible(
      tester.element(find.byKey(const Key('support-copy-assistant-1'))),
      alignment: 0.5, duration: Duration.zero);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('support-copy-assistant-1')));
    await tester.pump();
    expect(copied.last, 'Open Settings.');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Onboarding stays inactive and footer actions are not shown',
      (tester) async {
    final fake = _AssistantFake();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SupportAssistantSheet(
        repository: fake, screen: 'home'))));
    await tester.pump();
    expect(fake.progressReads, 0);
    expect(find.byKey(const Key('support-preview-guide')), findsNothing);
    expect(find.byKey(const Key('support-help-center')), findsNothing);
    expect(find.byKey(const Key('support-guide-preview')), findsNothing);
    expect(find.text('Preview Getting Started'), findsNothing);
    expect(find.text('Help Center & Support Tickets'), findsNothing);
    expect(find.textContaining('Never share passwords'), findsNothing);
    expect(find.text('AI Support'), findsOneWidget);
    expect(find.byKey(const Key('support-voice')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
