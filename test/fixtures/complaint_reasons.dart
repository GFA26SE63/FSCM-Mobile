import 'package:fscm_mobile/data/models/complaint.dart';
import 'package:fscm_mobile/features/retailer/complaints/complaint_form_screen.dart';

const shortageReason = {
  'code': 'MISSING_BOX',
  'name': 'Thiếu thùng khi giao',
  'requestType': 'Complaint',
  'issueType': 'Shortage',
  'isActive': true,
  'options': [
    {'code': 'Replacement', 'name': 'Giao bù thùng thiếu'},
    {'code': 'DebtOffset', 'name': 'Giảm công nợ'},
    {'code': 'CashRefund', 'name': 'Hoàn tiền đã trả'},
  ],
};

const returnReason = {
  'code': 'RETURN_BOX',
  'name': 'Trả hàng còn nguyên tem',
  'requestType': 'Return',
  'issueType': 'Return',
  'isActive': true,
  'options': [
    {'code': 'DebtOffset', 'name': 'Cấn trừ công nợ'},
  ],
};

final fixtureComplaintReasons = complaintReasonsProvider.overrideWith(
  (ref) async => ComplaintReasonTree.fromJson(const {
    'version': 1,
    'reasons': [shortageReason, returnReason],
  }),
);
