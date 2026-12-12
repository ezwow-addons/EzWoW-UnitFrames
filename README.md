# EzWoW - Unit Frames

내 캐릭터·대상·대상의 대상·주시 대상·소환수·파티·공격대 체력바와 적·아군 이름표를 깔끔한 EzWoW 스타일로 바꿉니다.
Clean EzWoW-style player, target, target of target, focus, pet, party and raid frames, plus enemy and friendly nameplates.

- 명령어 / Commands: `/ezuf`, `/유닛프레임` (`/ezuf 이동` · `/ezuf 잠금` · `/ezuf 초기화` · `/ezuf lang ko`)

## 한국어

### 화면 미리보기

![유닛 프레임과 이름표](https://raw.githubusercontent.com/ezwow-addons/EzWoW-UnitFrames/master/docs/images/ui_ko.png)

![설정창](https://raw.githubusercontent.com/ezwow-addons/EzWoW-UnitFrames/master/docs/images/settings_ko.png)

> 실제 게임 화면입니다(WoW Forever, 한국어 클라이언트). 캐릭터 · 다른 플레이어 이름과 채팅 내용은 가렸습니다.

### 프레임
- **공대 준비표**는 공대 프레임 위의 **준비표** 버튼이나 `/ezuf 준비표`로 엽니다. 40명까지 음식 버프·영약·영구 마법부여를 한 화면에서 볼 수 있습니다. 음식은 식사 후 남는 버프를 뜻합니다. 마법부여는 머리·어깨·등·가슴·손목·손·다리·발·주무기에서 **적용된 수 / 확인한 착용 부위 수**로 표시합니다. 일부 장비만 읽혔으면 숫자 옆에 **미확인**이 붙습니다. 오프라인, 거리 밖, 전투 제한 또는 살펴보기 응답 대기 중에는 확인할 수 없는 항목을 **미확인**으로 표시합니다.
- 준비표 위의 **음식 없음 · 영약 없음 · 마부 누락 · 미확인** 숫자를 누르면 해당 공대원만 보입니다. 같은 숫자를 다시 누르거나 **전체**를 누르면 전체 명단으로 돌아갑니다. 숫자는 항상 전체 공대 기준으로 갱신됩니다. 미확인 항목이 여럿이어도 한 사람으로 세며, 확인된 누락이 따로 있는 사람은 두 목록에 모두 나옵니다.
- 공대원의 **마법부여** 칸에 마우스를 올리면 **마부 누락 부위**와 **미확인 부위**가 따로 나옵니다. 착용하지 않은 것으로 확인된 부위는 두 목록에서 제외합니다.
- 음식·영약 칸에는 남은 시간이 분:초로 표시됩니다. 기본 3분 이하이면 노란색입니다. `/ezuf` 설정의 **준비표 음식·영약 만료 강조**에서 1~10분을 고르거나 강조를 끌 수 있습니다. 버프만 확인되고 만료 시각을 알 수 없으면 **있음**으로 표시합니다.
- 내 캐릭터 · 대상 · 대상의 대상 · 주시 대상 · 소환수 · 파티(나 + 4명) · 공격대(40명). 각각 켜고 끌 수 있습니다.
- **공격대 프레임**: 공격대에 들어가면 1~8 파티가 옆으로 나란히 나옵니다(파티 이름은 사람이 있는 파티만). 칸마다 이름(직업 색)·역할·징표·부족 체력, 디버프 3개(내가 해제할 수 있는 것 먼저)와 해제할 수 있는 디버프의 종류 색 테두리, 얇은 마나·기력 바, 사거리 밖은 흐리게, 내 대상은 흰 테두리. 파티원이 들어오고 나가거나 파티를 옮겨도 전투 중에 바로 따라갑니다. 켜 둔 동안 게임 기본 공격대 프레임은 숨기고, 옆의 공격대 도구 창은 그대로 둡니다. 설정에서 디버프·마나 바·체력 글자를 고릅니다.
- 왼쪽 클릭은 대상 선택, 오른쪽 클릭은 메뉴입니다. 마우스를 올리면 툴팁이 나옵니다.
- 클릭 시전 애드온이 이 프레임들을 쓸 수 있습니다(프레임을 클릭 시전 목록에 올립니다).
- 전투 중 `/reload` 해도 프레임이 바로 생기고, 파티원·대상이 바뀌어도 전투 중에 계속 갱신됩니다.

### 편의 기능
- 직업 색 체력바, 체력 글자 형식 선택(현재 · %, 현재 / 최대, 현재, %, 부족량, 표시 안 함). 큰 프레임 · 작은 프레임 · 파티를 따로 고릅니다.
- **기력 틱·마나 5초 규칙**: 기력 바 위의 불꽃이 2초 기력 틱을 따라갑니다. 마나를 쓰면 금색 불꽃이 5초 동안 마나바를 한 번 지나가며 마나 회복이 다시 빨라지는 때를 알려 줍니다.
- 내 캐릭터·대상·주시 대상 시전바(프레임 위, 차단할 수 없는 주문은 회색 + 방패 표시, 차단되면 "차단됨"). 내 시전바를 켜 둔 동안 게임 기본 시전바는 숨깁니다(설정 "내 시전바")
- 대상·주시 대상 버프·디버프(프레임 아래, 디버프는 해제 종류 색 테두리, 내 디버프만 보기 옵션), 내 캐릭터 버프·디버프. 아이콘에 마우스를 올리면 툴팁이 나옵니다. 아이콘 줄이 파티 프레임과 겹친 곳에서는 파티 프레임이 마우스를 받아, 마우스오버 주문이 파티원에게 들어갑니다. 파티원 버프·디버프 아이콘도 마우스를 올리면 툴팁이 나오고, 아이콘 위에서 쓴 마우스오버 주문과 클릭은 그 파티원에게 갑니다. 보이지 않는 것(꺼진 프레임·줄, 숨긴 기본 프레임)은 마우스를 받지 않습니다.
- **내가 건 효과 크게**: 대상·주시 대상에서는 내가 건 효과를 1.4배 크기로 첫 줄에, 파티원 버프 줄에서는 내가 건 버프를 앞에 크게 보여 줍니다.
- **예상 치유량·보호막**: 들어오는 치유가 체력바 뒤로 이어집니다(내 치유는 초록, 다른 사람의 치유는 하늘색). 신의 권능: 보호막 같은 보호막은 그 뒤에 옅은 흰색으로 이어지고, 체력바 위쪽의 가는 선이 보호막 전체 양을 보여 줍니다(체력이 가득일 때도).
- **준비 확인·소환·부활 표시**: 파티·공격대 프레임 가운데에 준비 확인 답(준비·대기·준비 안 됨, 끝나고 11초 동안 남음, 답하지 않으면 준비 안 됨), 오고 있는 소환(대기·수락·거절), 받는 중인 부활을 표시합니다.
- 연계 점수(도적·드루이드 표범 변신), 변신 중 드루이드 마나, 흑마법사 영혼의 조각 수
- 기본 프레임을 숨겨도 주술사 토템 바는 내 캐릭터 프레임 위에 남고, 사냥꾼 소환수 만족도는 소환수 프레임 옆에 나옵니다. 대상을 잡을 때 나는 소리도 그대로입니다.
- 파티원 버프 줄(프레임 아래)·디버프 아이콘(오른쪽 4개)과 내가 해제할 수 있는 디버프 테두리 표시, 사거리 밖 파티원 흐리게
- 파티창 가로 배열(선택): 파티원을 옆으로 나란히 놓고 디버프는 프레임 위에 표시합니다.
- 공격대원 내 지속 치유·보호막(기본 켜짐): 내가 건 소생·회복·재생·신의 권능: 보호막 같은 지속 치유와 보호막이 공격대 칸 오른쪽 아래에 작은 아이콘(최대 3개)으로 나옵니다. 다른 사람이 건 것과 오래가는 버프(인내·지능 등)는 넣지 않습니다.
- 공격대창 가로 배열(선택): 파티마다 한 줄로(파티원은 옆으로 나란히, 왼쪽에 파티 번호) 놓고 1~8 파티를 위아래로 쌓습니다. 끄면 파티마다 세로 한 칸씩 옆으로 나란히 놓습니다.
- 파티창에 나도 표시(기본 켜짐, 파티 중일 때), 역할 순서(기본 켜짐): 1번 탱커, 2번 치유, 나머지 딜러. 정해진 역할이 없으면 나 → 파티 순서입니다. 파티원이 들어오고 나가거나 역할이 바뀌면 전투 중에도 바로 다시 놓습니다.
- **체력바 효과**: 광택·전투 중 맥동·낮은 체력 경고, 맞을 때 빨간 잔상과 번쩍임, 회복 때 초록 잔상
- 위협 수준 테두리, 공격대 징표·파티장·전투·휴식 아이콘
- 역할 표시(기본 켜짐): 파티원마다 탱커·치유·딜러 표시. 게임이 정한 역할이 없으면(던전 밖 파티 등) 특성(살펴보기, 전투 밖에서 한 명씩)·직업·EzWoW 사용자가 알려 준 역할로 정합니다. 야성 드루이드는 곰 변신이면 탱커, 표범이면 딜러입니다.
- **몬스터 등급 표시**: 대상·주시 대상·대상의 대상 프레임에 정예(금색 테두리와 ★), 희귀(은색 테두리와 ◆), 희귀 정예(은색 테두리 안 금색 선과 ◆★), 우두머리(빨간 테두리와 해골)를 표시합니다. 이름 옆에 작은 표시가 붙고 이름 위치는 그대로입니다.

### 이름표 (적 머리 위 체력바)
- 위협 수준 색(딜러 기준 / 탱커 기준), 시전바(차단 불가 표시), 내가 건 디버프, 레벨, 몬스터 등급(이름 옆 표시와 체력바 테두리 색), 공격대 징표
- **퀘스트 몹 표시**: 퀘스트 목표인 적의 이름표 위에 "!"가 나타납니다.
- 현재 대상은 테두리 강조, 대상이 아닌 이름표는 흐리게, 이름표 크기 조절
- **차단 경고**: 차단할 수 있는 적의 시전은 이름표·대상·주시 시전바에 깜박이는 테두리와 "차단!"으로 알려 줍니다. 내 차단 기술이 재사용 대기 중이거나 지금 쓸 수 없으면(전사 태세·방패, 드루이드 곰 변신) 보라색입니다. 사제 침묵, 흑마법사 지옥사냥개, 드루이드, 성기사 기절 기술도 압니다. 이름표는 대상·주시만 경고하는 옵션과 소리 옵션이 있습니다.
- **아군 이름표**: 기본은 이름만(플레이어는 직업 색, NPC는 관계 색). 플레이어·소환수·NPC 모두 같은 EzWoW 모양이고, 이름 아래 작은 줄에 길드(플레이어)·주인(소환수)·칭호(NPC)가, 이름 왼쪽에 직업·소환수·NPC 기능(상인, 비행 조련사, 훈련사, 여관 주인 등) 아이콘이 붙습니다(길드 이름·NPC·소환수·아이콘은 각각 끌 수 있음). 켜 둔 동안 게임 기본 아군 이름은 숨깁니다. 파티·공격대원은 이름이 더 크고 왼쪽에 역할(탱커·치유·딜러)과 파티 표시(파티장은 왕관)가 붙습니다. 이름 + 얇은 체력바나 기본 모양도 고를 수 있습니다. 던전·공격대 안의 아군 이름표는 게임이 애드온에 맡기지 않아 게임 설정만 쓰며(아이콘·길드·역할 없음), 아군 이름표를 숨기는 옵션이 있습니다.
- **이름표 겹쳐 표시**(기본 켬): 이름표가 위로 쌓여 밀려나지 않고 각자 유닛 머리 위에 그대로 있습니다.
- 게임 기본 이름표의 위치·클릭은 그대로 두고 모양만 바꿉니다.

### 위치·크기
- 설정에서 **잠금 해제**를 누르면 모든 프레임이 미리보기로 나타나고 끌어서 옮길 수 있습니다. 전투가 시작되면 자동으로 잠깁니다.
- **잠긴 상태에서도** Ctrl을 누른 채 끌면 프레임을 옮기고, Ctrl + 마우스 휠로 프레임마다 크기(50~200%)를 바꿉니다. 전투 중에는 동작하지 않고, Ctrl + 휠에 단축키를 지정해 두었으면 그 단축키가 그대로 동작합니다.
- 전체 프레임 크기(60~160%), 위치 초기화(프레임별 크기도 되돌림), 기본 프레임 숨기기.

<!-- ezwow-pad-share -->
### 게임패드
- 게임패드 UI를 켜면 EzWoW 창을 패드로 다룰 수 있습니다. 방향키로 이동, A(✕)로 누르기, X(□)로 오른쪽 클릭, LB/RB로 스크롤, B(○)로 닫기입니다. 창 아래에 연결된 패드 모양으로 키 안내가 나옵니다.
- 블리자드 창이 열려 있지 않을 때 **보기(Back) / Create 버튼**을 누르면 화면의 EzWoW 프레임(유틸리티 바, 퀘스트 목록 등)으로 이동합니다. 다시 누르거나 B를 누르면 돌아갑니다.
- 다른 버튼을 쓰려면 설정 > 단축키 > 애드온 > EzWoW > "게임패드: EzWoW 창으로 이동/돌아가기"에 지정합니다(EzWoW-MapFinder가 설치돼 있을 때).

### 기록 공유
- 모든 EzWoW 애드온이 함께 쓰는 기록 공유가 **기본으로 켜져 있습니다**. 직접 확인한 퀘스트 NPC, 희귀 몬스터 목격, 아이템 드롭, 채집 위치를 다른 EzWoW 사용자와 나눕니다.
- `/ezshare` 또는 `/공유`: `on` / `off` 켜기·끄기, `channel on` / `channel off` 서버 채널 사용, `status` 현재 상태와 기록 수.
- 같은 기록을 되풀이해 보내지 않고, 상대에게 없는 기록만 주고받습니다. `/ezshare` 창의 사람 탭에서 상대가 쓰는 공유 버전과 EzWoW 애드온 버전을 볼 수 있습니다.

## English

### Screenshots

![Unit frames and nameplates](https://raw.githubusercontent.com/ezwow-addons/EzWoW-UnitFrames/master/docs/images/ui_en.png)

![Settings window](https://raw.githubusercontent.com/ezwow-addons/EzWoW-UnitFrames/master/docs/images/settings_en.png)

> In-game screenshots with the addon set to English. The game client is Korean, so game text such as zone, item and spell names stays Korean. Character and player names and chat text are blurred.

### Frames
- **Readiness** above the raid frames (or `/ezuf ready`) shows food buffs, flasks and permanent enchants for up to 40 members. Enchants are counted as **enchanted / verified equipped slots** across the head, shoulders, back, chest, wrists, hands, legs, feet and main hand. A partial count is marked **Unknown**. Offline, out-of-range, combat-restricted or pending observations also show **Unknown** for the affected columns.
- Click **No food**, **No flask**, **Missing enchants** or **Unknown** above the roster to show matching members. Click the selected count again or choose **All** to restore the roster. Counts always reflect the whole group. A member with several unknown fields counts once under Unknown and may also appear under a separately confirmed omission.
- Hover over a member’s **Enchants** value to see slots with confirmed missing enchants and a separate list of unverified slots. Known empty slots are omitted from both lists.
- Food and flask cells show minutes and seconds remaining. They turn yellow at 3 minutes by default. In `/ezuf` settings, **Readiness food/flask warning** lets you choose 1–10 minutes or turn highlighting off. A confirmed buff with no readable expiry shows **Active**.
- Player, target, target of target, focus, pet, party (you + 4) and raid (40). Each can be turned off.
- **Raid frames**: in a raid, groups 1-8 sit side by side (a group's name shows only when someone is in it). Each slot shows the name in class colour, role, raid marker and missing health, up to 3 debuffs (the ones you can dispel first) with a dispel-type border for those you can dispel, a thin power bar, fades out of range, and a white border on your target. Members joining, leaving or changing groups are followed at once, also in combat. The game's raid frames are hidden while it is on; the raid tools panel stays. Options for debuffs, the power bar and health text.
- Left-click targets, right-click opens the menu, mouse-over shows the tooltip.
- Click-casting addons can use these frames (they are added to the click-casting frame list).
- After a `/reload` in combat the frames are there at once; party members and targets keep updating in combat.

### Features
- Class-coloured health, health text formats (current · %, current / max, current, %, deficit, hidden), set separately for big frames, small frames and party
- **Energy ticks & mana 5-second rule**: a spark on the energy bar follows the 2-second energy tick. After you spend mana, a gold spark crosses the mana bar once in 5 seconds, showing when full mana regeneration comes back.
- Player, target and focus cast bars (above the frame; uninterruptible casts are grey with a shield; "Interrupted" on kicks). The game's own cast bar is hidden while yours is on (option "My cast bar")
- Target and focus buffs and debuffs (below the frame; debuffs bordered by dispel type; option to show only your debuffs), player buffs and debuffs. Hovering an icon shows its tooltip; where a row overlaps the party frames the party frame takes the mouse, so mouseover spells land on the party member. Party aura icons show their tooltip too, and mouseover spells and clicks on them go to that party member. Nothing you can't see (frames or rows turned off, hidden default frames) takes the mouse.
- **Larger auras you cast**: on the target and focus your own auras lead at 1.4x size; in the party buff row your own buffs come first, larger.
- **Incoming heals and shields**: heals on the way continue the health fill (yours green, others' light blue). Shields such as Power Word: Shield follow in pale white, and a thin line along the top of the bar shows the whole shield (also at full health).
- **Ready check, summon and resurrection marks**: party and raid frames show the ready check answer in the middle (ready, waiting, not ready; kept 11 seconds after the check, no answer counts as not ready), a summon on its way (pending, accepted, declined) and an incoming resurrection.
- Combo points (rogue, druid in cat form), druid mana while shapeshifted, warlock soul shard count
- With the default frames hidden, the shaman totem bar stays above the player frame and hunter pet happiness shows next to the pet frame. Target select sounds still play.
- Party buff row (under the frame) and debuff icons (4, on the right), a glow for debuffs you can dispel, faded out-of-range members
- Party side by side (optional): members in a row, with debuffs above each frame.
- Raid: my heals over time & shields (on by default): your Renew, Rejuvenation, Regrowth, Power Word: Shield and other heals over time and shields show as up to 3 small icons at the bottom right of each raid slot. Others' casts and your long buffs (stamina, intellect ...) stay out.
- Raid groups as rows (optional): each group in a row (members side by side, the group number on the left), groups 1-8 stacked. Off, each group is a column and the groups sit side by side.
- You in the party frames (on by default, while in a group) and role order (on by default): tank first, healer second, then damage dealers. Without assigned roles it is you, then the group order. Members joining, leaving or changing roles are re-sorted at once, also in combat.
- **Health bar effects**: gloss, a combat pulse and low-health warning, a red trail and flash when hit, a green trail when healed
- Threat border, raid marker, leader, combat and resting icons
- Role marks (on by default): tank, healer or damage on every group member. Without a role from the game (most groups outside dungeons) the role comes from talents (inspected one at a time out of combat), class, or what an EzWoW user's own copy says. Feral druids are tanks in bear form and damage in cat form.
- **Monster rank**: elite (gold border and ★), rare (silver border and ◆), rare elite (silver border with a gold inner line and ◆★) and boss (red border and a skull) on the target, focus and target of target frames. A small mark goes after the name; the name stays where it is.

### Nameplates (enemies)
- Threat colours (DPS or tank view), cast bars (uninterruptible shown), your debuffs, level, monster rank (a mark by the name and the bar's border colour), raid markers
- **Quest mob marker**: a "!" above enemies you need for a quest.
- The current target is outlined, other plates can fade, adjustable size
- **Interrupt warning**: interruptible enemy casts get a pulsing rim and "Kick!" on nameplate, target and focus cast bars, purple while your interrupt is on cooldown or can't be used now (warrior stance and shield, druid bear form). Priest Silence, the warlock's felhunter, druid and paladin stuns count too. Options: plates warn for target & focus only, and a sound.
- **Friendly nameplates**: name only by default (class colour for players, reaction colour for NPCs; party and raid members get a larger name with their role (tank, healer, damage) and a group mark, a crown for the leader), or name + thin health bar, or the default look. Players, pets and NPCs all get the same EzWoW look: a small line under the name with the guild (players), owner (pets) or title (NPCs), and an icon for the class, pet or NPC service (vendor, flight master, trainer, innkeeper ...); guild names, NPCs, pets and icons can each be turned off. While on, the game's own friendly names are hidden. Inside dungeons and raids the game does not let addons change friendly plates, so only the game's own settings are used there (no icons, guild or role), with an option to hide them.
- **Overlap plates** (on by default): plates stay over their units instead of stacking upward.
- The game's own plates keep their positions and clicks; only the look changes.

### Position & size
- **Unlock** in the settings shows every frame as a preview so you can drag it; frames lock again when combat starts.
- **Even when locked**, Ctrl + drag moves a frame and Ctrl + mouse wheel resizes it (50-200%, per frame). Not in combat, and not when you have bound Ctrl + wheel yourself.
- Overall frame size (60-160%), reset positions (also resets per-frame sizes), hide the default frames.

### Gamepad
- With the gamepad UI on, EzWoW windows work with a gamepad: D-pad to move, A (✕) to press, X (□) for right-click, LB/RB to scroll, B (○) to close. A key guide in your pad's button style shows under the window.
- With no game window open, press **View (Back) / Create** to move to the EzWoW frames on screen (Utility Bar, quest list and more). Press it again or B to go back.
- To use another button, set Key Bindings > AddOns > EzWoW > "Gamepad: move to / leave the EzWoW frames" (with EzWoW-MapFinder installed).

### Record sharing
- Record sharing, used by all EzWoW addons, is **on by default**. Quest NPCs, rare monster sightings, item drops and gathering spots you have seen yourself are shared with other EzWoW users.
- `/ezshare`: `on` / `off` to turn it on or off, `channel on` / `channel off` for the server channel, `status` for the current state and record counts.
- Records are not sent again and again: players exchange only what the other side does not have yet. The Players tab of the `/ezshare` window shows each player's sharing version and EzWoW addon versions.

---

## Support / 후원

If you find this addon useful, you can support its development.

애드온이 도움이 되셨다면 개발 후원으로 응원해 주세요.

[Buy Me a Coffee ☕](https://buymeacoffee.com/qqhrqqhr2)

<a href="https://buymeacoffee.com/qqhrqqhr2"><img src="docs/images/bmc_qr.png" alt="Buy Me a Coffee 후원 QR 코드" width="220" /></a>
