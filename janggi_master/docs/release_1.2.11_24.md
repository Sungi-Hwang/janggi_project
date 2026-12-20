# 장기 한수 1.2.11 (24) 출시 준비

기존 Google Play 앱 `com.nightsynclabs.janggihansu`의 업데이트 후보입니다. 이전 버전은 1.2.10 (23)입니다. Play Console의 모든 트랙에서 버전 코드 24가 아직 사용되지 않았는지 확인하세요. 이 문서는 서명·업로드·발행 완료 기록이 아닙니다.

## 한국어 Play 릴리스 노트

- 홈에서 오늘의 3수에 바로 도전하고 최근 7일의 풀이 기록과 연속 성공일을 확인할 수 있어요.
- 틀린 문제에서는 내가 둔 수를 복기하고 첫 수 힌트로 다시 도전할 수 있어요.
- 일부 3수 문제에서 대표 수순과 다른 외통 첫 수도 인정하도록 개선했어요.
- 설정에서 의견을 작성하고 직접 내용을 확인한 뒤 보낼 수 있어요.

## 기존 서명 PC에서 확인

1. 기존 작업 폴더와 키를 보존하고 별도 작업 사본에서 진행합니다. Flutter 3.41.9, JDK 17 또는 21, Python 3.10 이상, Android SDK 36 및 기존 NDK·CMake, 공식 bundletool JAR을 준비합니다. `ANDROID_HOME`과 PATH를 확인하세요. SDK 약관은 직접 검토합니다.
2. 기존 `android/key.properties`가 원래 업로드 키스토어와 별칭을 가리키는지 확인합니다. Play Console의 앱 무결성 화면에서 **업로드 키 인증서**의 SHA-256을 확인해 PowerShell의 `$env:UPLOAD_SHA256`에 설정합니다. 앱 서명 키의 지문과 구분하세요. 키가 없거나 지문이 다르면 중단합니다.
3. 기존 비공개 JSON의 `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `GOOGLE_WEB_CLIENT_ID`와 운영 광고 설정을 확인합니다. 앱에 넣을 수 있는 공개 클라이언트 값만 사용합니다. 서비스 역할 키, 비밀번호, 개인 키를 포함하지 마세요. 설정 파일은 저장소 밖에 둡니다.
4. `janggi_master`에서 아래 경로를 실제 파일 위치로 바꿔 실행합니다. 사전 점검은 입력 유무를 확인하며 서명하지 않습니다.

```powershell
$releaseArgs = @(
  '--defines', 'C:\private\release.json',
  '--bundletool', 'C:\tools\bundletool.jar',
  '--upload-sha256', $env:UPLOAD_SHA256
)
python tool/android_release.py @releaseArgs
```

사전 점검에 성공한 뒤 최종 소스와 기존 네이티브 테스트 엔진을 확인합니다. 서명할 때만 다음 명령을 실행하세요.

```powershell
python tool/android_release.py @releaseArgs --build
```

스크립트는 의존성 잠금, 정적 분석, Flutter 테스트를 거쳐 릴리스 번들을 빌드합니다. Gradle에서 기존 업로드 인증서 지문을 대조합니다. 빌드 후 bundletool 검증, 패키지·버전, Billing 권한 및 버전 8 이상, JAR 서명과 인증서, 64비트 네이티브 라이브러리의 ELF 16KB 정렬을 확인합니다. 실패하면 이전 산출물을 올리지 마세요. 전체 외부 기보 검증은 원본 자료와 `RUN_KJA_VERIFY=1`이 있어야 실행됩니다.

## 업로드 전 최종 확인

- 성공한 실행의 `build/app/outputs/bundle/release/app-release.aab`와 출력된 SHA-256을 함께 기록합니다. 스크립트는 Google Play에 업로드하지 않습니다.
- 내부 테스트에서 기존 앱을 업데이트해 저장된 문제와 진행 기록이 유지되는지 확인합니다. 오늘의 3수, 다른 외통 첫 수, 복기·재도전, 의견 보내기 취소, AI 대국, 문제 공유소와 로그인을 점검합니다. 결제는 라이선스 테스터의 테스트 결제 수단으로만 확인합니다.
- 16KB 페이지 기기에서 설치와 실행을 확인합니다. ELF 정렬 검사만으로 배포 APK의 ZIP 정렬과 실제 실행까지 입증할 수 없습니다. Play Console의 대상 API, 결제 라이브러리, 기기 지원 및 개인정보 관련 경고를 확인하고 출시 여부를 별도로 결정합니다.
