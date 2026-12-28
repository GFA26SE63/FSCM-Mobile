/// Route paths of the whole app. Lives in `shared` so feature screens can
/// navigate without importing `app/` (dependency direction: app -> features
/// -> shared). `app/router.dart` maps every constant below to a screen.
class AppRoutes {
  AppRoutes._();

  // ---------------------------------------------------------------- common
  static const String splash = '/splash';
  static const String login = '/login';
  static const String retailerActivation = '/activate-retailer';
  static const String notifications = '/notifications';
  static const String changePassword = '/account/change-password';

  // ----------------------------------------------------------------- sales
  static const String salesHome = '/sales/home';
  static const String salesOrders = '/sales/orders';
  static const String salesScan = '/sales/scan';
  static const String salesSync = '/sales/sync';
  static const String salesAccount = '/sales/account';
  static const String salesRetailers = '/sales/retailers';
  static const String salesRetailerDetailPattern = '/sales/retailers/:code';
  static String salesRetailerDetail(String code) =>
      '/sales/retailers/${Uri.encodeComponent(code)}';
  static const String salesProducts = '/sales/products';
  static const String salesPromotions = '/sales/promotions';
  static const String salesDebts = '/sales/debts';
  static const String salesKpi = '/sales/kpi';
  static const String salesDeclare = '/sales/declare';
  static const String salesDeclarations = '/sales/declarations';
  static const String salesNewOrderPattern = '/sales/new-order/:retailerCode';
  static const String salesOrderDetailPattern = '/sales/order/:code';

  static String salesNewOrder(String retailerCode) =>
      '/sales/new-order/$retailerCode';
  static String salesOrderDetail(String code) =>
      '/sales/order/${Uri.encodeComponent(code)}';

  // ------------------------------------------------------- warehouse keeper
  static const String wkHome = '/wk/home';
  static const String wkPicking = '/wk/picking';
  // Legacy transfer routes are retained only so archived screens still compile.
  // They are not registered in the router or exposed in the current scope.
  static const String wkTransfers = '/wk/transfers';
  static const String wkAccount = '/wk/account';
  static const String wkShipped = '/wk/shipped';
  static const String wkLabelLookup = '/wk/label-lookup';
  static const String wkStocktakes = '/wk/stocktakes';
  static const String wkStocktakePattern = '/wk/stocktakes/:id';
  static String wkStocktake(String id) =>
      '/wk/stocktakes/${Uri.encodeComponent(id)}';
  static const String wkPickingDetailPattern = '/wk/picking/:code';
  static const String wkPickLinePattern = '/wk/picking/:code/line/:index';
  static const String wkTransferDetailPattern = '/wk/transfer/:code';
  static const String wkLabelPattern = '/wk/label/:code';

  static String wkPickingDetail(String code) => '/wk/picking/$code';
  static String wkPickLine(String code, int index) =>
      '/wk/picking/$code/line/$index';
  static String wkTransferDetail(String code) => '/wk/transfer/$code';
  static String wkLabel(String code) => '/wk/label/$code';

  // --------------------------------------------------------------- retailer
  static const String rtOrders = '/retailer/orders';
  static const String rtScan = '/retailer/scan';
  static const String rtAccount = '/retailer/account';
  static const String rtPayments = '/retailer/payments';
  static const String rtRefunds = '/retailer/refunds';
  static const String rtRefundDetailPattern = '/retailer/refunds/:id';
  static const String rtLoyalty = '/retailer/loyalty';
  static const String rtGifts = '/retailer/gifts';
  static const String rtComplaints = '/retailer/complaints';
  static const String rtComplaintNew = '/retailer/complaint-new';
  static const String rtOrderDetailPattern = '/retailer/order/:code';
  static const String rtReceivePattern = '/retailer/receive/:code';

  static String rtRefundDetail(String id) => '/retailer/refunds/$id';
  static String rtOrderDetail(String code) => '/retailer/order/$code';

  /// [shipmentId] preselects the warehouse part the retailer tapped;
  /// [cartonCode] is a carton already scanned from the "Quét QR" tab.
  static String rtReceive(String code,
      {String? shipmentId, String? cartonCode}) {
    final params = <String, String>{
      if (shipmentId != null && shipmentId.isNotEmpty) 'shipmentId': shipmentId,
      if (cartonCode != null && cartonCode.isNotEmpty) 'carton': cartonCode,
    };
    return Uri(
            path: '/retailer/receive/$code',
            queryParameters: params.isEmpty ? null : params)
        .toString();
  }

  /// `/retailer/complaint-new?order=DH-001021`
  static String rtComplaintFor(
    String orderCode, {
    String? shipmentId,
  }) {
    final params = <String, String>{'order': orderCode};
    if (shipmentId != null && shipmentId.isNotEmpty) {
      params['shipmentId'] = shipmentId;
    }
    return Uri(path: rtComplaintNew, queryParameters: params).toString();
  }
}
