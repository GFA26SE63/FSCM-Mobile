import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/network/network_monitor.dart';
import 'package:fscm_mobile/core/utils/clock.dart';
import 'package:fscm_mobile/data/local/local_providers.dart';
import 'package:fscm_mobile/data/models/enums.dart';
import 'package:fscm_mobile/data/models/offline_order.dart';
import 'package:fscm_mobile/data/models/offline_condition_conflict.dart';
import 'package:fscm_mobile/data/remote/orders_api.dart';
import 'package:fscm_mobile/data/remote/sync_api.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/data/repositories/catalog_repository.dart';
import 'package:fscm_mobile/data/repositories/data_version.dart';
import 'package:fscm_mobile/sync/draft_submission_failure.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/sync/sync_queue_logic.dart';
import 'package:fscm_mobile/data/repositories/order_configuration_repository.dart';
import 'package:fscm_mobile/core/config/env.dart';

enum SyncPhase { idle, pushing, pulling }

class SyncState {
  const SyncState({
    this.phase = SyncPhase.idle,
    this.lastSyncAt,
    this.lastError,
    this.lastSummary,
  });

  final SyncPhase phase;
  final DateTime? lastSyncAt;
  final String? lastError;
  final String? lastSummary;

  bool get busy => phase != SyncPhase.idle;

  SyncState copyWith({
    SyncPhase? phase,
    DateTime? lastSyncAt,
    String? lastError,
    bool clearError = false,
    String? lastSummary,
    bool clearSummary = false,
  }) =>
      SyncState(
        phase: phase ?? this.phase,
        lastSyncAt: lastSyncAt ?? this.lastSyncAt,
        lastError: clearError ? null : lastError ?? this.lastError,
        lastSummary: clearSummary ? null : lastSummary ?? this.lastSummary,
      );
}

final syncServiceProvider =
    StateNotifierProvider<SyncService, SyncState>((ref) {
  // Watch identity only: the post-login /me refresh emits a new AppUser for the
  // same account, and rebuilding here disposed the in-flight first snapshot
  // pull (MOB-01: Retailers empty until manual "Đồng bộ").
  final ownerId = ref.watch(currentUserProvider.select((u) => u?.id ?? ''));
  final isSales = ref.watch(currentUserProvider.select(canManageOrderDrafts));

  return SyncService(ref, ownerId: ownerId, isSales: isSales);
});

class SyncService extends StateNotifier<SyncState> {
  SyncService(
    this._ref, {
    required String ownerId,
    required bool isSales,
  })  : _ownerId = ownerId,
        _isSales = isSales,
        super(const SyncState()) {
    _ref.listen<NetworkState>(
      networkMonitorProvider,
      (previous, next) {
        if (previous?.online == false && next.online) {
          syncAfterReconnect();
        }
      },
    );
  }

  final Ref _ref;
  final String _ownerId;
  final bool _isSales;

  bool _running = false;
  bool _reconnecting = false;
  bool _reconnectPending = false;

  bool get _sessionMatches =>
      mounted &&
      _ownerId.isNotEmpty &&
      _ref.read(currentUserProvider)?.id == _ownerId;

  bool get _online => _ref.read(networkMonitorProvider).online;

  void _bump() {
    if (_sessionMatches) {
      _ref.read(dataVersionProvider.notifier).state++;
    }
  }

  void syncAfterReconnect() {
    if (!_sessionMatches || !_online) return;
    _reconnectPending = true;
    unawaited(_drainReconnect());
  }

  Future<void> _drainReconnect() async {
    if (!_reconnectPending ||
        _running ||
        _reconnecting ||
        !_sessionMatches ||
        !_online) {
      return;
    }
    _reconnectPending = false;
    _reconnecting = true;
    try {
      await _refreshSnapshot();
      if (!_isSales || !_sessionMatches || !_online) return;

      final queue = _ref.read(offlineOrderDaoProvider);
      final entries = await queue.all(ownerId: _ownerId);
      for (final entry in SyncQueueLogic.inCreationOrder(entries)) {
        if (!_sessionMatches || !_online) break;
        if (_canAutoSend(entry)) {
          await _sendDraft(entry.clientRequestId, automatic: true);
        }
      }
    } catch (error) {
      if (_sessionMatches) {
        state = state.copyWith(lastError: ApiException.describe(error));
      }
    } finally {
      _reconnecting = false;
      unawaited(_drainReconnect());
    }
  }

