import SwiftUI

struct PrivacyPolicySheetView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(Color.accentColor)

                VStack(alignment: .leading, spacing: 3) {
                    Text("개인정보처리방침")
                        .font(AppFont.stepTitle)
                        .foregroundStyle(AppTheme.primaryText)
                    Text("담다 (damda) 개인정보 보호 안내")
                        .font(AppFont.subtext)
                        .foregroundStyle(AppTheme.secondaryText)
                }

                Spacer()

                Button("닫기") {
                    dismiss()
                }
                .font(AppFont.bodyStrong)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(AppTheme.canvasBackground)

            Rectangle()
                .fill(AppTheme.divider)
                .frame(height: 1)

            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("수집하거나 서버로 전송되는 데이터가 전혀 없습니다.")
                        .font(AppFont.cardTitle)
                        .foregroundStyle(AppTheme.primaryText)

                    Text(
                        "담다(damda)는 모든 ISO 검사, USB 포맷, 설치 파일 복사 및 파티션 관리 작업을 사용자의 Mac 내부(로컬)에서만 처리합니다. 수집·저장하거나 외부 서버로 전송하는 개인정보 및 사용 기록 데이터가 전혀 없으므로, 개인정보 처리방침에 대한 별도의 상세 고지를 하지 않습니다."
                    )
                    .font(AppFont.subtext)
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(3)

                    VStack(spacing: 8) {
                        policyItemRow(
                            icon: "person.crop.circle.badge.xmark",
                            title: "개인정보 수집 없음",
                            detail: "회원가입, 로그인, 광고, 사용 통계/추적 도구를 일절 포함하지 않습니다."
                        )
                        policyItemRow(
                            icon: "network.slash",
                            title: "외부 서버 전송 없음",
                            detail: "선택한 ISO 파일, USB 디스크 정보 등 어떠한 데이터도 네트워크로 전송하지 않습니다."
                        )
                        policyItemRow(
                            icon: "macbook",
                            title: "로컬 전용 동작",
                            detail: "사용자가 직접 외부 웹 링크(Microsoft 다운로드, PayPal 후원)를 여는 경우를 제외하고 100% 오프라인·로컬로 동작합니다."
                        )
                    }
                    .padding(.top, 4)
                }
                .damdaCard(padding: 16)

                HStack {
                    Spacer()
                    Button("확인") {
                        dismiss()
                    }
                    .font(AppFont.bodyStrong)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
            }
            .padding(18)
        }
        .font(AppFont.body)
        .frame(width: 480)
        .background(AppTheme.canvasBackground)
        .preferredColorScheme(.light)
    }

    private func policyItemRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundStyle(Color.accentColor)
                .frame(width: 22, alignment: .center)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(AppFont.bodyStrong)
                    .foregroundStyle(AppTheme.primaryText)
                Text(detail)
                    .font(AppFont.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .damdaInset(padding: 11, cornerRadius: 10)
    }
}
