import 'dart:typed_data';
import 'package:image_picker/image_picker.dart';
import 'package:fscm_mobile/shared/widgets/kv_row.dart';
import 'package:fscm_mobile/shared/widgets/labeled_field.dart';
import 'package:fscm_mobile/shared/widgets/app_select.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:fscm_mobile/shared/widgets/unsaved_guard.dart';
import 'package:fscm_mobile/data/remote/retailers_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/utils/money.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/data/models/retailer_declaration.dart';
import 'package:fscm_mobile/data/models/map_place.dart';
import 'package:fscm_mobile/data/repositories/data_version.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/data/repositories/retailer_repository.dart';
import 'package:fscm_mobile/features/sales/declare/declaration_errors.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/dialogs.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/shared/widgets/section_title.dart';
import 'package:fscm_mobile/shared/widgets/search_picker_field.dart';
import 'package:fscm_mobile/shared/widgets/map_location_picker.dart';

/// "Khai báo điểm bán mới" (`POST /retailers`) or edit of a Draft / Rejected
/// declaration (`PUT /retailers/{id}/declaration`). Sales can save a draft or
/// submit for Admin / Operator review; submitting needs at least one MLOR.
class DeclareRetailerScreen extends ConsumerStatefulWidget {
  const DeclareRetailerScreen({super.key, this.initial});

  /// Declaration being edited; null when creating a new one.
  final RetailerDeclaration? initial;

  @override
  ConsumerState<DeclareRetailerScreen> createState() =>
      _DeclareRetailerScreenState();
}

class _DeclareRetailerScreenState extends ConsumerState<DeclareRetailerScreen> {
  final GlobalKey<FormState> _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _address;
  late final TextEditingController _contact;
  late final TextEditingController _phone;
  late final TextEditingController _email;
  late final TextEditingController _area;
  late final TextEditingController _forecast;
  late final TextEditingController _capacity;
  late final TextEditingController _frequency;
  late final TextEditingController _note;
  String? _modelCode;
  late List<MlorDeclaration> _mlors;
  String? _salesGroupId;
  DeclarationConflict? _conflict;
  String? _conflictValue;
  bool _busy = false;
  Uint8List? _photo;
  String _photoName = '';
  String _photoType = '';
  double? _latitude;
  double? _longitude;
  String? _providerPlaceId;
  // Address and place reference confirmed together with the pin.
  String? _locationPlaceId;
  String _locationAddress = '';
  bool _locationNeedsReview = false;

  bool get _isEdit => widget.initial != null;

  List<TextEditingController> get _controllers => <TextEditingController>[
        _name,
        _address,
        _contact,
        _phone,
        _email,
        _area,
        _forecast,
        _capacity,
        _frequency,
        _note
      ];

  /// Everything the user can change, to tell an edited form from a fresh one.
  String _snapshot() => <Object?>[
        for (final c in _controllers) c.text,
        _modelCode,
        _salesGroupId,
        _latitude,
        _longitude,
        _photo?.length,
        for (final m in _mlors)
          '${m.productCategoryId}/${m.productId}/${m.minimumLifeRatio}/${m.minimumLifeHours}',
      ].join('\n');

  late final String _initialSnapshot;

