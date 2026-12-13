import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/widgets/sign_in_sheet.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pumpSheet(
  WidgetTester tester, {
  required ThemeData theme,
  required double width,
  required Widget child,
}) {
  return tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: Scaffold(
        body: Center(
          child: SizedBox(width: width, child: child),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('google pill fits a phone width in both themes', (tester) async {
    for (final theme in [ThemeData.dark(), ThemeData.light()]) {
      for (final width in [280.0, 400.0]) {
        await _pumpSheet(
          tester,
          theme: theme,
          width: width,
          child: SignInPill(
            label: 'Continue with Google',
            filled: true,
            onPressed: () {},
            leading: const SizedBox.shrink(),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Continue with Google'), findsOneWidget);
        expect(tester.getSize(find.byType(SignInPill)).width, width);
      }
    }
  });

  testWidgets('a busy pill ignores taps', (tester) async {
    var taps = 0;
    await _pumpSheet(
      tester,
      theme: ThemeData.dark(),
      width: 360,
      child: SignInPill(
        label: 'Continue with Google',
        filled: true,
        busy: true,
        onPressed: () => taps++,
        leading: const SizedBox.shrink(),
      ),
    );
    await tester.tap(find.text('Continue with Google'));
    await tester.pump();
    expect(taps, 0);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('password stays hidden until revealed', (tester) async {
    final controller = TextEditingController(text: 'secret-code');
    addTearDown(controller.dispose);
    await _pumpSheet(
      tester,
      theme: ThemeData.light(),
      width: 320,
      child: SignInField(
        controller: controller,
        hint: 'Password',
        secret: true,
      ),
    );
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.obscureText, isTrue);
    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).obscureText,
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long error wraps instead of overflowing', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await _pumpSheet(
      tester,
      theme: ThemeData.dark(),
      width: 280,
      child: SignInField(
        controller: controller,
        hint: 'Username',
        errorText: 'Username missed ' * 8,
      ),
    );
    expect(find.textContaining('Username missed'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('username and password share one card', (tester) async {
    final username = TextEditingController();
    final password = TextEditingController();
    addTearDown(username.dispose);
    addTearDown(password.dispose);
    await _pumpSheet(
      tester,
      theme: ThemeData.dark(),
      width: 280,
      child: SignInCredentials(
        username: username,
        password: password,
        usernameHint: 'Username',
        passwordHint: 'Password',
        passwordError: 'Password missed',
      ),
    );
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.text('Password missed'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the or rule lays out beside its label', (tester) async {
    await _pumpSheet(
      tester,
      theme: ThemeData.light(),
      width: 280,
      child: const SignInOrRule(label: 'or'),
    );
    expect(find.text('or'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
