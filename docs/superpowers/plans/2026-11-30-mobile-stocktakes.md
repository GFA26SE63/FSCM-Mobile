# Mobile Stocktakes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Cho phép thủ kho kiểm kê trên Flutter và cung cấp quy trình UAT chi tiết.

**Architecture:** Dùng API Stocktakes hiện có qua ApiClient và quyền `stocktakes` hiện có. Flutter quản lý dữ liệu chưa lưu và QR; backend là nguồn quyết định trạng thái, phạm vi kho và điều chỉnh tồn.

**Tech Stack:** Flutter, Riverpod, GoRouter, REST.

**Spec:** `docs/superpowers/specs/2026-11-30-mobile-stocktakes-design.md`

## Global Constraints

- Không cấp thêm quyền duyệt cho thủ kho; không tự thay đổi tồn khi lưu/gửi.
- Số thùng nguyên 0..999999999; trống khác 0; tối đa 100 lô; note/reason tối đa 1000 ký tự.
- Gửi đầy đủ dòng và expectedVersion; không tự đồng bộ offline; giữ operationId khi thử lại cùng yêu cầu tạo.

## Review Focus

- Người chỉ có quyền kiểm kê vẫn có điểm vào; thiếu quyền phải bị chặn.
- Submit-only gửi phiếu sạch đã lưu mà không cần SaveCounts.
- Mất phản hồi không tạo hai phiếu; xung đột không tự ghi đè kết quả.
- QR trùng/không thuộc phiếu không tăng số đếm; chưa quét khác xác nhận 0.
- Bàn phím, màn hình hẹp và rời trang không làm mất số đếm im lặng.

## Task 1: Models, API and native screens

**Files:** `lib/data/models/stocktake.dart`, `lib/data/remote/stocktakes_api.dart`, `lib/features/warehouse/stocktakes/*`, matching tests.

- [x] Viết và chạy test thất bại cho parse/count/QR/retry/version/state/capabilities.
- [x] Thêm model/API và màn hình danh sách, tạo phiếu, chi tiết; dùng API hiện có.
- [x] Chạy focused tests, sửa tới khi đạt; ghi lại bằng chứng.

## Task 2: Navigation and permissions

**Files:** `lib/shared/routes.dart`, `lib/core/auth/screen_permissions.dart`, `lib/app/router.dart`, `lib/features/warehouse/home/wk_home_screen.dart`, `test/screen_permissions_test.dart`.

- [x] Test thất bại: `/wk/stocktakes` và chi tiết cần `stocktakes`; quyền nhập xuất không thay thế.
- [x] Đăng ký route, điểm vào ở Công việc kho/Tài khoản, ẩn khi không được cấp quyền.
- [x] Chạy test route và widget điểm vào.

## Task 3: UAT and verification

**Files:** Backend `docs/warehouse-stocktakes.md`, `docs/testing/warehouse-stocktakes-uat.md`.

- [x] Viết quy trình đầy đủ cùng bộ dữ liệu và kết quả mong đợi; đối chiếu nhãn app thực tế.
- [x] Format, analyze, toàn bộ flutter test, build APK.
- [x] Review độc lập, sửa vấn đề có ảnh hưởng, chạy lại kiểm tra liên quan.
- [x] Cập nhật trạng thái tài liệu và cung cấp hướng dẫn test cùng artifact thực tế.

## Verification record

- Flutter test: 835 passed, 0 failed; includes numeric/QR counts, create retries, submit-only grants, 409 edit retention, rejected refresh, dirty navigation, narrow screen + keyboard.
- Flutter analyze: no issues. Dart format: 333 files checked, 0 changed.
- Android debug APK built with Azure REST/GraphQL endpoints. Artifact: workspace `.tmp/fscm-mobile-stocktakes-20261130.apk` (SHA256 `EF0BA222F81968361F4F12743C4ABD9C3DF9A4C51F00F23470F9353C6344F468`).
- Independent review found draft reason validation and missing account navigation for stocktake-only users; both addressed. Keyboard overflow reproduced and fixed with constrained scrollable actions/feedback.
- Emulator installation was attempted but package manager reported insufficient space. Physical-device camera and cross-channel UAT remain for the team; no production inventory adjustments were made for testing.
