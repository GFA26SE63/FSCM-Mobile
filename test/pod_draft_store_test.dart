import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:fscm_mobile/data/local/app_database.dart';
import 'package:fscm_mobile/data/local/pod_draft_store.dart';
import 'package:fscm_mobile/data/models/pod_inspection.dart';

void main() {
  late AppDatabase database;
  late String name;
  setUp(() {
    name = 'pod_test_${DateTime.now().microsecondsSinceEpoch}.db';
    database = AppDatabase(databaseName: name);
  });
  tearDown(() async {
    await database.close();
    await deleteDatabase(p.join(await getDatabasesPath(), name));
  });
  PodDraft draft() => PodDraft(operationKey: 'stable-key', sent: true, body: {
        'expectedVersion': 7,
        'qrCodes': ['CID-A', 'CID-B'],
        'inspection': {
          'damagedQrCodes': ['CID-B'],
          'reason': 'Hỏng vỏ',
          'goodsCustody': 'Driver'
        },
        'lines': [
          {'receivedQuantity': 2, 'damagedQuantity': 1}
        ],
      }, photos: [
        PodPhoto('evidence.jpg', 'image/jpeg',
            Uint8List.fromList(List.generate(350000, (i) => i % 256)))
      ]);

  test(
      'pending request and chunked evidence survive reopening, scoped by server and user',
      () async {
    final store = PodDraftStore(database, 'server-a|retailer-a');
    final original = draft();
    await store.save('shipment', original);
    await database.close();
    database = AppDatabase(databaseName: name);
    final restored =
        await PodDraftStore(database, 'server-a|retailer-a').read('shipment');
    expect(restored!.body, original.body);
    expect(restored.operationKey, 'stable-key');
    expect(restored.sent, isTrue);
    expect(restored.accepted, 1);
    expect(restored.photos.single.bytes, original.photos.single.bytes);
    expect(
        await PodDraftStore(database, 'server-b|retailer-a').read('shipment'),
        isNull);
    expect(
        await PodDraftStore(database, 'server-a|retailer-b').read('shipment'),
        isNull);
    final rows = await (await database.database).query(Tables.syncState);
    expect(
        rows.every((r) => (r['value'] as String).length <= 128 * 1024), isTrue);
  });

  test(
      'clear is limited to one shipment and detects missing stored photo chunks',
      () async {
    final store = PodDraftStore(database, 'https://server/a_b%|retailer');
    await store.save('one', draft());
    await store.save('one-other', draft());
    await store.clear('one');
    expect(await store.read('one'), isNull);
    expect(await store.read('one-other'), isNotNull);
    await (await database.database).delete(Tables.syncState,
        where: 'key = ?', whereArgs: ['${store.key('one-other')}.0.0']);
    await expectLater(store.read('one-other'), throwsFormatException);
  });
}
