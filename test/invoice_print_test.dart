import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/api_transport.dart';
import 'package:fscm_mobile/core/printing/label_printer.dart';
import 'package:fscm_mobile/core/printing/print_session.dart';

class _Transport implements ApiTransport {
  Object? response = '<!doctype html><html>Hóa đơn đã phát hành</html>';
  final requests = <ApiRequest>[];
  @override
  Future<ApiResponse> send(ApiRequest request) async {
    requests.add(request);
    return ApiResponse(statusCode: 200, data: response);
  }
}

class _Session implements PrintSession {
  String? html, title;
  bool closed = false;
  @override
  Future<void> showHtml(String html, String title) async {
    this.html = html;
    this.title = title;
  }

  @override
  void close() => closed = true;
}

void main() {
  test('invoice opens session before fetch and prints unchanged server HTML',
      () async {
    final transport = _Transport();
    final client =
        ApiClient(transport: transport, tokenReader: () => 'test-token');
    addTearDown(client.dispose);
    final session = _Session();
    final printer = LabelPrinter(client, openSession: () {
      expect(transport.requests, isEmpty);
      return session;
    });
    await printer.printInvoice('do-1', 'invoice-1', 'INV-001');
    expect(transport.requests.single.path,
        '/orders/do-1/delivery-plan/invoices/invoice-1/print');
    expect(transport.requests.single.method, 'GET');
    expect(transport.requests.single.body, isNull);
    expect(session.html, transport.response);
    expect(session.title, 'INV-001');
    expect(session.closed, isFalse);
  });

  test('invalid print response closes the opened session and reports error',
      () async {
    final transport = _Transport()..response = {'amount': 123};
    final client =
        ApiClient(transport: transport, tokenReader: () => 'test-token');
    addTearDown(client.dispose);
    final session = _Session();
    final printer = LabelPrinter(client, openSession: () => session);
    await expectLater(
        printer.printInvoice('do-1', 'invoice-1', 'INV-001'), throwsException);
    expect(session.closed, isTrue);
    expect(session.html, isNull);
  });
}
