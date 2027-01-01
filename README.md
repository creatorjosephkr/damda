# 담다 (damda) v1.2.0

macOS에서 Windows 10/11 공식 ISO 파일로 **UEFI 부팅 가능한 Windows 설치 USB 드라이브**를 **2개 이상 동시에 제작**하고, 제작 중 USB를 교체해 **연속 제작**하며, USB 메모리의 **파티션 관리·삭제·포맷·분할**까지 한 번에 수행할 수 있는 네이티브 Swift/SwiftUI 유틸리티입니다.

## 주요 기능

1. **5단계 Step-by-Step Windows 설치 USB 제작**
   - **Step 1 — ISO 파일 불러오기**: 드래그 앤 드롭 또는 파일 선택으로 ISO를 마운트하고 UEFI 부트로더(`x64` / `ARM64`), `sources/install.wim` 또는 `install.esd`, 에디션 정보, 전체 용량을 자동 분석합니다. Microsoft 공식 Windows 11 다운로드 페이지 바로가기(`ISO 파일 다운로드하기`)도 함께 제공합니다.
   - **Step 2 — USB 디스크 선택하기**: `DiskArbitration`과 `diskutil`을 통해 물리적 이동식 외장 드라이브만 안전하게 표시하며, **다중 USB 체크 선택**, **안전 추출**, IOKit 물리 `locationID` 기반 **포트 위치 설정**(왼쪽/오른쪽/위/아래/직접 입력)을 지원합니다.
   - **Step 3 — Windows 11 우회설치 설정**: TPM 2.0·보안 부팅·4GB RAM 요구사항 우회, Microsoft 계정 로그인 우회(로컬 계정 허용), 초기 개인정보 질문 스킵을 선택하면 USB 루트에 `autounattend.xml`을 자동 생성합니다(원본 WIM 무변조).
   - **Step 4 — USB 디스크 이름 입력 및 시작**: FAT32 볼륨 이름 설정 및 최종 요약을 확인한 뒤 시작합니다. (`고급 설정`에서 GPT/MBR 및 WIM 분할 크기 조정 가능)
   - **Step 5 — 부팅 디스크 생성 과정**: **2분할 화면**(왼쪽: 전체 진행률·새 USB 확인 체크·부팅 메뉴 안내 / 오른쪽: 개별 USB 제작 카드)을 제공하며, ISO 마운트와 `install.swm` 분할을 1회만 공유해 여러 USB를 **진짜 병렬로 동시 제작**합니다. 제작 중 완료된 USB를 꺼내고 새 USB를 꽂으면 **즉시 감지해 제작 여부를 물은 뒤 연속으로 이어서 제작**할 수 있으며, 개별 취소/추출, 완료 항목 자동 접힘, 용량 부족 USB 안내 카드+추출을 지원합니다.
   - **단일 FAT32 파티션 생성(GPT 버그 수정)**: macOS가 GPT 포맷 시 추가하는 빈 209MB `EFI` 파티션을 자동 제거해, Windows 11 설치 프로그램이 부트로더를 USB에 잘못 기록해 추출 후 부팅되지 않던 문제를 해결했습니다.

2. **USB 파티션 · 포맷 관리 (우측 상단 `파티션 · 포맷` 버튼)**
   - **현재 파티션 구성**: 파티션 비율 시각화 막대, 마운트/해제, 개별 파티션 포맷, 개별 파티션 삭제(여유 공간 전환)를 지원합니다.
   - **USB 전체 포맷**: `ExFAT`, `FAT32`, `APFS`, `Mac OS 확장(JHFS+)` 및 `GPT`/`MBR` 선택 초기화를 지원합니다.
   - **다중 파티션 분할**: 최대 4개 파티션으로 비율과 파일시스템을 지정해 재분할할 수 있습니다.

3. **개발자 후원하기**
   - 상단 타이틀바 오른쪽 끝 스폰 아이콘에서 카카오뱅크 QR 및 PayPal 후원 안내를 확인할 수 있습니다.

## 요구 사항

- macOS 14.0 (Sonoma) 이상 (Apple Silicon `arm64` / Intel Mac `x86_64`)
- Xcode / Swift 6.0 이상 (소스 빌드 시)
- `wimlib` (`brew install wimlib`, 번들/릴리즈 패키징 시 앱 내부 `Contents/Helpers/`에 자동 포함; Intel 크로스 빌드는 `wimlib` 소스 자동 크로스 컴파일)

## 개발 및 릴리즈 빌드

```bash
# 테스트 실행
swift test

# 앱 실행
swift run WinUSBMaker

# 독립 실행형 .app 번들 생성 (dist/담다.app)
./scripts/bundle_app.sh

# Intel Mac (x86_64) 전용 .app 번들 생성
./scripts/bundle_app.sh --arch x86_64

# 릴리즈 DMG / SHA256SUMS 생성 (Apple Silicon + Intel Mac 모두)
./scripts/package_release.sh all
```

> **GitHub Release 다운로드 후 첫 실행 안내:**
> Apple Developer ID 공증이 없는 Ad-hoc 서명 앱이므로 Gatekeeper 경고가 표시될 수 있습니다. `응용 프로그램` 폴더로 복사한 뒤 아래 명령어를 한 번 실행하면 정상적으로 열립니다.
>
> ```bash
> xattr -cr "/Applications/담다.app"
> ```

## 프로젝트 구조

- `Sources/WinUSBCore/`: ISO 검사, 디스크 검증/포맷/파티션 관리, 파일 스트리밍 복사, WIM 분할, `autounattend.xml` 생성, `DiskArbitration` 감시, 실행 엔진
- `Sources/WinUSBMakerApp/`: SwiftUI 기반 5단계 위저드 UI, 우측 상단 모달 시트(`파티션 · 포맷`, `고급 설정`), 타이틀바 후원 모달 및 `MainViewModel`
- `Tests/WinUSBCoreTests/`: 단위 테스트 및 임시 디렉터리 기반 `wimlib` 통합 테스트
- `scripts/bundle_app.sh` / `scripts/package_release.sh`: Release 빌드, `AppIcon.icns` 생성, `wimlib-imagex` 및 의존 dylib 번들링, `.dmg` / `SHA256SUMS.txt` 패키징
