# Desk Crew

화면 아래 선반에 앉은 AI 직원들과 대화하는 앱입니다. 대화는 내 컴퓨터에 설치된 Claude Code로 합니다. macOS용이고, [윈도우용](#윈도우에서-쓰기)은 시험판입니다.

![대화창과 선반에 앉은 직원 세 명](docs/desk-crew.png)

- 세 명에게 동시에 일을 맡기고, 답이 오면 캐릭터 머리 위 표시로 압니다.
- 직원마다 이름, 역할, 지침을 설정에서 고칩니다.
- [분야를 고르고 내 자료 폴더를 연결하면](#내-분야의-비서로-만들기) 그 자료를 찾아 읽고 답합니다.
- 캐릭터를 [내 그림으로 바꾸고](#내-캐릭터로-꾸미기) 여러 세트를 골라 쓸 수 있습니다.

| 직원 | 역할 |
|---|---|
| 코코 | 개발자: 코드 작성, 오류 찾기, 리뷰 |
| 부기 | 기획자: 생각을 목표·범위·순서로 정리 |
| 토리 | 커뮤니케이터: 메일, 메시지, 공지 쓰기와 다듬기 |

## 실행 (macOS)
macOS 15 이상, Xcode, 로그인된 [Claude Code](https://claude.com/claude-code)가 필요합니다. 빌드한 앱은 제공하지 않으므로 직접 빌드합니다.

```bash
git clone https://github.com/marcellojung/desk-crew.git
cd desk-crew
make run
```

응용 프로그램 폴더에 설치하려면 앱을 종료하고 `make install`을 실행합니다(빌드한 뒤).

- 캐릭터에 마우스를 올리면 이름과 상태가 보이고, 누르면 대화창이 열립니다.
- 선반은 마우스가 떠나고 2초 뒤에 작게 접혀 다른 앱을 덜 가립니다. 누르면 펼치고, 끌면 화면 구석으로 옮깁니다. 접혀 있어도 얼굴 옆 점으로 업무 중·답변 도착·확인 필요를 알립니다.
- 톱니바퀴의 **자동으로 접기**를 끄면 늘 펼쳐 둡니다. 톱니바퀴나 메뉴바 아이콘에서 숨기거나 종료합니다.
- 대화창에서 ↩는 전송, ⇧↩는 줄바꿈입니다.

## 윈도우에서 쓰기
윈도우용은 [`windows`](windows) 폴더에 있는 시험판입니다. 윈도우 10(1809) 이상, [Node.js](https://nodejs.org) 24, 로그인된 [Claude Code](https://claude.com/claude-code)가 필요합니다. 빌드한 앱은 제공하지 않으므로 직접 빌드합니다.

```powershell
git clone https://github.com/marcellojung/desk-crew.git
cd desk-crew\windows
npm install
npm start
```

설치 파일은 `npm run dist`로 만들며 `windows\dist`에 생깁니다. 서명하지 않은 파일이라 다른 컴퓨터에서 열면 윈도우가 경고합니다.

직원, 분야, 참고 자료, 캐릭터 세트는 macOS용과 같고 다음이 다릅니다.

- 메뉴바 아이콘 대신 작업 표시줄의 알림 영역 아이콘을 씁니다.
- 줄바꿈은 Shift+Enter입니다.
- 기록과 설정은 `%APPDATA%\DeskCrew`에 있습니다. 아래 설명의 `~/Library/Application Support/DeskCrew`를 이 폴더로 바꿔 읽으세요.
- `doc`과 `rtf` 자료는 읽지 못합니다. `docx`나 PDF로 저장해 넣으세요.

## 할 수 있는 것과 없는 것
- 직원은 처음에 **대화만** 합니다. 도구, MCP, 훅, 개인 설정을 모두 끄고 실행하며, 글 속의 `@파일경로`도 읽지 못하게 막습니다.
- 자료 폴더를 연결한 직원은 그 자료를 **찾아 읽기만** 합니다. 원본을 고치거나, 다른 폴더나 인터넷을 볼 수 없습니다.
- 메시지와 지침, 직원이 읽은 자료는 Claude로 전송됩니다. 비밀번호나 고객 정보는 넣지 마세요.
- 사용량은 로그인한 Claude 계정에서 나갑니다. 모델은 Claude Code의 기본 모델입니다.
- 대화 기록은 `~/Library/Application Support/DeskCrew/chats`에 저장합니다. Claude Code도 자기 기록을 `~/.claude/projects`에 따로 남기며, "새 대화"는 앞의 것만 지웁니다.

## 내 분야의 비서로 만들기
개발자가 아니어도 됩니다. 선반의 톱니바퀴 → **설정…**에서 직원을 고르고 두 가지만 정합니다. 설정은 내 컴퓨터에만 저장됩니다.

1. **분야**: 마케팅, 영업·고객 응대, 인사·총무, 회계·세무, 법무·계약, 교육·수업, 연구·논문 중에서 고르면 역할, 지침, 예시 질문이 채워집니다. 없는 분야는 **내 분야 직접 적기**를 골라 빈칸을 채우세요.
2. **참고 자료**: **폴더 추가…**로 자료 폴더를 연결합니다. 직원마다 5개까지이고, **모든 직원**에 연결한 폴더는 셋이 함께 읽습니다.

자료 폴더에는 이런 것을 넣으면 좋습니다.

| 넣을 것 | 예 | 답이 이렇게 바뀜 |
|---|---|---|
| 사실 | 규정, 요금표, 회의록, 논문 | 자료에서 찾아 답하고, 없으면 없다고 말함 |
| 양식과 예시 | 보고서 양식, 잘 쓴 답장 | 그 형식대로 씀 |
| 말투 | "문장 끝은 ~해요"를 적은 메모 | 그 말투로 씀 |

- 답 아래 **읽은 자료**에서 직원이 실제로 연 파일을 보고 원본을 열 수 있습니다. 중요한 내용은 원본에서 확인하세요.
- 자료를 고치면 다음 메시지부터 반영됩니다.
- 읽는 파일: 글과 코드(`txt`, `md`, `csv` 등), `pdf`, `docx`, `doc`, `pptx`, `xlsx`, `hwpx`, `rtf`, `odt`. 예전 한글 파일(`hwp`)은 `hwpx`나 PDF로 저장해 넣으세요. 그림과 스캔한 PDF는 읽지 못합니다.
- 숨긴 파일(`.env` 등), 바로가기, 열쇠 파일(`pem` 등)은 읽지 않습니다. 한 폴더에서 3,000개까지 읽습니다.
- 앱은 자료를 글자로 바꾼 사본을 `~/Library/Application Support/DeskCrew/library`에 두고 직원에게 이 사본만 보여 줍니다. 연결을 끊으면 사본도 지웁니다.

새 분야를 함께 쓰고 싶다면 [`Resources/fields.json`](Resources/fields.json)에 한 항목을 더해 PR을 보내 주세요. 코드는 고치지 않아도 됩니다.

## 바꾸기
- 직원의 이름·역할·지침: 선반의 톱니바퀴나 메뉴바 아이콘 → **설정…**, 또는 대화창의 **지침**. 저장하면 하던 대화에도 다음 메시지부터 적용됩니다. 빈 대화창의 **예시 질문**도 여기서 적고, 비워 두면 역할과 지침을 바꿨는지에 따라 알아서 보여 줍니다. 처음 상태는 `Sources/CrewCore/Employee.swift`에 있습니다.
- 캐릭터 그림: [내 캐릭터로 꾸미기](#내-캐릭터로-꾸미기)
- 기본 그림(점토 고양이·부엉이·강아지)은 `make characters`로 다시 굽습니다.

## 내 캐릭터로 꾸미기
처음 받으면 점토 고양이·부엉이·강아지가 나옵니다. 내 그림은 내 Mac의 폴더에 넣어 쓰며, 코드를 고치거나 다시 빌드하지 않아도 됩니다.

### 1. 그림 넣기
선반의 톱니바퀴 → **캐릭터 세트** → **그림 폴더 열기…**를 누르면 `~/Library/Application Support/DeskCrew/Characters`가 열립니다. 그 안에 세트 폴더를 만들고 배경이 투명한 정사각형 PNG(512×512쯤)를 넣습니다. 폴더 이름이 세트 이름이 됩니다.

```text
Characters/
└── 우리집 고양이/
    ├── coder.png          개발자
    ├── planner.png        기획자
    ├── communicator.png   커뮤니케이터
    └── names.json         이름 (없어도 됨)
```

`names.json`에는 직원의 처음 이름을 적습니다(12자까지).

```json
{ "coder": "나비", "planner": "치즈", "communicator": "보리" }
```

### 2. 세트 고르기
앱을 다시 켜고 톱니바퀴, 메뉴바 아이콘, 설정 창의 **캐릭터 세트**에서 고릅니다. 이름은 세트마다 따로 저장하고, 역할·지침·대화는 모든 세트가 함께 씁니다.

### 3. 상태마다 다른 그림 (선택)
| 파일 이름 | 나오는 때 |
|---|---|
| `coder-idle.png` | 대기 중 |
| `coder-blink.png` | 대기 중 눈 깜빡임 |
| `coder-work1.png`, `coder-work2.png` | 업무 중 (번갈아 나옴) |
| `coder-arrived.png` | 답변 도착 |
| `coder-failed.png` | 확인 필요 |

`planner`, `communicator`도 같습니다. 없는 상태는 대기 그림이나 `coder.png`로 대신합니다. 세트 폴더 밖(`Characters` 바로 아래)에 넣은 그림은 점토 동물 대신 **기본 캐릭터**로 나옵니다.

### 다른 Mac으로 옮기기
그림은 이 저장소에 들어 있지 않으므로 따로 옮깁니다. 쓰던 Mac에서 묶습니다.

```bash
ditto -c -k --norsrc --keepParent ~/Library/Application\ Support/DeskCrew/Characters ~/Downloads/desk-crew-characters.zip
```

AirDrop이나 iCloud Drive로 새 Mac의 다운로드 폴더에 옮긴 뒤 풀고, 앱을 다시 켭니다. 이름이 같은 그림은 덮어씁니다.

```bash
ditto -x -k ~/Downloads/desk-crew-characters.zip ~/Library/Application\ Support/DeskCrew
```

기본 캐릭터의 이름과 지침은 `Characters`가 아니라 설정(`staff.json`)에 있으므로 새 Mac의 설정 창에서 다시 적습니다.

### 그림을 공유할 때
직접 그렸거나 배포해도 된다고 허락받은 그림만 공개 저장소에 올리세요. 저작권이 있는 캐릭터는 내 Mac에서 개인용으로만 쓰고, 그림이나 zip을 공개된 곳에 올리지 마세요.

## 점검
`make test`. 실제 대화까지 확인하려면 앱을 `DESKCREW_HOME`(시험용 기록 폴더)과 `DESKCREW_SELFTEST`(결과 폴더) 환경 변수로 켭니다. 실제로 메시지를 보내므로 사용량이 조금 나갑니다. `DESKCREW_SELFTEST_REFERENCES`에 자료 폴더를 적으면 자료 읽기를 확인합니다.

윈도우용은 `windows` 폴더에서 `npm test`입니다. 같은 두 환경 변수로 `npm start`를 하면 창까지 확인합니다. `node dev/preview.js`는 화면만 브라우저에서 엽니다. 직원의 처음 지침은 `Sources/CrewCore/Employee.swift`와 `windows/core/employee.js` 두 곳에 있고, 서로 다르면 테스트가 알려 줍니다.

## 알려진 한계
- 초기 버전(0.1.0)입니다. 답변 도착 알림과 직원 추가는 아직 없습니다.
- Claude Code 2.1.358에서 확인했습니다. 자료 읽기에는 2.1.248 이상이 필요합니다(`claude update`로 올립니다). 실행 옵션이 바뀌면 동작하지 않을 수 있습니다.

## 라이선스
[MIT](LICENSE). Anthropic과 관계없는 개인 프로젝트입니다.
