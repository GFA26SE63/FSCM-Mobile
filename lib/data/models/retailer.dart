import 'package:fscm_mobile/core/utils/status_labels.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';

/// Retailer (điểm bán). `code` is the customer code; `id` is the backend ID.
class Retailer {
  const Retailer({
    this.id = '',
    required this.code,
    required this.name,
    required this.address,
    required this.areaCode,
    required this.areaName,
    this.status = '',
    this.region = '',
    this.creditTerm = 0,
    this.creditLimit = 0,
    this.tier = 'Thành viên',
    this.points = 0,
    this.phone = '',
    this.contactName = '',
  });

  factory Retailer.fromJson(Map<String, dynamic> json) => Retailer(
        id: asStr(json['id']),
        code: asStr(json['code']),
        name: asStr(json['name']),
        address: asStr(json['address']),
        areaCode: asStr(json['areaCode'] ?? json['regionCode']),
        areaName: asStr(json['areaName'] ?? json['regionName']),
        status: asStr(json['status']),
        region: asStr(json['region']),
        creditTerm: asInt(json['creditTermDays'] ?? json['creditTerm']),
        creditLimit: asDouble(json['creditLimit']),
        tier: asStr(json['tier'], 'Thành viên'),
        points: asInt(json['points']),
        phone: asStr(json['phone']),
        contactName: asStr(json['contactName']),
      );

  final String id;
  final String code;
  final String name;
  final String address;

  // Compatibility fields. Do not use these to authorize Sales orders.
  final String areaCode;
  final String areaName;
  final String region;

  final String status;
  final int creditTerm;
  final double creditLimit;
  final String tier;
  final int points;
  final String phone;
  final String contactName;

  bool get creditAllowed => creditTerm > 0;

  String get statusLabel => switch (status) {
        'Draft' => 'Bản nháp',
        'PendingApproval' => 'Chờ duyệt',
        'Active' => 'Đang hoạt động',
        'Rejected' => 'Bị từ chối',
        'Inactive' => 'Ngừng hoạt động',
        '' => 'Chưa có trạng thái',
        _ => unknownStatusLabel,
      };

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'code': code,
        'name': name,
        'address': address,
        'areaCode': areaCode,
        'areaName': areaName,
        'status': status,
        'region': region,
        'creditTerm': creditTerm,
        'creditLimit': creditLimit,
        'tier': tier,
        'points': points,
        'phone': phone,
        'contactName': contactName,
      };
}
