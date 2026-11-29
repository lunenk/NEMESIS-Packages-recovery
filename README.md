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

1. **USB 준비** — ZIP의 내용을 FAT32 USB의 최상위에 풉니다. USB를 열었을 때 `NEMESIS.data`, `NEMESIS.sh`, `bin/`이 바로 보여야 합니다.
2. **첫 조회** — 차량에서는 정차 상태에서 NEMESIS 매니저와 통합 설치 앱을 닫습니다. USB를 꽂고 스크립트 실행에 동의합니다. 첫 실행은 설치 후보를 조회해 USB에 기록합니다.
3. **복구 항목 선택** — PC에서 `NEMESIS-installed-packages.txt`를 열어 패키지 이름, ID, 버전과 확인 근거를 봅니다. `allow.txt`에서 복구할 ID의 줄 맨 앞에 있는 `#`만 지웁니다. 실제 ID를 한 줄에 하나씩 남깁니다.

   ```text
   example.recover.this
   # example.keep.commented
   ```

   제거했는데 흔적이 남은 패키지는 보고서 아래쪽과 두 파일에 나옵니다. 고르는 방법은 `allow.txt`와 같습니다.

   | 파일 | 남은 상태 | 실행하면 |
   | --- | --- | --- |
   | `remove.txt` | 매니저 목록에는 있는데 `/data/nemesis/apps/<ID>` 폴더가 없음 | 그 등록 행만 `packages.db`에서 빼고 나머지 행은 순서 그대로 덮어씁니다. |
   | `uninstall.txt` | 폴더는 남았는데 매니저 목록에 없음 | 잠시 등록한 뒤 NEMESIS 대기열에 Uninstall을 넣습니다. NEMESIS가 제거 스크립트, Android 앱, 서비스, LivePatch, 폴더를 직접 지웁니다. |

   HMG-API(`hmgapi`), NEMESIS 코어(`usb-handler`, `nemesis.*`)와 잠긴 항목은 두 파일에 나오지 않습니다. 등록된 다른 패키지와 같은 Android 앱을 쓰는 폴더, 이름에 쓸 수 없는 문자가 있는 폴더도 빠지며 보고서에 이유를 적습니다. 등록 파일이 없거나 비어 있으면 `uninstall.txt`를 비워 두므로 먼저 `allow.txt`로 복구합니다. 같은 ID를 `allow.txt`와 `uninstall.txt`에 함께 적으면 실행을 멈춥니다.

4. **복구 실행** — **기기를 재부팅하기 전에** 같은 USB를 다시 꽂고 실행에 동의합니다. 승인한 ID만 추가되며 기존 등록 행과 순서는 유지됩니다. `remove.txt`에서 고른 행은 빠집니다. `uninstall.txt`에서 고른 폴더는 등록 파일을 바꾼 뒤 NEMESIS 대기열에 제거를 요청합니다.
5. **결과 확인** — USB의 `NEMESIS-recovery-result.txt`에서 복구된 ID와 백업 파일명을 확인합니다. 복구가 끝난 뒤 매니저의 **Installed Packages**를 열어 목록을 확인합니다. 남은 폴더 제거는 **Package Manager**에서 결과를 봅니다. 제거가 실패한 항목(제거 스크립트 실패, 다른 패키지가 의존 등)은 목록에 남으므로 매니저에서 다시 Uninstall할 수 있습니다.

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
