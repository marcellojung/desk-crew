# Desk Crew

화면 아래 선반에 앉은 AI 직원들과 대화하는 macOS 앱입니다. 대화는 내 Mac에 설치된 Claude Code로 합니다.

![대화창과 선반에 앉은 직원 세 명](docs/desk-crew.png)

- 세 명에게 동시에 일을 맡기고, 답이 오면 캐릭터 머리 위 표시로 압니다.
- 직원마다 이름, 역할, 지침을 설정에서 고칩니다.
- 캐릭터를 [내 그림으로 바꾸고](#내-캐릭터로-꾸미기) 여러 세트를 골라 쓸 수 있습니다.

| 직원 | 역할 |
|---|---|
| 코코 | 개발자: 코드 작성, 오류 찾기, 리뷰 |
| 부기 | 기획자: 생각을 목표·범위·순서로 정리 |
| 토리 | 커뮤니케이터: 메일, 메시지, 공지 쓰기와 다듬기 |

## 실행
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

## 할 수 있는 것과 없는 것
- 직원은 **대화만** 합니다. 도구, MCP, 훅, 개인 설정을 모두 끄고 실행하며, 글 속의 `@파일경로`도 읽지 못하게 막습니다.
- 메시지와 지침은 Claude로 전송됩니다. 비밀번호나 고객 정보는 적지 마세요.
- 사용량은 로그인한 Claude 계정에서 나갑니다. 모델은 Claude Code의 기본 모델입니다.
- 대화 기록은 `~/Library/Application Support/DeskCrew/chats`에 저장합니다. Claude Code도 자기 기록을 `~/.claude/projects`에 따로 남기며, "새 대화"는 앞의 것만 지웁니다.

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
`make test`. 실제 대화까지 확인하려면 앱을 `DESKCREW_HOME`(시험용 기록 폴더)과 `DESKCREW_SELFTEST`(결과 폴더) 환경 변수로 켭니다. 실제로 메시지를 보내므로 사용량이 조금 나갑니다.

## 알려진 한계
- 초기 버전(0.1.0)입니다. 답변 도착 알림과 직원 추가는 아직 없습니다.
- Claude Code 2.1.355에서 확인했습니다. 실행 옵션이 바뀌면 동작하지 않을 수 있습니다.

## 라이선스
[MIT](LICENSE). Anthropic과 관계없는 개인 프로젝트입니다.
