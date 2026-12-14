// iOS Simulator check run by .github/workflows/desktop-ios.yml.
//
// Starts the real app (with the real native library) and checks that the
// home server is built in: ID server, relay server and public key are set and
// locked. It also opens Settings > ID/Relay Server so CI can take a screenshot
// of the prefilled fields. Lines starting with DESKTOP_SHOT tell the workflow
// when to take a screenshot; the test then holds the screen for a few seconds.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:flutter_hbb/main.dart' as app;
import 'package:flutter_hbb/models/platform_model.dart';

const kIdServer = 'desktop.alexfromfl.com:52155';
const kRelayServer = 'desktop.alexfromfl.com:50485';
const kKey = 'PuQcnRCgdPiztMhPdipuEeWkySwxwTp895rcW2S8V4E=';

Future<void> settle(WidgetTester tester, int seconds) async {
  for (var i = 0; i < seconds * 4; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

Future<void> shot(WidgetTester tester, String name) async {
  // ignore: avoid_print
  print('DESKTOP_SHOT $name');
  await settle(tester, 8);
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('home server is prefilled and locked', (tester) async {
    app.main(const []);
    await settle(tester, 12);

    expect(await bind.mainGetOption(key: 'custom-rendezvous-server'), kIdServer);
    expect(await bind.mainGetOption(key: 'relay-server'), kRelayServer);
    expect(await bind.mainGetOption(key: 'key'), kKey);
    expect(bind.mainIsOptionFixed(key: 'custom-rendezvous-server'), isTrue);
    expect(bind.mainIsOptionFixed(key: 'relay-server'), isTrue);
    expect(bind.mainIsOptionFixed(key: 'key'), isTrue);
    // ignore: avoid_print
    print('DESKTOP_PREFILL_OK id=$kIdServer relay=$kRelayServer key=set locked=yes');

    await shot(tester, 'home');

    final settingsTab = find.text('Settings');
    expect(settingsTab, findsWidgets);
    await tester.tap(settingsTab.last);
    await settle(tester, 3);

    final serverTile = find.text('ID/Relay Server');
    await tester.scrollUntilVisible(serverTile, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(serverTile);
    await settle(tester, 3);

    bool fieldHas(String value) => find
        .byWidgetPredicate(
            (w) => w is TextField && (w.controller?.text ?? '') == value)
        .evaluate()
        .isNotEmpty;
    expect(fieldHas(kIdServer) || fieldHas('desktop.alexfromfl.com'), isTrue,
        reason: 'ID server field is not prefilled');
    expect(fieldHas(kKey), isTrue, reason: 'Key field is not prefilled');
    // ignore: avoid_print
    print('DESKTOP_DIALOG_OK');

    await shot(tester, 'server-settings');
  }, timeout: const Timeout(Duration(minutes: 5)));
}