  @override
  void initState() {
    super.initState();
    final d = widget.initial;
    String num(double v) => v == 0 ? '' : v.toStringAsFixed(v % 1 == 0 ? 0 : 2);
    _name = TextEditingController(text: d?.name ?? '');
    _address = TextEditingController(text: d?.address ?? '');
    _latitude = d?.latitude;
    _longitude = d?.longitude;
    _providerPlaceId = d?.providerPlaceId;
    _locationPlaceId = d?.providerPlaceId;
    _locationAddress = d?.address.trim() ?? '';
    _contact = TextEditingController(text: d?.contactName ?? '');
    _phone = TextEditingController(text: d?.phone ?? '');
    _email = TextEditingController(text: d?.email ?? '');
    _area = TextEditingController(
        text: d == null ? '' : num(d.storeSizeSquareMeters));
    _forecast = TextEditingController(
        text: d == null || d.forecastRevenue == 0
            ? ''
            : d.forecastRevenue.round().toString());
    _capacity =
        TextEditingController(text: d == null ? '' : num(d.purchasingCapacity));
    _frequency = TextEditingController(
        text: d == null ? '4' : d.purchaseFrequencyPerMonth.toString());
    _note = TextEditingController(text: d?.assessmentNote ?? '');
    _modelCode = d?.retailerType.code;
    _mlors = List<MlorDeclaration>.of(d?.mlorDeclarations ?? const []);
    _initialSnapshot = _snapshot();
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  /// The server's duplicate error for [field], while the input still holds the
  /// value it rejected.
  String? _conflictFor(String field, String value) =>
      _conflict?.field == field && _conflictValue == value
          ? _conflict!.message
          : null;

  String? _required(String? v, String message) =>
      (v == null || v.trim().isEmpty) ? message : null;

  static String _digits(String v) => v.replaceAll(RegExp(r'[^0-9]'), '');

  static double? _decimal(String v) =>
      double.tryParse(v.trim().replaceAll(',', '.'));

  List<RetailerTypeOption> _modelOptions(List<RetailerTypeOption> configured) {
    final saved = widget.initial?.retailerType;
    return [
      ...configured
          .where((model) => model.enabled || model.code == saved?.code),
      if (saved != null && !configured.any((model) => model.code == saved.code))
        saved,
    ];
  }

  RetailerTypeOption? _selectedModel(List<RetailerTypeOption> options) {
    for (final option in options) {
      if (option.code == _modelCode) return option;
    }
    return _modelCode == null && options.isNotEmpty ? options.first : null;
  }

  RetailerDeclarationInput _input(RetailerTypeOption model,
          {required bool submit}) =>
      RetailerDeclarationInput(
        name: _name.text.trim(),
        contactName: _contact.text.trim(),
        phone: _digits(_phone.text),
        email: _email.text.trim().toLowerCase(),
        address: _address.text.trim(),
        latitude: _latitude,
        longitude: _longitude,
        providerPlaceId: _providerPlaceId,
        retailerType: model,
        forecastRevenue: (Money.parse(_forecast.text) ?? 0).toDouble(),
        storeSizeSquareMeters: _decimal(_area.text) ?? 0,
        purchasingCapacity: _decimal(_capacity.text) ?? 0,
        purchaseFrequencyPerMonth: int.tryParse(_frequency.text.trim()) ?? 0,
        assessmentNote: _note.text.trim(),
        mlorDeclarations: _mlors,
        submitForReview: submit,
      );

  Future<void> _pickLocation() async {
    final selected =
        await Navigator.of(context).push<MapPlace>(MaterialPageRoute(
      builder: (_) => MapLocationPicker(
        address: _address.text.trim(),
        initial: MapPlace.validCoordinates(_latitude, _longitude)
            ? MapPlace(
                latitude: _latitude!,
                longitude: _longitude!,
                address: _locationAddress,
                providerPlaceId: _locationPlaceId)
            : null,
      ),
    ));
    if (!mounted || selected == null) {
      return;
    }
    setState(() {
      _address.text = selected.address;
      _latitude = selected.latitude;
      _longitude = selected.longitude;
      _providerPlaceId = selected.providerPlaceId;
      _locationPlaceId = selected.providerPlaceId;
      _locationAddress = selected.address.trim();
      _locationNeedsReview = false;
    });
  }

  Future<void> _pickPhoto() async {
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null) return;
      final ext = file.name.split('.').last.toLowerCase();
      final type = switch (ext) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        'webp' => 'image/webp',
        _ => ''
      };
      if (type.isEmpty ||
          await file.length() > 10 * 1024 * 1024 ||
          await file.length() == 0) {
        if (mounted) {
          showAppSnack(context, 'Chọn ảnh JPG, PNG hoặc WebP, tối đa 10 MB.',
              error: true);
        }
        return;
      }
      final bytes = await file.readAsBytes();
      if (mounted) {
        setState(() {
          _photo = bytes;
          _photoName = file.name;
          _photoType = type;
        });
      }
    } catch (_) {
      if (mounted) showAppSnack(context, 'Không thể chọn ảnh.', error: true);
    }
  }

  Future<void> _save({required bool submit}) async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final configured = ref.read(retailerModelTypesProvider).asData?.value;
    final model =
        configured == null ? null : _selectedModel(_modelOptions(configured));
    if (model == null) {
      showAppSnack(context, 'Vui lòng chọn loại mô hình điểm bán.',
          error: true);
      return;
    }
    if (_locationNeedsReview) {
      showAppSnack(
          context, 'Địa chỉ đã thay đổi. Hãy xác nhận lại vị trí trên bản đồ.',
          error: true);
      return;
    }
    if (submit && _mlors.isEmpty) {
      showAppSnack(context,
          'Cần ít nhất một yêu cầu hạn sử dụng (danh mục hoặc SKU) để gửi duyệt.',
          error: true);
      return;
    }
    final repo = ref.read(retailerRepositoryProvider);
    setState(() => _busy = true);
    try {
      final RetailerDeclaration result;
      if (_isEdit) {
        result = await repo.update(
            widget.initial!.id, _input(model, submit: submit));
      } else {
        final territories = await ref.read(salesTerritoriesProvider.future);
        final territory = territories.firstWhere(
            (t) => t.salesGroupId == _salesGroupId,
            orElse: () => territories.first);
        result = await repo.declare(_input(model, submit: submit), territory);
      }
      var imageFailed = false;
      if (_photo != null) {
        try {
          await ref
              .read(retailersApiProvider)
              .uploadStorefront(result.id, _photo!, _photoName, _photoType);
        } catch (_) {
          imageFailed = true;
        }
      }
      ref.read(dataVersionProvider.notifier).state++;
      if (!mounted) return;
      if (imageFailed) {
        showAppSnack(context,
            'Đã lưu khai báo ${result.code}, nhưng chưa tải được ảnh. Mở danh sách khai báo để thử lại.',
            error: true);
        context.pop();
        return;
      }
      showAppSnack(
          context,
          submit
              ? 'Đã gửi khai báo ${result.code}. Chờ quản trị viên / nhân viên vận hành duyệt.'
              : 'Đã lưu nháp ${result.code}.');
      context.pop();
    } on ApiException catch (e) {
      if (!mounted) return;
      final conflict = declarationConflictOf(e);
      if (conflict == null) {
        showAppSnack(context, e.message, error: true);
        return;
      }
      // Remember the rejected value so the error shows under that input and
      // clears as soon as Sales changes it.
      setState(() {
        _conflict = conflict;
        _conflictValue = switch (conflict.field) {
          'phone' => _digits(_phone.text),
          'email' => _email.text.trim().toLowerCase(),
          'name' => _name.text.trim().toLowerCase(),
          _ => null,
        };
      });
      _form.currentState?.validate();
      showAppSnack(context, conflict.message, error: true);
    } on StateError {
      if (mounted) {
        showAppSnack(context, 'Tài khoản chưa được gán nhóm bán hàng nào.',
            error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addMlor() async {
    final entry = await showModalBottomSheet<MlorDeclaration>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _MlorEditor(
        existing: _mlors,
      ),
    );
    if (entry != null) {
      setState(() => _mlors = <MlorDeclaration>[..._mlors, entry]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final territories = ref.watch(salesTerritoriesProvider);
    final models = ref.watch(retailerModelTypesProvider);
    final options = _modelOptions(models.asData?.value ?? const []);
    final selectedModel = _selectedModel(options);
    final initial = widget.initial;
    final canUploadPhoto = ref
            .watch(currentUserProvider)
            ?.hasPermission('api:Retailers.SetStorefrontImage') ==
        true;
    return UnsavedGuard(
        isDirty: () => _snapshot() != _initialSnapshot,
        busy: _busy,
        watch: _controllers,
        child: AppScaffold(
          appBar: AppHeader(
              title: Text(_isEdit
                  ? 'Sửa khai báo ${initial!.code}'
                  : 'Khai báo điểm bán mới')),
          body: Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, 32),
              children: <Widget>[
                const GuideBanner(
                  title: 'Quy trình duyệt',
                  text:
                      'Gửi quản trị viên / nhân viên vận hành duyệt. Sau khi duyệt, hệ thống cấp mã điểm bán 8 chữ số và tạo tài khoản điểm bán trên ứng dụng, email thông báo được gửi tới địa chỉ bên dưới.',
                ),
                if (initial?.status == DeclarationStatus.rejected &&
                    initial!.reviewReason.isNotEmpty)
                  InfoBanner(
                      tone: StatusTone.danger,
                      title: 'Lý do từ chối',
                      text: initial.reviewReason),
                if (!_isEdit) _territoryField(territories),
                const SectionTitle('Ảnh mặt tiền'),
                AppCard(
                    child: Column(children: [
                  if (_photo != null)
                    Image.memory(_photo!, height: 160, fit: BoxFit.contain)
                  else if (initial?.storefrontImageUrl != null)
                    Image.network(initial!.storefrontImageUrl!,
                        height: 160,
                        errorBuilder: (_, error, stack) =>
                            const Text('Không tải được ảnh')),
                  TextButton.icon(
                      onPressed: _busy || !canUploadPhoto ? null : _pickPhoto,
                      icon: const Icon(AppIcons.pickImage),
                      label: const Text('Chọn ảnh mặt tiền')),
                  const Text('JPG, PNG hoặc WebP · tối đa 10 MB.'),
                  if (!canUploadPhoto)
                    const Text('Tài khoản chưa được cấp quyền tải ảnh.'),
                  if (_photo != null)
                    TextButton(
                        onPressed:
                            _busy ? null : () => setState(() => _photo = null),
                        child: const Text('Bỏ ảnh đã chọn')),
                ])),
                const SectionTitle('Thông tin điểm bán'),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      TextFormField(
                          controller: _name,
                          decoration:
                              const InputDecoration(labelText: 'Tên điểm bán'),
                          validator: (v) => (v == null || v.trim().length < 2)
                              ? 'Tên điểm bán tối thiểu 2 ký tự'
                              : _conflictFor('name', v.trim().toLowerCase())),
                      const SizedBox(height: AppSpacing.s10),
                      TextFormField(
                          controller: _address,
                          readOnly: _busy,
                          onChanged: (value) {
                            // A manually edited address is not a verified provider place.
                            setState(() {
                              _providerPlaceId =
                                  value.trim() == _locationAddress
                                      ? _locationPlaceId
                                      : null;
                              _locationNeedsReview = MapPlace.validCoordinates(
                                      _latitude, _longitude) &&
                                  value.trim() != _locationAddress;
                            });
                          },
                          decoration:
                              const InputDecoration(labelText: 'Địa chỉ'),
                          validator: (v) => _required(v, 'Nhập địa chỉ')),
                      const SizedBox(height: AppSpacing.s6),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _pickLocation,
                        icon: const Icon(AppIcons.map),
                        label: const Text('Chọn trên bản đồ'),
                      ),
                      if (MapPlace.validCoordinates(_latitude, _longitude))
                        Text(
                            'Vị trí đã chọn: ${_latitude!.toStringAsFixed(6)}, ${_longitude!.toStringAsFixed(6)}',
                            style: AppText.mutedSmall),
                      if (_locationNeedsReview)
                        Text('Địa chỉ đã đổi, cần xác nhận lại ghim.',
                            style: AppText.bodySmall
                                .copyWith(color: AppColors.danger)),
                      const SizedBox(height: AppSpacing.s10),
                      TextFormField(
                          controller: _contact,
                          decoration:
                              const InputDecoration(labelText: 'Người liên hệ'),
                          validator: (v) => _required(v, 'Nhập người liên hệ')),
                      const SizedBox(height: AppSpacing.s10),
                      TextFormField(
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                            labelText: 'Số điện thoại',
                            helperText: 'Dùng để điểm bán đăng nhập lần đầu'),
                        validator: (v) {
                          final d = _digits(v ?? '');
                          if (!(d.length == 10 && d.startsWith('0'))) {
                            return 'Số điện thoại gồm 10 chữ số, bắt đầu bằng 0';
                          }
                          return _conflictFor('phone', d);
                        },
                      ),
                      const SizedBox(height: AppSpacing.s10),
                      TextFormField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                            labelText: 'Email',
                            helperText:
                                'Nhận thông báo tạo tài khoản và mã OTP'),
                        validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                .hasMatch((v ?? '').trim())
                            ? _conflictFor(
                                'email', (v ?? '').trim().toLowerCase())
                            : 'Nhập email hợp lệ',
                      ),
                    ],
                  ),
                ),
                const SectionTitle('Đánh giá tiềm năng'),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      AppSelectField<String>(
                          key: ValueKey(selectedModel?.code),
                          label: 'Loại mô hình',
                          value: selectedModel?.code,
                          options: {
                            for (final model in options)
                              model.code: model.label,
                          },
                          validator: (value) =>
                              _required(value, 'Chọn loại mô hình'),
                          onChanged: _busy || models.asData == null
                              ? null
                              : (value) => setState(() => _modelCode = value)),
                      if (models.isLoading) const LinearProgressIndicator(),
                      if (models.hasError)
                        TextButton(
                          onPressed: () =>
                              ref.invalidate(retailerModelTypesProvider),
                          child: const Text(
                              'Không tải được loại mô hình. Thử lại'),
                        ),
                      const SizedBox(height: AppSpacing.s10),
                      LayoutBuilder(
                        builder: (context, box) {
                          final area = TextFormField(
                            controller: _area,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: const InputDecoration(
                                labelText: 'Diện tích (m²)',
                                helperText: '<30 S · 30–60 M · >60 L'),
                            validator: (v) => (_decimal(v ?? '') ?? 0) > 0
                                ? null
                                : 'Nhập diện tích > 0',
                          );
                          final frequency = TextFormField(
                            controller: _frequency,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                                labelText: 'Số lần nhập / tháng',
                                helperText: '1 lần/tuần ≈ 4'),
                            validator: (v) =>
                                (int.tryParse((v ?? '').trim()) ?? 0) > 0
                                    ? null
                                    : 'Nhập số > 0',
                          );
                          // Side by side only when both helper texts fit.
                          if (box.maxWidth < 340) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                area,
                                const SizedBox(height: AppSpacing.s10),
                                frequency,
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Expanded(child: area),
                              const SizedBox(width: AppSpacing.s10),
                              Expanded(child: frequency),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: AppSpacing.s10),
                      LabeledField('Doanh thu dự báo / tháng (VND)',
                          builder: (labelText) => TextFormField(
                                controller: _forecast,
                                keyboardType: TextInputType.number,
                                decoration:
                                    InputDecoration(labelText: labelText),
                                validator: (v) => Money.parse(v ?? '') == null
                                    ? 'Nhập doanh thu dự báo'
                                    : null,
                              )),
                      const SizedBox(height: AppSpacing.s10),
                      LabeledField('Khả năng nhập (thùng / tháng)',
                          builder: (labelText) => TextFormField(
                                controller: _capacity,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                decoration:
                                    InputDecoration(labelText: labelText),
                                validator: (v) => (_decimal(v ?? '') ?? -1) >= 0
                                    ? null
                                    : 'Nhập khả năng nhập hàng',
                              )),
                      const SizedBox(height: AppSpacing.s10),
                      LabeledField('Ghi chú đánh giá',
                          builder: (labelText) => TextFormField(
                                controller: _note,
                                maxLines: 3,
                                decoration: InputDecoration(
                                    labelText: labelText,
                                    hintText: 'Vị trí, đối thủ gần đó...'),
                              )),
                    ],
                  ),
                ),
                SectionTitle('Yêu cầu hạn sử dụng tối thiểu (MLOR)',
                    trailing: TextButton.icon(
                        onPressed: _busy ? null : _addMlor,
                        icon: const Icon(AppIcons.add),
                        label: const Text('Thêm'))),
                if (_mlors.isEmpty)
                  const InfoBanner(
                      tone: StatusTone.warning,
                      text:
                          'Chưa có yêu cầu hạn sử dụng. Có thể lưu nháp, nhưng cần ít nhất 1 dòng để gửi duyệt.'),
                for (var i = 0; i < _mlors.length; i++)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                        _mlors[i].isSku ? AppIcons.qrCode : AppIcons.category),
                    title: Text(_mlors[i].label.isEmpty
                        ? (_mlors[i].isSku ? 'SKU' : 'Ngành hàng')
                        : _mlors[i].label),
                    subtitle: Text(
                        'Tối thiểu ${(_mlors[i].minimumLifeRatio * 100).round()}% hạn dùng'
                        '${_mlors[i].minimumLifeHours == null ? '' : ' · ${_mlors[i].minimumLifeHours} giờ'}'),
                    trailing: IconButton(
                      tooltip: 'Xóa yêu cầu hạn sử dụng',
                      icon: const Icon(AppIcons.delete),
                      onPressed: _busy
                          ? null
                          : () => setState(() => _mlors =
                              List<MlorDeclaration>.of(_mlors)..removeAt(i)),
                    ),
                  ),
                const SizedBox(height: AppSpacing.xl),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton(
                          onPressed: _busy || models.asData == null
                              ? null
                              : () => _save(submit: false),
                          child: const Text('Lưu nháp')),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: FilledButton(
                          onPressed: _busy || models.asData == null
                              ? null
                              : () => _save(submit: true),
                          child: Text(_busy ? 'Đang gửi...' : 'Gửi duyệt')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ));
  }

  Widget _territoryField(AsyncValue<List<SalesTerritory>> territories) =>
      territories.when(
        loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: LinearProgressIndicator()),
        error: (e, _) => InfoBanner(
            tone: StatusTone.danger,
            title: 'Không tải được nhóm bán hàng',
            text: ApiException.describe(e)),
        data: (list) {
          if (list.isEmpty) {
            return const InfoBanner(
                tone: StatusTone.danger,
                text:
                    'Tài khoản chưa được gán nhóm bán hàng nào nên chưa khai báo được điểm bán.');
          }
          _salesGroupId ??= list.first.salesGroupId;
          return AppSelectField<String>(
              label: 'Nhóm bán hàng · khu vực',
              value: _salesGroupId,
              options: {
                for (final t in list) t.salesGroupId: t.label,
              },
              onChanged: (v) => setState(() => _salesGroupId = v));
        },
      );
}

