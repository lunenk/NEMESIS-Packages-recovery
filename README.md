# NEMESIS Packages Recovery

NEMESIS 매니저의 **Installed Packages** 목록이 비거나 일부 항목이 사라졌을 때 쓰는 USB 도구입니다. 기기에 남아 있는 설치 폴더에서 패키지를 찾고, 사용자가 승인한 항목의 등록을 복구합니다. 차종을 기준으로 필터링하지 않습니다.

**[준비된 복구 USB ZIP 다운로드](downloads/NEMESIS-Package-Recovery-USB.zip?raw=1)**

## 지원 범위

| 항목 | 지원 범위 |
| --- | --- |
| NEMESIS | 1.17.1, 1.17.2 |
| Android ABI | `armeabi-v7a`, `arm64-v8a`, `x86`, `x86_64` 자동 선택 |
| 복구 대상 | 설치 폴더와 메타데이터가 남아 있는 패키지의 `packages.db` 등록 행 |
| 정리 대상 | 설치 폴더가 없는데 남은 등록 행, 등록 없이 `/data/nemesis/apps/<ID>`에 남은 패키지 폴더 |

설치 폴더까지 삭제된 패키지, Android 앱 자체, 서비스, LivePatch는 별도 복원이 필요합니다.

## 사용 방법

**처음 쓰는 분은 [자세한 사용법](usb/사용법.txt)을 따라 하세요.** 같은 파일이 USB ZIP 안에도 `사용법.txt`로 들어 있습니다. 화면에 뜨는 문구, 보고서 읽는 법, 오류 안내별 대처까지 순서대로 적었습니다.

요약하면 다음과 같습니다.

1. **USB 준비** — ZIP의 내용을 FAT32 USB의 최상위에 풉니다. USB를 열었을 때 `NEMESIS.data`, `NEMESIS.sh`, `bin/`이 바로 보여야 합니다.
2. **첫 실행(확인만)** — 정차 상태에서 NEMESIS 매니저와 통합 설치 앱을 닫고 USB를 꽂은 뒤 실행 확인에서 **Yes**를 누릅니다. 기기는 바꾸지 않고 보고서와 선택 파일을 USB에 씁니다.
3. **고르기(PC)** — `NEMESIS-installed-packages.txt`를 보고, 아래 파일에서 원하는 ID 줄 맨 앞의 `# `만 지웁니다.

   | 파일 | 대상 | 실행하면 |
   | --- | --- | --- |
   | `allow.txt` | 폴더는 있는데 매니저 목록에 없는 패키지(계속 쓸 것) | 목록에 다시 등록합니다. |
   | `remove.txt` | 매니저 목록에는 있는데 `/data/nemesis/apps/<ID>` 폴더가 없는 항목 | 그 행만 `packages.db`에서 빼고 나머지 행은 내용과 순서 그대로 덮어씁니다. |
   | `uninstall.txt` | 제거했는데 폴더가 남았고 목록에 없는 패키지 | 잠시 등록한 뒤 NEMESIS 대기열에 Uninstall을 넣습니다. NEMESIS가 제거 스크립트, Android 앱, 서비스, LivePatch, 폴더를 직접 지웁니다. |

4. **두 번째 실행(적용)** — **재부팅하기 전에** 같은 USB를 다시 꽂고 **Yes**를 누릅니다.
5. **결과 확인** — USB의 `NEMESIS-recovery-result.txt`와 매니저의 Installed Packages·Package Manager에서 확인합니다.

HMG-API(`hmgapi`), NEMESIS 코어(`usb-handler`, `nemesis.*`)와 잠긴 항목은 어느 파일에도 나오지 않으며, 직접 적어도 거부합니다. 서비스나 LivePatch 기록이 남은 목록 항목은 `remove.txt`에서 빠집니다(행만 지우면 그 기록을 지울 방법이 없어지므로 매니저에서 Uninstall). 등록된 다른 패키지와 같은 Android 앱을 쓰는 폴더도 `uninstall.txt`에서 빠집니다. 등록 파일이 없거나 비어 있으면 `uninstall.txt`를 비워 두므로 먼저 `allow.txt`로 복구합니다.

### USB에 생성되는 파일

| 파일 | 내용 |
| --- | --- |
| `NEMESIS-installed-packages.txt` | 설치 폴더 기준의 후보와 등록 여부. 확인 가능한 Android 앱 등록과 서비스 파일도 표시합니다. |
| `allow.txt` | 승인할 패키지 ID. 첫 조회에서 모든 후보가 주석 처리됩니다. |
| `remove.txt` | 목록에서 뺄 등록 항목(폴더 없음). 첫 조회에서 주석 처리됩니다. |
| `uninstall.txt` | NEMESIS로 지울 남은 폴더. 첫 조회에서 주석 처리됩니다. |
| `NEMESIS-recovery-plan.txt` | 조회 시점의 상태를 기록한 파일. 수정하지 않습니다. |
| `NEMESIS-recovery-result.txt` | 적용 결과 또는 중단 사유 |
| `NEMESIS-packages-before-recovery-번호.db` | 복구·정리 전 등록 파일 백업. 원본이 없었다면 빈 파일을 만들고 결과에 `missing`으로 기록합니다. |

첫 조회 후 재부팅하거나 등록·후보 정보가 달라지면, 새 보고서와 승인 파일을 만들고 적용을 멈춥니다. 대기열이 비어 있지 않거나 기존 등록 파일에 해석할 수 없는 행이 있을 때도 기존 파일을 보존합니다.

## 빌드

Linux x86-64에서 Android NDK r16b, Bash, Python 3가 필요합니다. Android 4.4 호환성을 위해 USB 스크립트는 mksh의 `print`로 출력합니다.

```sh
export ANDROID_NDK_HOME=/path/to/android-ndk-r16b
./build-usb.sh
```

결과물은 `build/NEMESIS-Package-Recovery-USB.zip`입니다. `tests/usb-mock.sh`는 Linux에서 `mksh`와 `gcc`로 모의 기기를 만들어 복구·정리 흐름을 검사합니다(`bash tests/usb-mock.sh`). USB 스크립트와 설명서는 [usb/](usb/), 대기열 잠금과 등록 파일 교체를 담당하는 C 소스는 [src/](src/)에 있습니다.

## 검증 범위

Android 4.4 ARM 에뮬레이터에서 NEMESIS 명령을 모의해 등록 파일 누락·공란·일부 누락, 선택 복구, 백업, 승인 후 상태 변경, 대기열 사용 중단을 확인했습니다. 네 ABI용 바이너리를 빌드했습니다. 실기기 복구는 확인 전입니다. 정리 기능(`remove.txt`, `uninstall.txt`)은 Linux의 mksh 모의 환경에서 검사했고 Android 기기와 실차는 확인 전입니다(Claude 작업분).

[NEMESIS 스크립트 실행 문서](https://github.com/xwtk/hmg_nemesis/blob/v1.17.1/06-Run-Scripts.md)
