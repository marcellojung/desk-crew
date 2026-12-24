# Desk Crew

화면 아래 선반에 앉은 AI 직원들과 대화하는 macOS 앱입니다. 대화는 내 Mac에 설치된 Claude Code로 합니다.

![대화창과 선반에 앉은 직원 세 명](docs/desk-crew.png)

- 세 명에게 동시에 일을 맡기고, 답이 오면 캐릭터 머리 위 표시로 압니다.
- 직원마다 이름, 역할, 지침을 설정에서 고칩니다.
- 캐릭터 그림을 내 그림으로 바꿀 수 있습니다.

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
- 선반은 빈 곳을 끌어 옮깁니다. 톱니바퀴나 메뉴바 아이콘에서 숨기거나 종료합니다.
- 대화창에서 ↩는 전송, ⇧↩는 줄바꿈입니다.

## 할 수 있는 것과 없는 것
- 직원은 **대화만** 합니다. 도구, MCP, 훅, 개인 설정을 모두 끄고 실행하며, 글 속의 `@파일경로`도 읽지 못하게 막습니다.
- 메시지와 지침은 Claude로 전송됩니다. 비밀번호나 고객 정보는 적지 마세요.
- 사용량은 로그인한 Claude 계정에서 나갑니다. 모델은 Claude Code의 기본 모델입니다.
- 대화 기록은 `~/Library/Application Support/DeskCrew/chats`에 저장합니다. Claude Code도 자기 기록을 `~/.claude/projects`에 따로 남기며, "새 대화"는 앞의 것만 지웁니다.

## 바꾸기
- 직원의 이름·역할·지침: 선반의 톱니바퀴나 메뉴바 아이콘 → **설정…**, 또는 대화창의 **지침**. 저장하면 하던 대화에도 다음 메시지부터 적용됩니다. 처음 상태는 `Sources/CrewCore/Employee.swift`에 있습니다.
- 그림: `~/Library/Application Support/DeskCrew/Characters`에 배경이 투명한 PNG를 넣으면 기본 그림 대신 씁니다. 앱을 다시 켜면 반영됩니다.
  - 이름은 직원 id(`coder`, `planner`, `communicator`)와 장면입니다: `coder-idle.png`(대기), `coder-work1.png`(업무 중), `coder-arrived.png`(답변 도착), `coder-failed.png`(확인 필요). 없는 장면은 대기 그림을 씁니다. `coder.png` 한 장만 넣어도 됩니다.
  - 이 폴더의 그림은 앱이나 저장소에 포함되지 않습니다. 저작권이 있는 캐릭터는 개인용으로만 쓰세요.
- 기본 그림(점토 고양이·부엉이·강아지)은 `make characters`로 다시 굽습니다.

## 점검
`make test`. 실제 대화까지 확인하려면 앱을 `DESKCREW_HOME`(시험용 기록 폴더)과 `DESKCREW_SELFTEST`(결과 폴더) 환경 변수로 켭니다. 실제로 메시지를 보내므로 사용량이 조금 나갑니다.

## 알려진 한계
- 초기 버전(0.1.0)입니다. 답변 도착 알림과 직원 추가는 아직 없습니다.
- Claude Code 2.1.355에서 확인했습니다. 실행 옵션이 바뀌면 동작하지 않을 수 있습니다.

## 라이선스
[MIT](LICENSE). Anthropic과 관계없는 개인 프로젝트입니다.