/// Bottom sheet that builds one MLOR entry (Category or SKU scope).
class _MlorEditor extends ConsumerStatefulWidget {
  const _MlorEditor({required this.existing});

  final List<MlorDeclaration> existing;

  @override
  ConsumerState<_MlorEditor> createState() => _MlorEditorState();
}

class _MlorEditorState extends ConsumerState<_MlorEditor> {
  final GlobalKey<FormState> _form = GlobalKey<FormState>();
  final TextEditingController _percent = TextEditingController(text: '60');
  final TextEditingController _hours = TextEditingController();
  bool _sku = false;
  MlorScopeOption? _option;

  @override
  void dispose() {
    _percent.dispose();
    _hours.dispose();
    super.dispose();
  }

  bool _duplicate(MlorScopeOption o) => widget.existing
      .any((e) => _sku ? e.productId == o.id : e.productCategoryId == o.id);

  void _confirm() {
    if (!(_form.currentState?.validate() ?? false)) return;
    final o = _option!;
    Navigator.of(context).pop(MlorDeclaration(
      productCategoryId: _sku ? null : o.id,
      productId: _sku ? o.id : null,
      minimumLifeRatio: int.parse(_percent.text.trim()) / 100,
      minimumLifeHours: _sku && _hours.text.trim().isNotEmpty
          ? int.parse(_hours.text.trim())
          : null,
      label: '${_sku ? 'SKU' : 'Ngành hàng'} ${o.label}',
    ));
  }

