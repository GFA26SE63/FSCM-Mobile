import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:fscm_mobile/shared/widgets/labeled_field.dart';
import 'package:fscm_mobile/app/theme.dart';
import 'package:fscm_mobile/data/models/map_place.dart';
import 'package:fscm_mobile/data/models/retailer_declaration.dart';
import 'package:fscm_mobile/data/repositories/map_repository.dart';
import 'package:fscm_mobile/data/repositories/retailer_repository.dart';
import 'package:fscm_mobile/features/sales/declare/declare_retailer_screen.dart';

/// Map service stand-in; these tests never search or tap the map.
class _IdleMapRepository implements MapRepository {
  @override
  bool get isMapConfigured => false;
  @override
  bool get isSearchConfigured => false;
  @override
  String get tileUrlTemplate => '';
  @override
  Future<List<MapSuggestion>> search(String text) => throw UnimplementedError();
  @override
  Future<MapPlace> place(MapSuggestion suggestion) =>
      throw UnimplementedError();
  @override
  Future<String?> reverse(double latitude, double longitude) =>
      throw UnimplementedError();
}

/// Records the update body instead of calling the FSCM API.
class _CapturingRetailerRepository implements RetailerRepository {
  RetailerDeclarationInput? updated;
  SalesTerritory? declaredIn;

  @override
  Future<RetailerDeclaration> declare(
      RetailerDeclarationInput input, SalesTerritory territory) async {
    declaredIn = territory;
    return _draft;
  }

