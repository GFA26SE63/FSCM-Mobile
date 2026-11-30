import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/network/graphql_client.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';

final productImagesApiProvider = Provider((ref) => ProductImagesApi(
    ref.watch(graphQlClientProvider), ref.watch(apiClientProvider)));

/// Signed URLs are online display data, never persisted into the offline snapshot.
/// One paginated batch is shared by the catalog, order rows and product details.
final productImagesProvider =
    FutureProvider.autoDispose<Map<String, String?>>((ref) async {
  if (ref.watch(currentUserProvider) == null) return {};
  final timer =
      Timer.periodic(const Duration(seconds: 45), (_) => ref.invalidateSelf());
  ref.onDispose(timer.cancel);
  return ref.watch(productImagesApiProvider).read();
});

class ProductImagesApi {
  ProductImagesApi(this._graphQl, this._client);
  final GraphQlClient _graphQl;
  final ApiClient _client;

  Future<Map<String, String?>> read() async {
    final images = <String, String?>{};
    String? after;
    do {
      final data = await _graphQl.query(r'''
        query ProductImages($after: String) {
          entities { products(first: 50, after: $after, order: [{ id: ASC }]) {
            nodes { id imageUrl }
            pageInfo { hasNextPage endCursor }
          } }
        }
      ''', variables: {'after': after}, operationName: 'ProductImages');
      final page = asMap(asMap(data['entities'])['products']);
      if (page['nodes'] is! List || page['pageInfo'] is! Map) {
        throw const ApiException(
            kind: ApiErrorKind.server, message: 'Không tải được ảnh sản phẩm.');
      }
      for (final row in (page['nodes'] as List).map(asMap)) {
        images[asStr(row['id'])] = row['imageUrl'] as String?;
      }
      final info = asMap(page['pageInfo']);
      final next = info['endCursor'] as String?;
      if (info['hasNextPage'] != true) break;
      if (next == null || next == after) {
        throw const ApiException(
            kind: ApiErrorKind.server,
            message: 'Phân trang ảnh sản phẩm không hợp lệ.');
      }
      after = next;
    } while (true);
    return images;
  }

  Future<void> upload(String productId, Uint8List bytes, String name,
      String contentType) async {
    if (bytes.isEmpty ||
        bytes.length > 10 * 1024 * 1024 ||
        !['image/jpeg', 'image/png', 'image/webp'].contains(contentType)) {
      throw const ApiException(
          kind: ApiErrorKind.validation,
          message: 'Chọn ảnh JPG, PNG hoặc WebP không rỗng, tối đa 10 MB.');
    }
    await _client.post('/products/${Uri.encodeComponent(productId)}/image',
        body: FormData.fromMap({
          'file': MultipartFile.fromBytes(bytes,
              filename: name, contentType: DioMediaType.parse(contentType)),
        }));
  }
}