  bool _canAutoSend(OfflineOrder entry) =>
      entry.status == SyncStatus.pending &&
      SyncQueueLogic.canEdit(entry) &&
      entry.payload.revisionOrderId == null &&
      (entry.payload.serverBaseUrl == null ||
          entry.payload.serverBaseUrl == Env.effectiveApiBaseUrl);

  Future<void> refreshSnapshot() async {
    if (!_reconnecting) await _refreshSnapshot();
  }

  Future<void> _refreshSnapshot() async {
    if (_running || !_sessionMatches || !_online) {
      return;
    }

    final api = _ref.read(syncApiProvider);
    final catalog = _ref.read(catalogRepositoryProvider);

    _running = true;
    state = state.copyWith(
      phase: SyncPhase.pulling,
      clearError: true,
      clearSummary: true,
    );

    try {
      final snapshot = await api.snapshot();

      if (!_sessionMatches) {
        return;
      }

      await catalog.applySnapshot(snapshot);
      await _ref.read(orderStepProvider.future);

      if (_sessionMatches) {
        state = state.copyWith(
          lastSyncAt: snapshot.serverTime,
          lastSummary: 'Đã cập nhật dữ liệu trên máy.',
        );
      }
    } catch (error) {
      if (_sessionMatches) {
        state = state.copyWith(
          lastError: ApiException.describe(error),
        );
      }
    } finally {
      _running = false;

      if (mounted) {
        state = state.copyWith(phase: SyncPhase.idle);
      }

      _bump();
      unawaited(_drainReconnect());
    }
  }

  Future<bool> sendDraft(
    String clientRequestId, {
    OfflineConditionConflict? confirmedConditions,
  }) async {
    if (_reconnecting) return false;
    return _sendDraft(clientRequestId,
        confirmedConditions: confirmedConditions);
  }