  @override
  Future<RetailerDeclaration> update(
      String retailerId, RetailerDeclarationInput input) async {
    updated = input;
    return _draft;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _draft = RetailerDeclaration.fromJson(<String, dynamic>{
  'id': 'retailer-1',
  'code': 'RD-1',
  'status': 'Draft',
  'name': 'Tạp hóa An Phú',
  'contactName': 'An',
  'phone': '0901234567',
  'email': 'an@example.com',
  'address': '1 Đường Nguyễn Huệ',
  'latitude': 10.77,
  'longitude': 106.7,
  'providerPlaceId': 'auto:1',
  'storeSizeSquareMeters': 30,
  'forecastRevenue': 1000000,
  'purchasingCapacity': 10,
  'purchaseFrequencyPerMonth': 4,
});

Future<void> _openForm(WidgetTester tester,
    {RetailerRepository? retailers,
    List<SalesTerritory> territories = const <SalesTerritory>[],
    Size size = const Size(360, 800),
    bool create = false,
    double textScale = 1}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final router = GoRouter(initialLocation: '/declare', routes: [
    GoRoute(
        path: '/',
        builder: (_, __) => const Text('Danh sách khai báo'),
        routes: [
          GoRoute(
              path: 'declare',
              builder: (_, __) =>
                  DeclareRetailerScreen(initial: create ? null : _draft)),
        ]),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      mapRepositoryProvider.overrideWithValue(_IdleMapRepository()),
      salesTerritoriesProvider.overrideWith((ref) async => territories),
      retailerModelTypesProvider
          .overrideWith((ref) async => const [RetailerTypeOption.groceryStore]),
      if (retailers != null)
        retailerRepositoryProvider.overrideWithValue(retailers),
    ],
    child: MaterialApp.router(
      theme: buildAppTheme(),
      routerConfig: router,
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> _openPicker(WidgetTester tester) async {
  await tester.tap(find.text('Chọn trên bản đồ'));
  await tester.pumpAndSettle();
  expect(find.text('Chọn vị trí điểm bán'), findsOneWidget);
}

Future<void> _saveDraft(WidgetTester tester) async {
  await tester.scrollUntilVisible(find.text('Lưu nháp'), 300,
      scrollable: find
          .descendant(
              of: find.byType(ListView), matching: find.byType(Scrollable))
          .first);
  await tester.ensureVisible(find.text('Lưu nháp'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Lưu nháp'));
  await tester.pumpAndSettle();
}

String _fieldText(WidgetTester tester, String label) => tester
    .widget<TextField>(find.descendant(
        of: find.widgetWithText(TextFormField, label),
        matching: find.byType(TextField)))
    .controller!
    .text;

SalesTerritory _territory(String id, String region) => SalesTerritory(
      salesGroupId: id,
      salesGroupCode: 'NHOM-BAN-HANG-$id',
      salesGroupName: 'Nhóm $id',
      regionId: 'region-$id',
      regionName: region,
    );

void main() {
  testWidgets('shelf-life sheet scrolls to its button above the keyboard',
      (tester) async {
    await _openForm(tester, size: const Size(320, 640), textScale: 2);
    final add = find.widgetWithText(TextButton, 'Thêm');
    await tester.scrollUntilVisible(add, 300,
        scrollable: find
            .descendant(
                of: find.byType(ListView), matching: find.byType(Scrollable))
            .first);
    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 280 * 3);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final submit =
        find.widgetWithText(FilledButton, 'Thêm yêu cầu hạn sử dụng');
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    expect(tester.getRect(submit).bottom, lessThanOrEqualTo(640 - 280));
  });

  testWidgets('long sales group labels fit at 320dp, text scale 2.0',
      (tester) async {
    final repository = _CapturingRetailerRepository();
    final territories = [
      _territory('1', 'Khu vực Đồng bằng sông Cửu Long mở rộng phía Tây'),
      _territory('2', 'Khu vực Duyên hải Nam Trung Bộ và Tây Nguyên'),
    ];
    await _openForm(tester,
        retailers: repository,
        territories: territories,
        create: true,
        size: const Size(320, 640),
        textScale: 2);
    final form = find
        .descendant(
            of: find.byType(ListView), matching: find.byType(Scrollable))
        .first;
    Future<void> fill(String label, String value) async {
      final field = find.widgetWithText(TextFormField, label);
      await tester.scrollUntilVisible(field, 200, scrollable: form);
      await tester.enterText(field, value);
    }

    await tester.scrollUntilVisible(find.text(territories.first.label), 200,
        scrollable: form);
    expect(tester.takeException(), isNull);
    // The whole label stays on screen instead of running off the right edge.
    expect(tester.getRect(find.text(territories.first.label)).right,
        lessThanOrEqualTo(320));
    // Nor is it cut off below the first line.
    final label =
        tester.renderObject<RenderBox>(find.text(territories.first.label));
    expect(label.size.height, label.getMinIntrinsicHeight(label.size.width));

    await tester.ensureVisible(find.text(territories.first.label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(territories.first.label));
    await tester.pumpAndSettle();
    // The other group is in the sheet, which scrolls at very large text.
    await tester.scrollUntilVisible(find.text(territories.last.label), 100,
        scrollable: find.descendant(
            of: find.byType(BottomSheet), matching: find.byType(Scrollable)));
    await tester.ensureVisible(find.text(territories.last.label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(territories.last.label).last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await fill('Tên điểm bán', 'Tạp hóa An Phú');
    await fill('Địa chỉ', '1 Đường Nguyễn Huệ');
    await fill('Người liên hệ', 'An');
    await fill('Số điện thoại', '0901234567');
    await fill('Email', 'an@example.com');
    await fill('Diện tích (m²)', '30');
    await fill('Số lần nhập / tháng', '4');
    // These labels sit above their fields at this text size.
    for (final (label, value) in [
      ('Doanh thu dự báo / tháng (VND)', '1000000'),
      ('Khả năng nhập (thùng / tháng)', '10'),
    ]) {
      final field = find.descendant(
          of: find.widgetWithText(LabeledField, label),
          matching: find.byType(TextFormField));
      await tester.scrollUntilVisible(field, 200, scrollable: form);
      await tester.enterText(field, value);
    }
    await _saveDraft(tester);
    expect(repository.declaredIn!.salesGroupId, '2');
  });

  testWidgets('Back keeps an edited declaration until discard is confirmed',
      (tester) async {
    await _openForm(tester);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Tên điểm bán'), 'Tên mới');
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Bỏ dữ liệu đang nhập?'), findsOneWidget);
    await tester.tap(find.text('Ở lại'));
    await tester.pumpAndSettle();
    expect(_fieldText(tester, 'Tên điểm bán'), 'Tên mới');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bỏ'));
    await tester.pumpAndSettle();
    expect(find.byType(DeclareRetailerScreen), findsNothing);
  });

  testWidgets('Back leaves an untouched declaration without asking',
      (tester) async {
    await _openForm(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Bỏ dữ liệu đang nhập?'), findsNothing);
  });

  testWidgets('cancelling the picker leaves the form unchanged',
      (tester) async {
    await _openForm(tester);
    await _openPicker(tester);
    await tester.enterText(find.byType(TextField), 'Bị hủy');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(_fieldText(tester, 'Địa chỉ'), '1 Đường Nguyễn Huệ');
    expect(_fieldText(tester, 'Tên điểm bán'), 'Tạp hóa An Phú');
    expect(find.text('Vị trí đã chọn: 10.770000, 106.700000'), findsOneWidget);
    expect(find.text('Địa chỉ đã đổi, cần xác nhận lại ghim.'), findsNothing);
  });

  testWidgets('reopening the picker shows the saved pin and address',
      (tester) async {
    await _openForm(tester);
    await _openPicker(tester);
    expect(find.text('Tọa độ: 10.770000, 106.700000'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '1 Đường Nguyễn Huệ');
    // The saved address was confirmed with this pin, so no extra check is asked.
    expect(find.byType(CheckboxListTile), findsNothing);
  });

  testWidgets(
      'confirming updates address and coordinates together, keeping other fields',
      (tester) async {
    await _openForm(tester);
    await _openPicker(tester);
    await tester.enterText(find.byType(TextField), '2 Đường Nguyễn Huệ');
    await tester.pump();
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(find.text('Dùng vị trí này'));
    await tester.pumpAndSettle();
    expect(find.text('Chọn vị trí điểm bán'), findsNothing);
    expect(_fieldText(tester, 'Địa chỉ'), '2 Đường Nguyễn Huệ');
    expect(_fieldText(tester, 'Tên điểm bán'), 'Tạp hóa An Phú');
    expect(find.text('Vị trí đã chọn: 10.770000, 106.700000'), findsOneWidget);
    expect(find.text('Địa chỉ đã đổi, cần xác nhận lại ghim.'), findsNothing);
  });

  testWidgets(
      'editing the address after a pin still asks to confirm the pin again',
      (tester) async {
    await _openForm(tester);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Địa chỉ'), '3 Đường Lê Lợi');
    await tester.pump();
    expect(find.text('Địa chỉ đã đổi, cần xác nhận lại ghim.'), findsOneWidget);
    await _openPicker(tester);
    // The typed address no longer matches the confirmed pin.
    expect(find.byType(CheckboxListTile), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Địa chỉ'), '1 Đường Nguyễn Huệ');
    await tester.pump();
    expect(find.text('Địa chỉ đã đổi, cần xác nhận lại ghim.'), findsNothing);
  });

  testWidgets('place reference survives an address edit that is typed back',
      (tester) async {
    final retailers = _CapturingRetailerRepository();
    await _openForm(tester, retailers: retailers);
    final address = find.widgetWithText(TextFormField, 'Địa chỉ');
    await tester.enterText(address, '1 Đường Nguyễn');
    await tester.pump();
    await tester.enterText(address, '1 Đường Nguyễn Huệ');
    await tester.pump();
    await _saveDraft(tester);
    final body = retailers.updated!.toJson();
    expect(body['address'], '1 Đường Nguyễn Huệ');
    expect(body['latitude'], 10.77);
    expect(body['longitude'], 106.7);
    expect(body['providerPlaceId'], 'auto:1');
    expect(find.text('Danh sách khai báo'), findsOneWidget);
  });

  testWidgets(
      'a manually confirmed address is saved without the old place reference',
      (tester) async {
    final retailers = _CapturingRetailerRepository();
    await _openForm(tester, retailers: retailers);
    await _openPicker(tester);
    await tester.enterText(find.byType(TextField), '2 Đường Nguyễn Huệ');
    await tester.pump();
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(find.text('Dùng vị trí này'));
    await tester.pumpAndSettle();
    // Choosing a location never submits the declaration by itself.
    expect(retailers.updated, isNull);
    await _saveDraft(tester);
    final body = retailers.updated!.toJson();
    expect(body['address'], '2 Đường Nguyễn Huệ');
    expect(body['latitude'], 10.77);
    expect(body['providerPlaceId'], isNull);
    expect(body['submitForReview'], isFalse);
  });
}
