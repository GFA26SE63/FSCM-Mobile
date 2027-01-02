import 'dart:typed_data';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/widgets/dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:fscm_mobile/core/auth/user_role.dart';
import 'package:fscm_mobile/core/network/network_monitor.dart';
import 'package:fscm_mobile/data/remote/product_images_api.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';

class ProductImage extends ConsumerWidget {
  const ProductImage(
      {super.key, required this.productId, required this.name, this.size = 56});
  final String productId;
  final String name;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final online = ref.watch(networkMonitorProvider).online;
    final images = online ? ref.watch(productImagesProvider) : null;
    final url = images?.valueOrNull?[productId];
    Widget fallback(String text, {bool retry = false}) => Center(
            child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(AppIcons.image),
            if (size > 100) Text(text, textAlign: TextAlign.center),
            if (retry && size > 100)
              TextButton(
                  onPressed: () => ref.invalidate(productImagesProvider),
                  child: const Text('Tải lại ảnh')),
          ],
        ));
    return SizedBox(
        width: size,
        height: size,
        child: Semantics(
            label: 'Ảnh $name',
            child: url == null || url.isEmpty
                ? images?.isLoading == true
                    ? const Center(child: CircularProgressIndicator())
                    : fallback(
                        !online
                            ? 'Kết nối mạng để tải ảnh'
                            : images?.hasError == true
                                ? 'Không tải được ảnh'
                                : 'Chưa có ảnh',
                        retry: images?.hasError == true)
                : Image.network(url,
                    fit: BoxFit.contain,
                    loadingBuilder: (context, child, loading) => loading == null
                        ? child
                        : const Center(child: CircularProgressIndicator()),
                    errorBuilder: (context, error, stack) =>
                        fallback('Không tải được ảnh', retry: true))));
  }
}

/// Shared by catalog details and order details. The server enforces the same operation grant.
class ProductImageEditor extends ConsumerStatefulWidget {
  const ProductImageEditor(
      {super.key, required this.productId, required this.name});
  final String productId;
  final String name;
  @override
  ConsumerState<ProductImageEditor> createState() => _ProductImageEditorState();
}

class _ProductImageEditorState extends ConsumerState<ProductImageEditor> {
  Uint8List? _bytes;
  String _name = '';
  String _type = '';
  String? _error;
  bool _busy = false;

  Future<void> _choose() async {
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null || !mounted) return;
      if (await file.length() > 10 * 1024 * 1024) {
        throw Exception('Ảnh vượt quá 10 MB.');
      }
      final bytes = await file.readAsBytes();
      final extension = file.name.split('.').last.toLowerCase();
      final type = switch (extension) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        'webp' => 'image/webp',
        _ => '',
      };
      if (type.isEmpty || bytes.isEmpty) {
        throw Exception('Chỉ nhận ảnh JPG, PNG hoặc WebP không rỗng.');
      }
      if (mounted) {
        setState(() {
          _bytes = bytes;
          _name = file.name;
          _type = type;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Không chọn được ảnh. Chọn JPG, PNG hoặc WebP, tối đa 10 MB.');
      }
    }
  }

  Future<void> _save() async {
    if (_busy || _bytes == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(productImagesApiProvider)
          .upload(widget.productId, _bytes!, _name, _type);
      ref.invalidate(productImagesProvider);
      if (mounted) {
        setState(() => _bytes = null);
        showAppSnack(context, 'Đã cập nhật ảnh sản phẩm.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Chưa xác nhận được kết quả tải ảnh. Tải lại ảnh để kiểm tra trước khi thử lại.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final canEdit = user != null &&
        (user.role == UserRole.admin ||
            user.hasPermission('api:Products.SetImage'));
    final online = ref.watch(networkMonitorProvider).online;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      ProductImage(productId: widget.productId, name: widget.name, size: 180),
      TextButton(
          onPressed: online && !_busy
              ? () => ref.invalidate(productImagesProvider)
              : null,
          child: const Text('Làm mới ảnh')),
      if (canEdit) ...[
        if (_bytes != null)
          Image.memory(_bytes!,
              width: 180,
              height: 140,
              fit: BoxFit.contain,
              errorBuilder: (_, error, stack) =>
                  const Text('Không xem trước được ảnh đã chọn.')),
        const Text('JPG, PNG hoặc WebP · tối đa 10 MB.'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          TextButton(
              onPressed: online && !_busy ? _choose : null,
              child: const Text('Chọn ảnh')),
          if (_bytes != null) ...[
            TextButton(
                onPressed: _busy ? null : () => setState(() => _bytes = null),
                child: const Text('Bỏ ảnh đã chọn')),
            FilledButton(
                onPressed: online && !_busy ? _save : null,
                child: Text(_busy ? 'Đang tải ảnh…' : 'Lưu ảnh sản phẩm')),
          ],
        ]),
        if (_error != null)
          Text(_error!, semanticsLabel: 'Lỗi tải ảnh: $_error'),
      ],
    ]);
  }
}
