import 'package:flutter_test/flutter_test.dart';
import 'package:munim/config/app_config.dart';
import 'package:munim/data/munim_db.dart';
import 'package:munim/services/neon_sync.dart';

/// These tests cover the parts of the cloud layer that must hold without a
/// network: host parsing, and the promise that nothing here can throw at the
/// UI or quietly send data when sync is switched off. The SQL itself is
/// exercised against the real database by db/neon_schema.sql.
void main() {
  final cfg = AppConfig.instance;

  group('Connection string parsing', () {
    test('pulls the host out of a Neon connection string', () async {
      await cfg.setNeon(
        connUri: 'postgresql://user:pw@ep-x-y.ap-southeast-1.aws.neon.tech'
            '/neondb?sslmode=require',
      );
      expect(cfg.neonHost, 'ep-x-y.ap-southeast-1.aws.neon.tech');
    });

    test('a string with no credentials yields no host, so sync stays off', () async {
      await cfg.setNeon(connUri: 'not-a-connection-string');
      expect(cfg.neonHost, isEmpty);
      expect(
        cfg.neonLive,
        isFalse,
        reason: 'an unparseable string must not read as a working cloud',
      );
    });

    test('the baked-in default is usable as shipped', () async {
      await cfg.setNeon(connUri: AppConfig.defaultNeonConnUri, enabled: true);
      expect(cfg.neonHost, contains('neon.tech'));
      expect(cfg.neonLive, isTrue);
    });
  });

  group('Book ID', () {
    test('falls back to the shared demo book when blank', () async {
      await cfg.setNeon(merchantId: '   ');
      expect(cfg.merchantId, 'demo-merchant');
    });

    test('is used verbatim when set, so a device can work in isolation', () async {
      await cfg.setNeon(merchantId: 'jujhaar-phone');
      expect(cfg.merchantId, 'jujhaar-phone');
      await cfg.setNeon(merchantId: 'demo-merchant');
    });
  });

  group('Degrading safely', () {
    test('every operation is a no-op while sync is switched off', () async {
      await cfg.setNeon(enabled: false);
      addTearDown(() => cfg.setNeon(enabled: true));

      final ping = await NeonSync.instance.ping();
      expect(ping.ok, isFalse);
      expect(ping.disabled, isTrue,
          reason: 'off is a normal state, not a failure to report');

      // None of these may touch the network or throw.
      expect(await NeonSync.instance.pull('customers'), isEmpty);
      expect(await NeonSync.instance.counts(), isEmpty);
      expect((await NeonSync.instance.push('customers', [])).disabled, isTrue);
      expect(await NeonSync.instance.pushSnapshot({}), ['Cloud sync is off']);
    });

    test('pushing no rows succeeds rather than erroring', () async {
      await cfg.setNeon(connUri: AppConfig.defaultNeonConnUri, enabled: true);
      final res = await NeonSync.instance.push('customers', const []);
      expect(res.ok, isTrue);
    });

    test('mode label names cloud sync without overstating the rest', () async {
      await cfg.setNeon(connUri: AppConfig.defaultNeonConnUri, enabled: true);
      expect(cfg.modeLabel, 'Cloud live');
    });
  });

  group('Ingest guards', () {
    test('refuses a table outside the sync set', () {
      expect(
        () => MunimDb.instance.ingest('sqlite_master', [{'x': 1}]),
        throwsArgumentError,
      );
    });

    test('the sync set matches what the cloud layer pushes', () {
      expect(MunimDb.syncTables.toSet(), NeonSync.tables.toSet());
    });
  });
}