  @override
  Widget build(BuildContext context) {
    final options =
        ref.watch(_sku ? mlorProductsProvider : mlorCategoriesProvider);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg,
          AppSpacing.lg + MediaQuery.of(context).viewInsets.bottom),
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text('Thêm yêu cầu hạn sử dụng',
                style: AppText.sectionTitle.copyWith(fontSize: 16)),
            const SizedBox(height: AppSpacing.md),
            SegmentedButton<bool>(
              // The tick costs the room the label needs.
              showSelectedIcon: !isHugeText(context),
              segments: const <ButtonSegment<bool>>[
                ButtonSegment<bool>(
                    value: false,
                    label: FittedBox(
                        fit: BoxFit.scaleDown, child: Text('Ngành hàng'))),
                ButtonSegment<bool>(value: true, label: Text('SKU')),
              ],
              selected: <bool>{_sku},
              onSelectionChanged: (s) => setState(() {
                _sku = s.first;
                _option = null;
              }),
            ),
            const SizedBox(height: AppSpacing.md),
            options.when(
              loading: () => const LinearProgressIndicator(),
              error: (e, _) => Text(ApiException.describe(e),
                  style: AppText.muted.copyWith(color: AppColors.danger)),
              data: (list) => SearchPickerField<MlorScopeOption>(
                key: ValueKey<bool>(_sku),
                initialValue: _option,
                label: _sku ? 'Chọn SKU' : 'Chọn ngành hàng',
                options: list,
                labelOf: (o) => o.label,
                onChanged: (v) => setState(() => _option = v),
                validator: (v) {
                  if (v == null) return 'Chọn phạm vi áp dụng';
                  if (_duplicate(v)) {
                    return 'Phạm vi này đã có yêu cầu hạn sử dụng';
                  }
                  return null;
                },
              ),
            ),
            const SizedBox(height: AppSpacing.s10),
            LabeledField('Hạn dùng còn lại tối thiểu (%)',
                builder: (labelText) => TextFormField(
                      controller: _percent,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                          labelText: labelText, helperText: 'Từ 1 đến 99'),
                      validator: (v) {
                        final p = int.tryParse((v ?? '').trim());
                        return p != null && p > 0 && p < 100
                            ? null
                            : 'Nhập 1–99';
                      },
                    )),
            if (_sku) ...<Widget>[
              const SizedBox(height: AppSpacing.s10),
              TextFormField(
                controller: _hours,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                    labelText: 'Số giờ tối thiểu (không bắt buộc)',
                    helperText: _option?.shelfLifeHours == null
                        ? null
                        : 'Tối đa ${_option!.shelfLifeHours} giờ'),
                validator: (v) {
                  if ((v ?? '').trim().isEmpty) return null;
                  final h = int.tryParse(v!.trim());
                  final max = _option?.shelfLifeHours;
                  if (h == null || h < 0) return 'Nhập số giờ hợp lệ';
                  if (max != null && h > max) return 'Không vượt quá $max giờ';
                  return null;
                },
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            FilledButton(
                onPressed: _confirm,
                child: const Text('Thêm yêu cầu hạn sử dụng')),
          ],
        ),
      ),
    );
  }
}