  Future<bool> _sendDraft(
    String clientRequestId, {
    OfflineConditionConflict? confirmedConditions,
    bool automatic = false,
  }) async {
    if (_running || !_sessionMatches || !_isSales) {
      return false;
    }

    if (!_online) {
      state = state.copyWith(
        lastError: 'Đang ngoại tuyến. Bản nháp được giữ trên máy.',
        clearSummary: true,
      );
      return false;
    }

    final queue = _ref.read(offlineOrderDaoProvider);
    final api = _ref.read(ordersApiProvider);

    _running = true;
    state = state.copyWith(
      phase: SyncPhase.pushing,
      clearError: true,
      clearSummary: true,
    );

    OfflineOrder? sending;

    try {
      // Only untouched drafts may be prechecked. An unknown POST result must
      // replay first, since its stock may already be reserved on the server.
      final pending = await queue.byId(clientRequestId, ownerId: _ownerId);
      if (automatic && (pending == null || !_canAutoSend(pending))) {
        return false;
      }
      if (pending?.payload.serverBaseUrl != null &&
          pending!.payload.serverBaseUrl != Env.effectiveApiBaseUrl) {
        throw const ApiException(
            kind: ApiErrorKind.forbidden,
            message:
                'Bản nháp thuộc máy chủ khác. Hãy trở lại máy chủ đã lưu bản nháp.');
      }
      if (pending != null && SyncQueueLogic.canEdit(pending)) {
        final quantities = await api.availability(pending.payload.retailerId,
            pending.payload.lines.map((line) => line.productId).toList());
        final missing = pending.payload.lines
            .where((line) => !quantities.containsKey(line.sku))
            .toList();
        if (missing.isNotEmpty) {
          throw const ApiException(
              kind: ApiErrorKind.server,
              message:
                  'Chưa kiểm tra được tồn của tất cả sản phẩm. Hãy thử lại.');
        }
        final shortages = pending.payload.lines
            .where((line) => line.qty > quantities[line.sku]!)
            .toList();
        if (shortages.isNotEmpty) {
          throw ApiException(
              kind: ApiErrorKind.validation,
              message:
                  'Tồn đủ điều kiện thay đổi: ${shortages.map((line) => '${line.sku}: đang chọn ${line.qty}, hiện có ${quantities[line.sku]} thùng').join('; ')}. Giữ nguyên giỏ; hãy chỉnh bản nháp trước khi gửi.');
        }
      }
      if (!_sessionMatches) return false;
      sending = await queue.claimForSend(
        clientRequestId,
        ownerId: _ownerId,
        now: AppClock.now(),
        confirmedConditions: confirmedConditions,
      );

      _bump();

      if (!_sessionMatches) {
        throw const ApiException(
          kind: ApiErrorKind.unauthorized,
          message: 'Phiên đăng nhập đã thay đổi trước khi gửi.',
        );
      }

      final result = await api.submitOffline(
        sending.payload,
        confirmConditionChanges: sending.conditionsConfirmed,
      );

      if (result.clientRequestId != sending.clientRequestId) {
        throw const ApiException(
          kind: ApiErrorKind.server,
          message: 'Máy chủ chưa trả kết quả hợp lệ. Có thể gửi lại.',
        );
      }

      if (!result.accepted) {
        throw ApiException(
          kind: ApiErrorKind.validation,
          message: result.reason.isEmpty
              ? 'Máy chủ chưa chấp nhận bản nháp.'
              : result.reason,
        );
      }

      if (result.orderCode.isEmpty) {
        throw const ApiException(
          kind: ApiErrorKind.server,
          message: 'Chưa nhận được mã đơn máy chủ. Giữ bản nháp để gửi lại.',
        );
      }

      final saved = await queue.finishAttempt(
        sending.copyWith(
          status: SyncStatus.synced,
          syncedAt: AppClock.now(),
          serverOrderCode: result.orderCode,
          error: '',
          syncMode:
              automatic ? 'Tự động gửi khi có mạng' : 'Người đặt chủ động gửi',
          finalAmount: result.finalAmount,
          serverOrder: result.serverOrder,
          promoChanged: result.promoChanged,
          changeReason: result.changeReason,
        ),
        ownerId: _ownerId,
        attemptedAt: sending.lastAttemptAt!,
      );

      if (_sessionMatches) {
        state = state.copyWith(
          lastSummary: saved
              ? 'Đã gửi ${sending.localCode}, mã đơn ${result.orderCode}.'
              : 'Lần gửi này đã được thay thế. Hãy tải lại bản nháp.',
        );
      }

      return saved;
    } catch (error) {
      var message = ApiException.describe(error);

      final attempted = sending;
      final failure = attempted == null
          ? null
          : DraftSubmissionFailure.apply(attempted, error);
      var failureSaved = false;

      if (attempted != null) {
        try {
          failureSaved = await queue.finishAttempt(
            failure!,
            ownerId: _ownerId,
            attemptedAt: attempted.lastAttemptAt!,
          );
        } catch (storageError) {
          message = '$message\n'
              'Chưa lưu được kết quả gửi: '
              '${ApiException.describe(storageError)}';
        }
      } else if (error is ApiException &&
          error.kind == ApiErrorKind.validation) {
        try {
          await queue.recordPreparationFailure(
            clientRequestId,
            ownerId: _ownerId,
            message: message,
          );
        } catch (storageError) {
          message = '$message\n${ApiException.describe(storageError)}';
        }
      }

      if (_sessionMatches) {
        final waiting =
            failureSaved && failure?.status == SyncStatus.needsConfirmation;
        state = state.copyWith(
          lastError: waiting ? null : message,
          clearError: waiting,
          lastSummary: waiting
              ? 'Điều kiện đã thay đổi. Mở đối chiếu để xác nhận.'
              : null,
        );
      }

      return false;
    } finally {
      _running = false;

      if (mounted) {
        state = state.copyWith(phase: SyncPhase.idle);
      }

      _bump();
      unawaited(_drainReconnect());
    }
  }
}
