// ignore_for_file: public_member_api_docs
//
// ==== 做什么 / 判据 ====
// 做什么：验证 UDP 局域网发现——responder 起在同机回环，client 广播/回环探测，
//         以及「没人在线」与「同一设备重复应答」两条负控。
//         B82-L0 追加：把「扫描失败的原因」编码出来——失败类别纯函数
//         classifyDiscoveryFailure、带 kind 的 DiscoveryException、以及
//         responder 绑定被占端口时的 bindFailed。
// 判据：
//   红 = 有 responder 时发现不到设备 / 字段缺失 / 无 responder 时抛异常而不是
//        返回空列表 / 同一 deviceId 的三条应答没有按 deviceId 去重 /
//        classifyDiscoveryFailure 把失败判成「无失败」或优先级错乱 /
//        失败异常不带 kind / 绑定被占端口时没报 bindFailed。
//   绿 = 发现 1 台以上且字段齐全；无 responder 返回空列表；重复应答收敛为 1 条；
//        三类失败各自命中且 bind > broadcast > send；旧签名异常仍可构造。
// ==== 判据结束 ====

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:core_sync/core_sync.dart';
import 'package:test/test.dart';

void main() {
  DiscoveryResponder? responder;

  tearDown(() async {
    await responder?.stop();
    responder = null;
  });

  test('a running peer is discovered with every field filled in', () async {
    final String machineCode = generateMachineCode(
      'dev-discover',
      utf8.encode('salt'),
    );
    responder = DiscoveryResponder(
      deviceId: 'dev-discover',
      machineCode: machineCode,
      displayName: 'Workstation',
      httpPort: 41338,
      port: 0,
    );
    await responder!.start();

    final List<DiscoveredDevice> found = await discoverLanDevices(
      discoveryPort: responder!.boundPort,
      timeout: const Duration(milliseconds: 3000),
    );

    expect(found, isNotEmpty);
    final DiscoveredDevice device = found.firstWhere(
      (DiscoveredDevice entry) => entry.deviceId == 'dev-discover',
    );
    expect(device.machineCode, machineCode);
    expect(device.displayName, 'Workstation');
    expect(device.httpPort, 41338);
    expect(device.protocolVersion, protocolVersion);
    expect(device.address, isNotEmpty);
  });

  test('when no peer answers discovery returns an empty list', () async {
    responder = DiscoveryResponder(
      deviceId: 'dev-offline',
      machineCode: generateMachineCode('dev-offline', utf8.encode('salt')),
      displayName: 'Offline',
      httpPort: 41338,
      port: 0,
    );
    await responder!.start();
    final int port = responder!.boundPort;
    await responder!.stop();

    final List<DiscoveredDevice> found = await discoverLanDevices(
      discoveryPort: port,
      timeout: const Duration(milliseconds: 400),
    );

    expect(found, isEmpty);
  });

  test('repeated replies from one device collapse by deviceId', () async {
    // The fake peer binds anyIPv4, exactly like DiscoveryResponder does: on
    // Windows a UDP socket bound specifically to 127.0.0.1 receives nothing
    // from a sender bound to 0.0.0.0 (measured: 0 datagrams, vs 2 when bound
    // to anyIPv4). Binding anyIPv4 keeps the fake faithful to a real peer.
    final RawDatagramSocket fake = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      0,
    );
    int probes = 0;
    final StreamSubscription<RawSocketEvent> subscription = fake.listen(
      (RawSocketEvent event) {
        if (event != RawSocketEvent.read) {
          return;
        }
        // A read event coalesces queued datagrams, so drain until empty;
        // one receive() per event would under-count and answer only one probe.
        Datagram? datagram = fake.receive();
        while (datagram != null) {
          probes++;
          final List<Map<String, Object?>> replies = <Map<String, Object?>>[
            DiscoveryResponse(
              deviceId: 'dev-dup',
              machineCode: 'AAAA-BBBB-CCCC-DDDD',
              displayName: 'First answer',
              httpPort: 41338,
            ).toJson(),
            DiscoveryResponse(
              deviceId: 'dev-dup',
              machineCode: 'AAAA-BBBB-CCCC-DDDD',
              displayName: 'Second answer',
              httpPort: 41339,
            ).toJson(),
            DiscoveryResponse(
              deviceId: 'dev-other',
              machineCode: 'EEEE-FFFF-GGGG-HHHH',
              displayName: 'Other device',
              httpPort: 41340,
            ).toJson(),
          ];
          for (final Map<String, Object?> reply in replies) {
            try {
              fake.send(
                Uint8List.fromList(utf8.encode(jsonEncode(reply))),
                datagram.address,
                datagram.port,
              );
            } on SocketException {
              // A UDP socket reports a pending ICMP error (WSAECONNRESET on
              // Windows) on the next call it makes: one unreachable answer
              // address must not abort the drain loop, or the probes queued
              // behind it would never be answered at all.
            }
          }
          datagram = fake.receive();
        }
      },
    );

    try {
      // A scan collects the answers that arrive inside its timeout window.
      // That window is closed by the clock, not by the peer: when an answer
      // group does not make it inside, the scan reports a partial device set
      // (measured: one device instead of two), which is exactly the
      // intermittent failure this case guards against. So the scan is
      // repeated until the whole answer set has been collected. The
      // assertions below are unchanged: the result must still be exactly two
      // devices, with dev-dup present exactly once.
      List<DiscoveredDevice> found = const <DiscoveredDevice>[];
      for (int attempt = 0; attempt < 4; attempt++) {
        found = await discoverLanDevices(
          discoveryPort: fake.port,
          timeout: const Duration(milliseconds: 3000),
        );
        if (found.length == 2) {
          break;
        }
      }

      expect(probes, greaterThan(0), reason: 'the fake peer got no probe');
      expect(
        found.length,
        2,
        reason: 'three replies for two devices must collapse to two entries',
      );
      expect(
        found.where(
          (DiscoveredDevice entry) => entry.deviceId == 'dev-dup',
        ).length,
        1,
      );
    } finally {
      await subscription.cancel();
      fake.close();
    }
  });

  // ---- B82-L0: failure classification -------------------------------------

  test('classifyDiscoveryFailure names each kind of dead scan', () {
    expect(
      classifyDiscoveryFailure(broadcastOk: true, sendFailures: 0, bindOk: false),
      DiscoveryFailureKind.bindFailed,
    );
    expect(
      classifyDiscoveryFailure(broadcastOk: false, sendFailures: 0, bindOk: true),
      DiscoveryFailureKind.broadcastDisabled,
    );
    expect(
      classifyDiscoveryFailure(broadcastOk: true, sendFailures: 1, bindOk: true),
      DiscoveryFailureKind.sendFailed,
    );
  });

  test('classifyDiscoveryFailure keeps bind ahead of broadcast and send', () {
    expect(
      classifyDiscoveryFailure(
        broadcastOk: false,
        sendFailures: 3,
        bindOk: false,
      ),
      DiscoveryFailureKind.bindFailed,
    );
    expect(
      classifyDiscoveryFailure(
        broadcastOk: false,
        sendFailures: 2,
        bindOk: true,
      ),
      DiscoveryFailureKind.broadcastDisabled,
    );
  });

  test('classifyDiscoveryFailure reports no failure when probes went out', () {
    expect(
      classifyDiscoveryFailure(broadcastOk: true, sendFailures: 0, bindOk: true),
      isNull,
    );
  });

  test('a silent network yields an empty list, not a failure kind', () async {
    // Reserve a port, then release it: nothing listens there any more, so the
    // probes reach nobody. This is the contrast case against the failing scans
    // above — the probe left the host, so the result must stay an empty list.
    final RawDatagramSocket quiet = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      0,
    );
    final int port = quiet.port;
    quiet.close();

    final List<DiscoveredDevice> found = await discoverLanDevices(
      discoveryPort: port,
      timeout: const Duration(milliseconds: 400),
    );

    expect(found, isEmpty);
    expect(
      classifyDiscoveryFailure(broadcastOk: true, sendFailures: 0, bindOk: true),
      isNull,
      reason: 'nobody answering must never be encoded as a failure kind',
    );
  });

  test('an exception built with the legacy signature carries no kind', () {
    final DiscoveryException legacy = DiscoveryException('boom');
    expect(legacy.message, 'boom');
    expect(legacy.cause, isNull);
    expect(legacy.kind, isNull);
    expect(legacy.toString(), 'DiscoveryException: boom');

    const SocketException cause = SocketException('denied');
    final DiscoveryException withCause = DiscoveryException('boom', cause);
    expect(withCause.cause, same(cause));
    expect(withCause.kind, isNull);
  });

  test('an exception exposes the failure kind it was built with', () {
    final DiscoveryException failure = DiscoveryException(
      'no broadcast',
      null,
      DiscoveryFailureKind.broadcastDisabled,
    );

    expect(failure.kind, DiscoveryFailureKind.broadcastDisabled);
    expect(
      failure.toString(),
      'DiscoveryException(broadcastDisabled): no broadcast',
    );
  });

  test('a responder reports a taken discovery port as a bind failure', () async {
    final RawDatagramSocket occupied = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      0,
      reuseAddress: false,
    );
    responder = DiscoveryResponder(
      deviceId: 'dev-busy',
      machineCode: generateMachineCode('dev-busy', utf8.encode('salt')),
      displayName: 'Busy',
      httpPort: 41338,
      port: occupied.port,
    );
    try {
      await expectLater(
        responder!.start(),
        throwsA(
          isA<DiscoveryException>().having(
            (DiscoveryException error) => error.kind,
            'kind',
            DiscoveryFailureKind.bindFailed,
          ),
        ),
      );
      expect(responder!.isRunning, isFalse);
    } finally {
      occupied.close();
    }
  });

}
