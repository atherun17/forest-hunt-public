# 자동 시험

Python 3과 Godot 4.7.2 공식판이 필요하다. 저장소 루트에서 실행한다.

```console
python tests/run_all.py --godot <Godot 실행 파일>
python tests/run_all.py --list
python tests/run_all.py r3_world town_screen
```

`--godot`을 생략하면 `GODOT_BIN`, 이어서 `tools/Godot-4.7.2`를 사용한다. Windows에서는 콘솔 실행 파일(`*_console.exe`)을 지정한다. 러너는 headless로 `proto`를 가져온 뒤 시험마다 별도 프로세스와 `user://` 경로를 사용한다. 종료 코드, 스크립트·파싱 오류와 시간 초과를 확인한다. `test-results/run-*`에 import 및 시험별 로그, 정산·밸런스 증빙을 저장한다. Actions에서도 같은 명령을 실행하고 결과를 아티팩트로 올린다.

이슈 #14와 GDD의 63개는 현재 체크아웃의 독립 시험 수와 차이가 있다. 이전 배치 로그의 35개 GDScript 시험에 이후 P1 및 전투 변경에서 6개가 추가되어 41개다. 여기에 소프트웨어 판정 기준이 있는 `p1_first_expeditions`를 더해 42개 시험 묶음을 실행한다. `r3_first_runs`의 기본 10시드와 `p1_first_expeditions`의 난이도별 10시드는 각 묶음의 하위 실행으로 센다. `--list`로 현재 개수를 확인할 수 있다.

렌더 캡처·비교 스크립트는 렌더링 환경에서 별도로 실행한다. `progression_run.gd`와 `progression_shop.gd`는 인자를 받는 하네스용 진입점이다. `progression_matrix.py`와 `progression_campaign.py`는 장기 경제·성장 분석용 CSV를 별도로 만든다.

## 늘 흐르는 판

`m1_continuous_run`은 새 판의 첫 습격, 밤 습격 증가, 새벽과 이어 하기, 게임 오버와 재시작, 시설·대화 일시정지, 카메라 줌, 한·영 화면을 검사한다.

`m1_continuous_trials.py`는 보통 난이도와 별도 빈 저장으로 10시드를 실행한다. 자동 직검, 이동, 선택 카드, 각성과 귀환을 사용한다. 표에는 결계석 체력이 0이 되어 결과가 뜬 시각을 기록한다. 제한까지 지속되거나 오류가 난 시드는 미완료로 표시한다.

```console
python tests/m1_continuous_trials.py --godot <Godot 실행 파일> --output <새 증거 폴더>
<Godot 실행 파일> --path proto --resolution 1280x720 --script ../tests/capture/m1_c18_continuous_run.gd -- <새 캡처 폴더>
```
