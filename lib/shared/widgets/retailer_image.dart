import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:fscm_mobile/core/network/graphql_client.dart';
import 'package:fscm_mobile/data/remote/retailers_api.dart';
import 'package:fscm_mobile/data/repositories/data_version.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/widgets/dialogs.dart';

final retailerImageProvider =
    FutureProvider.autoDispose.family<String?, String>((ref, id) async {
  final response = await ref.watch(graphQlClientProvider).query(r'''
    query RetailerImage($id: UUID!) {
      entities { retailerProfile(retailerId: $id) { storefrontImageUrl } }
    }
  ''', variables: {'id': id}, operationName: 'RetailerImage');
  final entities = response['entities'] as Map;
  return (entities['retailerProfile'] as Map)['storefrontImageUrl'] as String?;
});

class RetailerImage extends ConsumerStatefulWidget {
  const RetailerImage({super.key, required this.id, this.editable = false});
  final String id;
  final bool editable;
  @override
  ConsumerState<RetailerImage> createState() => _RetailerImageState();
}

class _RetailerImageState extends ConsumerState<RetailerImage> {
  bool busy = false;
  Future<void> upload() async {
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null || !mounted) return;
      final ext = file.name.split('.').last.toLowerCase();
      final type = switch (ext) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        'webp' => 'image/webp',
        _ => ''
      };
      final length = await file.length();
      if (type.isEmpty || length == 0 || length > 10 * 1024 * 1024) {
        if (mounted) {
          showAppSnack(context, 'Chọn ảnh JPG, PNG hoặc WebP, tối đa 10 MB.',
              error: true);
        }
        return;
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() => busy = true);
      await ref
          .read(retailersApiProvider)
          .uploadStorefront(widget.id, bytes, file.name, type);
      ref.invalidate(retailerImageProvider(widget.id));
      ref.read(dataVersionProvider.notifier).state++;
      if (mounted) showAppSnack(context, 'Đã cập nhật ảnh mặt tiền.');
    } catch (_) {
      if (mounted) {
        showAppSnack(context,
            'Chưa xác nhận được ảnh đã tải lên. Hãy tải lại để kiểm tra.',
            error: true);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canUpload = ref
            .watch(currentUserProvider)
            ?.hasPermission('api:Retailers.SetStorefrontImage') ==
        true;
    final image = ref.watch(retailerImageProvider(widget.id));
    final url = image.valueOrNull;
    return Column(children: [
      if (url != null && url.isNotEmpty)
        Image.network(url,
            height: 160,
            fit: BoxFit.contain,
            errorBuilder: (_, error, stack) =>
                const Text('Không tải được ảnh mặt tiền.'))
      else if (image.isLoading)
        const CircularProgressIndicator()
      else
        Text(image.hasError
            ? 'Không tải được ảnh mặt tiền.'
            : 'Chưa có ảnh mặt tiền.'),
      TextButton(
          onPressed: () => ref.invalidate(retailerImageProvider(widget.id)),
          child: const Text('Làm mới ảnh')),
      if (widget.editable && canUpload)
        TextButton.icon(
            onPressed: busy ? null : upload,
            icon: const Icon(AppIcons.pickImage),
            label: Text(busy ? 'Đang tải ảnh…' : 'Cập nhật ảnh mặt tiền')),
    ]);
  }
}
