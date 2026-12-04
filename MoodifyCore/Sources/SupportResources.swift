import Foundation

struct SupportLine: Codable, Identifiable {
    var id: String { phone }
    let name: String
    let phone: String          // dạng bấm gọi được: "tel:\(phone)"
    let display: String
    let hours: String
    let note: String?
    let lastVerified: String   // ngày bạn kiểm tra lần cuối
}

/// Danh sách hỗ trợ khi phát hiện dấu hiệu khủng hoảng.
/// LƯU Ý: mọi số và giờ hoạt động phải được xác minh lại trực tiếp trước khi phát hành, và nên đặt trong
/// file JSON đóng gói riêng để cập nhật mà không cần sửa code. Không nên hứa "ẩn danh" hay "bảo mật"
/// thay cho các đường dây này, vì điều đó tùy từng tổ chức.
enum SupportResources {
    static let vietnam: [SupportLine] = [
        SupportLine(name: "Cấp cứu y tế", phone: "115", display: "115", hours: "24/7",
                    note: "Khi có nguy hiểm ngay lúc này", lastVerified: "chưa xác minh"),
        SupportLine(name: "Tâm lý NQH", phone: "19006186", display: "1900 6186", hours: "24 giờ (theo nguồn thứ cấp)",
                    note: nil, lastVerified: "2026-11-24, chỉ qua nguồn thứ cấp"),
        SupportLine(name: "Đường dây nóng Ngày Mai", phone: "0963061414", display: "096 306 1414",
                    hours: "Thứ Tư đến Chủ nhật, 13:00–20:30 (theo nguồn thứ cấp)",
                    note: "Ngoài giờ, hướng người dùng sang số 24 giờ hoặc người thân",
                    lastVerified: "2026-11-24, chỉ qua nguồn thứ cấp"),
    ]
}
