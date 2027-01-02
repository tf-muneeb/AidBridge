import 'dart:async';
import 'dart:io';

import 'package:aidbridge/app/mesh.dart';
import 'package:aidbridge/protocol/packet.dart';
import 'package:aidbridge/protocol/protocol_engine.dart';
import 'package:aidbridge/services/bridge_service.dart';
import 'package:aidbridge/transport/nearby_transport.dart';
import 'package:aidbridge/ui/ngo_shell.dart';
import 'package:aidbridge/ui/sos_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A radio that only comes up when the test says so, like a phone that still shows the permission question.
class _SlowRadio implements NearbyTransport {
  final up = Completer<void>();
  @override
  Future<void> start(String endpointName) => up.future;
  @override
  Future<void> stop() async {}
  @override
  Future<void> sendTo(String endpointId, String payloadJson) async {}
  @override
  Set<String> get connectedEndpoints => {};
  @override
  Stream<TransportEvent> get events => const Stream.empty();
  @override
  bool get isAdvertising => up.isCompleted;
  @override
  bool get isDiscovering => up.isCompleted;
}

class _FakeBridge extends BridgeService {
  final sent = <PacketType>[];
  @override
  Future<void> init() async => ready = true;
  @override
  Future<String> onPacket(AidPacket p, String uploaderName) async {
    if (ready) sent.add(p.type);
    return 'fake';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  late _SlowRadio radio;
  late _FakeBridge bridge;
  late ProviderContainer app;

  setUp(() async {
    folder = Directory.systemTemp.createTempSync('aidbridge');
    SharedPreferences.setMockInitialValues({'selfId': 'dev-me', 'name': 'Sara', 'onboarded': true});
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (_) async => folder.path);
    for (final name in ['xyz.luan/audioplayers', 'xyz.luan/audioplayers.global']) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    }
    radio = _SlowRadio();
    bridge = _FakeBridge();
    app = ProviderContainer(overrides: [
      transportProvider.overrideWithValue(radio),
      bridgeProvider.overrideWithValue(bridge),
    ]);
    await app.read(identityProvider.notifier).load();
  });
  tearDown(() {
    app.dispose();
    folder.deleteSync(recursive: true);
  });

  Widget page(Widget child) => UncontrolledProviderScope(container: app, child: MaterialApp(home: child));

  testWidgets('the SOS page has its button before the mesh has started', (tester) async {
    await tester.pumpWidget(page(const Scaffold(body: SosScreen())));
    expect(tester.takeException(), isNull);
    expect(find.byType(CircularProgressIndicator), findsOneWidget); // the ring around "hold to fire"
  });

  testWidgets('the command page opens before the mesh has started', (tester) async {
    await tester.pumpWidget(page(const NgoShell()));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    radio.up.complete();
  });

  test('an SOS fired before the mesh has started is kept, and goes to the cloud later', () async {
    final mesh = app.read(meshProvider.notifier);
    await mesh.fireSos(category: SosCategory.medical);
    expect(mesh.notebook.single.type, PacketType.sos);
    expect(app.read(meshProvider).ownActiveSosId, mesh.notebook.single.id);
    expect(bridge.sent, isEmpty);

    radio.up.complete();
    await mesh.start();
    expect(bridge.sent, [PacketType.sos]);
    expect(mesh.engine.statusOf(mesh.notebook.single, DateTime.now().toUtc()), PacketStatus.active);
  });

  test('a saved SOS is back before the radio is up, and a second one is refused', () async {
    final earlier = ProtocolEngine(selfId: 'dev-me', selfName: 'Sara')..sendSos(category: SosCategory.rescue);
    File('${folder.path}/aidbridge_notebook.json').writeAsStringSync(earlier.snapshot());
    final mesh = app.read(meshProvider.notifier);
    await mesh.fireSos(category: SosCategory.medical);
    expect(mesh.notebook.single.category, SosCategory.rescue);
  });
}
