import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/network/api_transport.dart';
import 'package:fscm_mobile/core/network/graphql_client.dart';
import 'package:fscm_mobile/data/remote/product_images_api.dart';

class _Transport implements ApiTransport {
  final calls = <ApiRequest>[];
  @override
  Future<ApiResponse> send(ApiRequest request) async {
    calls.add(request);
    if (request.body is FormData) {
      final form = request.body! as FormData;
      expect(form.files.single.key, 'file');
      expect(form.files.single.value.contentType.toString(), 'image/png');
      // Consume the multipart stream as dio does; caller's form must remain reusable.
      await form.finalize().drain<void>();
      return const ApiResponse(
          statusCode: 200, data: {'imageUrl': 'signed-new'});
    }
    final after = ((request.body! as Map)['variables'] as Map)['after'];
    return ApiResponse(statusCode: 200, data: {
      'data': {
        'entities': {
          'products': {
            'nodes': after == null
                ? [
                    {'id': 'p1', 'imageUrl': 'signed-1'}
                  ]
                : [
                    {'id': 'p2', 'imageUrl': null}
                  ],
            'pageInfo': {
              'hasNextPage': after == null,
              'endCursor': after == null ? 'next' : 'end'
            },
          }
        }
      },
    });
  }
}

void main() {
  test('images use cursor GraphQL batches, including products without an image',
      () async {
    final transport = _Transport();
    final client = ApiClient(transport: transport, tokenReader: () => 'token');
    addTearDown(client.dispose);
    final api = ProductImagesApi(GraphQlClient(client), client);
    expect(await api.read(), {'p1': 'signed-1', 'p2': null});
    expect(transport.calls, hasLength(2));
    expect((transport.calls.first.body! as Map)['query'],
        contains('nodes { id imageUrl }'));
  });

  test(
      'image update sends a typed multipart command and rejects invalid files before HTTP',
      () async {
    final transport = _Transport();
    final client = ApiClient(transport: transport, tokenReader: () => 'token');
    addTearDown(client.dispose);
    final api = ProductImagesApi(GraphQlClient(client), client);
    await api.upload(
        'p1', Uint8List.fromList([137, 80, 78, 71]), 'photo.png', 'image/png');
    expect(transport.calls.single.path, '/products/p1/image');
    expect(transport.calls.single.headers['Authorization'], 'Bearer token');
    await expectLater(api.upload('p1', Uint8List(0), 'empty.png', 'image/png'),
        throwsA(isA<ApiException>()));
    await expectLater(
        api.upload(
            'p1', Uint8List(10 * 1024 * 1024 + 1), 'large.png', 'image/png'),
        throwsA(isA<ApiException>()));
    expect(transport.calls, hasLength(1));
  });
}
